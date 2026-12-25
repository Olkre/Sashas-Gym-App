import ActivityKit
import UIKit

/// Independent of view rendering. Touches extend the 25-minute window; passive
/// server refreshes never restart an expired or manually dismissed activity.
@MainActor
final class WorkoutLiveActivity {
    static let shared = WorkoutLiveActivity()
    static let preferenceKey = "FastGym.liveActivities"
    static let startedSessionKey = "FastGym.activityStartedSession"
    static let stoppedSessionKey = "FastGym.activityStoppedSession"
    private weak var store: GymStore?
    private var observer: UUID?
    private var notifications: [NSObjectProtocol] = []
    private var lastTouch = Date()
    private var currentSessionId: String?
    private var lastPublish = Date.distantPast
    private var previous: (state: FastGymWorkoutAttributes.ContentState, staleDate: Date)?
    private var stoppedSessionId: String? {
        get { UserDefaults.standard.string(forKey: Self.stoppedSessionKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.stoppedSessionKey) }
    }
    private var work: Task<Void, Never>?
    private var ticker: Timer?
    private var breakRefreshTimer: Timer?
    static var enabled: Bool { UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true }

    static func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: preferenceKey)
        shared.sync()
    }

    /// Whether to call `Activity.request` for an active workout.
    /// `stoppedSessionId` covers user dismissal and the 25-minute expiry.
    /// A prior `startedSessionId` alone must not block relaunch after the OS
    /// clears the activity when the process dies.
    static func shouldRequestActivity(
        sessionId: String,
        hasExistingActivity: Bool,
        stoppedSessionId: String?,
        enabled: Bool,
        expired: Bool,
        activitiesAuthorized: Bool,
        appIsActive: Bool
    ) -> Bool {
        guard enabled, !expired, activitiesAuthorized, appIsActive else { return false }
        guard stoppedSessionId != sessionId else { return false }
        return !hasExistingActivity
    }

    func start(store: GymStore) {
        guard self.store !== store else { return }
        if let observer { self.store?.stopObserving(observer) }
        notifications.forEach(NotificationCenter.default.removeObserver)
        notifications = []
        ticker?.invalidate()
        scheduleBreakRefresh(at: nil)
        let oldWork = work
        work?.cancel()
        if self.store != nil {
            work = Task {
                await oldWork?.value
                for activity in Activity<FastGymWorkoutAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            UserDefaults.standard.removeObject(forKey: Self.startedSessionKey)
        }
        previous = nil
        self.store = store
        lastTouch = UserDefaults.standard.object(forKey: "FastGym.activityLastTouch") as? Date ?? Date()
        observer = store.observe { [weak self] in self?.sync() }
        for name in [UIApplication.didBecomeActiveNotification, GymStore.breakDidChange] {
            notifications.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sync() }
            })
        }
        ticker = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sync() } }
        sync()
    }
    func stop() {
        if let observer { store?.stopObserving(observer) }
        observer = nil
        notifications.forEach(NotificationCenter.default.removeObserver)
        notifications = []
        ticker?.invalidate()
        ticker = nil
        scheduleBreakRefresh(at: nil)
        work?.cancel()
        store = nil
        previous = nil
        UserDefaults.standard.removeObject(forKey: Self.startedSessionKey)
        Task {
            for activity in Activity<FastGymWorkoutAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
    func touched() {
        lastTouch = Date()
        // Coalesce continuous ruler/scroll events and disk writes.
        guard lastTouch.timeIntervalSince(lastPublish) > 15 else { return }
        UserDefaults.standard.set(lastTouch, forKey: "FastGym.activityLastTouch")
        sync()
    }
    func sync() {
        guard let store, store.phase == .ready else { return }
        let session = store.session
        // A previous session state also covers a queued publication: enqueue
        // its cleanup once even if ActivityKit hasn't created the activity yet.
        if session == nil, previous == nil, Activity<FastGymWorkoutAttributes>.activities.isEmpty {
            currentSessionId = nil
            return
        }
        if let session, currentSessionId != session.id {
            currentSessionId = session.id
            if UserDefaults.standard.string(forKey: Self.startedSessionKey) != session.id { lastTouch = Date() }
        }
        let now = Date()
        let expired = now.timeIntervalSince(lastTouch) >= 25 * 60
        if expired, let session { stoppedSessionId = session.id }
        let activitiesAuthorized = ActivityAuthorizationInfo().areActivitiesEnabled
        let appIsActive = UIApplication.shared.applicationState == .active
        let allowed = Self.enabled && !expired && activitiesAuthorized
        let state = FastGymWorkoutAttributes.ContentState(
            startedAt: Date(timeIntervalSince1970: (session?.startedAt ?? 0) / 1000),
            exerciseName: session?.exercises.last(where: { !$0.loggedSets.isEmpty })?.name ?? "Workout in progress",
            sets: session?.exercises.reduce(0) { $0 + $1.loggedSets.count } ?? 0,
            breakEnd: store.breakEnd,
            expiresAt: lastTouch.addingTimeInterval(25 * 60),
            exerciseCount: session?.exercises.count ?? 0,
            breakDurationSeconds: GymStore.breakDuration,
            sessionEndDate: session?.endedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
            inactivityDeadline: lastTouch.addingTimeInterval(25 * 60),
            offersCheckIn: session.map {
                GymCheckIn.isOffered(forSession: $0.id, startedAt: $0.startedAt, hasExercises: !$0.exercises.isEmpty)
            } ?? false
        )
        let staleDate = Self.staleDate(for: state, now: now)
        // A new ActivityContent snapshot also triggers a redraw at the break
        // boundary when the app is running. While suspended, ActivityKit can
        // still invalidate the original snapshot at its stale date.
        let breakExpiresNext = state.breakEnd == staleDate && staleDate > now
        scheduleBreakRefresh(at: allowed && session != nil && breakExpiresNext ? staleDate : nil)
        let activity = Activity<FastGymWorkoutAttributes>.activities.first { $0.attributes.sessionId == session?.id }
        let canRefreshOvertime = activity.map { activity in
            Self.canRefreshOvertime(state, from: activity.content, now: now)
        } ?? false
        let canPublish = allowed && (appIsActive || canRefreshOvertime)
        guard previous?.state != state || previous?.staleDate != staleDate || session == nil || !allowed else { return }
        if session != nil, canPublish {
            previous = (state, staleDate)
        } else {
            previous = nil
        }
        lastPublish = now
        let prior = work
        work = Task {
            await prior?.value
            guard !Task.isCancelled else { return }
            for existing in Activity<FastGymWorkoutAttributes>.activities where existing.attributes.sessionId != session?.id || expired || !Self.enabled {
                await existing.end(nil, dismissalPolicy: .immediate)
            }
            guard let session else { return }
            let content = ActivityContent(state: state, staleDate: staleDate)
            if let activity = Activity<FastGymWorkoutAttributes>.activities.first(where: { $0.attributes.sessionId == session.id }) {
                if activity.activityState == .dismissed || activity.activityState == .ended {
                    // User dismissed (or the system ended) this session's activity.
                    stoppedSessionId = session.id
                    return
                }
                guard allowed else { return }
                // An intent can reset the Live Activity while the app is in
                // the background. Only refresh the break that's still shown.
                guard appIsActive || Self.canRefreshOvertime(state, from: activity.content, now: now) else { return }
                await activity.update(content)
            } else {
                guard Self.shouldRequestActivity(
                    sessionId: session.id,
                    hasExistingActivity: false,
                    stoppedSessionId: stoppedSessionId,
                    enabled: Self.enabled,
                    expired: expired,
                    activitiesAuthorized: activitiesAuthorized,
                    appIsActive: appIsActive
                ) else { return }
                do {
                    _ = try Activity.request(
                        attributes: FastGymWorkoutAttributes(
                            sessionId: session.id,
                            startedAt: Date(timeIntervalSince1970: session.startedAt / 1000)
                        ),
                        content: content
                    )
                    UserDefaults.standard.set(session.id, forKey: Self.startedSessionKey)
                } catch { /* Live Activities never block logging a workout. */ }
            }
        }
    }

    private func scheduleBreakRefresh(at deadline: Date?) {
        guard breakRefreshTimer?.fireDate != deadline else { return }
        breakRefreshTimer?.invalidate()
        breakRefreshTimer = nil
        guard let deadline else { return }
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.breakRefreshTimer = nil
                self?.sync()
            }
        }
        breakRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}

extension WorkoutLiveActivity {
    static func canRefreshOvertime(
        _ state: FastGymWorkoutAttributes.ContentState,
        from content: ActivityContent<FastGymWorkoutAttributes.ContentState>,
        now: Date
    ) -> Bool {
        guard let deadline = state.breakEnd, deadline <= now else { return false }
        return content.state.breakEnd == deadline && content.staleDate == deadline
    }

    /// Use the rest deadline as the next invalidation while counting down.
    /// Overtime already renders from the deadline, so its content stays fresh
    /// until the inactivity deadline.
    static func staleDate(for state: FastGymWorkoutAttributes.ContentState, now: Date) -> Date {
        guard let breakEnd = state.breakEnd, breakEnd > now else { return state.expiresAt }
        return min(breakEnd, state.expiresAt)
    }
}

final class WorkoutTouchWindow: UIWindow {
    override func sendEvent(_ event: UIEvent) {
        super.sendEvent(event)
        if event.allTouches?.contains(where: { $0.phase == .began || $0.phase == .moved || $0.phase == .ended }) == true {
            WorkoutLiveActivity.shared.touched()
        }
    }
}
