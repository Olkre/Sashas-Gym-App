import ActivityKit
import Foundation
import Combine
import UIKit

@MainActor
final class WorkoutLiveActivityController {
    static let interactionNotification = Notification.Name("WorkoutLiveActivityInteraction")
    private var inactivityTask: Task<Void, Never>?
    private var interactionObserver: AnyCancellable?
    private var foregroundObserver: AnyCancellable?
    private var expiredSessionStartDate: Date? {
        didSet { UserDefaults.standard.set(expiredSessionStartDate, forKey: Self.expiredSessionKey) }
    }
    private static let expiredSessionKey = "workoutLiveActivity.expiredSessionStartDate"

    init() {
        expiredSessionStartDate = UserDefaults.standard.object(forKey: Self.expiredSessionKey) as? Date
        interactionObserver = NotificationCenter.default.publisher(for: Self.interactionNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.recordInteraction() }
            }
        foregroundObserver = NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.checkInactivity() }
            }
        checkInactivity()
    }

    private func recordInteraction() {
        checkInactivity()
        guard var state = lastRequestedState else { return }
        state.inactivityDeadline = Date().addingTimeInterval(25 * 60)
        lastRequestedState = state
        if let activity { enqueueUpdate(activity, state: state) }
        scheduleInactivity(state: state)
    }

    private func checkInactivity() {
        let systemState = activity?.content.state
            ?? Activity<WorkoutSessionAttributes>.activities.first?.content.state
        let candidates = [lastRequestedState, systemState].compactMap { $0 }
        guard let state = candidates.max(by: {
            ($0.inactivityDeadline ?? .distantPast) < ($1.inactivityDeadline ?? .distantPast)
        }),
              let deadline = state.inactivityDeadline, deadline <= Date() else {
            if let state = systemState, let deadline = state.inactivityDeadline,
               deadline > Date(), deadline != lastRequestedState?.inactivityDeadline {
                lastRequestedState = state
                scheduleInactivity(state: state)
            }
            return
        }
        expiredSessionStartDate = state.sessionStartDate
        endAll(sessionStartDate: state.sessionStartDate, exerciseCount: state.exerciseCount,
               setCount: state.setCount, breakEndDate: nil,
               breakDurationSeconds: state.breakDurationSeconds)
    }

    private func scheduleInactivity(state: WorkoutSessionAttributes.ContentState) {
        inactivityTask?.cancel()
        guard let deadline = state.inactivityDeadline else { return }
        inactivityTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            } catch { return }
            guard !Task.isCancelled else { return }
            self?.checkInactivity()
        }
    }

    private var activity: Activity<WorkoutSessionAttributes>?
    private var updateTask: Task<Void, Never>?
    private var breakCompletionTask: Task<Void, Never>?
    private var scheduledBreakEndDate: Date?
    private var lastRequestedState: WorkoutSessionAttributes.ContentState?
    private var endingActivityIDs: Set<String> = []

    func startOrUpdate(
        sessionStartDate: Date,
        exerciseCount: Int,
        setCount: Int,
        breakEndDate: Date?,
        breakDurationSeconds: Double
    ) {
        checkInactivity()
        // Passive data refreshes must not recreate an expired workout activity.
        guard expiredSessionStartDate != sessionStartDate else { return }
        let restoredState = activity?.content.state
            ?? Activity<WorkoutSessionAttributes>.activities.first?.content.state
        let deadline = (lastRequestedState ?? restoredState).flatMap {
            $0.sessionStartDate == sessionStartDate ? $0.inactivityDeadline : nil
        } ?? Date().addingTimeInterval(25 * 60)
        let state = WorkoutSessionAttributes.ContentState(
            sessionStartDate: sessionStartDate,
            sessionEndDate: nil,
            exerciseCount: exerciseCount,
            setCount: setCount,
            breakEndDate: breakEndDate,
            breakDurationSeconds: breakDurationSeconds,
            inactivityDeadline: deadline
        )
        scheduleInactivity(state: state)

        let reusableSystemActivity = Activity<WorkoutSessionAttributes>.activities.first {
            !endingActivityIDs.contains($0.id)
        }
        if let activity = activity ?? reusableSystemActivity {
            self.activity = activity
            if state != lastRequestedState {
                lastRequestedState = state
                enqueueUpdate(activity, state: state)
            }
            scheduleBreakCompletionAlert(for: activity, state: state)
            return
        }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return
        }

        do {
            activity = try Activity.request(
                attributes: WorkoutSessionAttributes(workoutName: "SashasGym"),
                content: activityContent(for: state),
                pushType: nil
            )
            lastRequestedState = state
            if let activity {
                scheduleBreakCompletionAlert(for: activity, state: state)
            }
        } catch {
            assertionFailure("Could not start workout live activity: \(error.localizedDescription)")
        }
    }

    func end(
        sessionStartDate: Date?,
        exerciseCount: Int,
        setCount: Int,
        breakEndDate: Date?,
        breakDurationSeconds: Double
    ) {
        endAll(
            sessionStartDate: sessionStartDate,
            exerciseCount: exerciseCount,
            setCount: setCount,
            breakEndDate: breakEndDate,
            breakDurationSeconds: breakDurationSeconds
        )
    }

    func discard(
        sessionStartDate: Date?,
        exerciseCount: Int,
        setCount: Int,
        breakEndDate: Date?,
        breakDurationSeconds: Double
    ) {
        endAll(
            sessionStartDate: sessionStartDate,
            exerciseCount: exerciseCount,
            setCount: setCount,
            breakEndDate: breakEndDate,
            breakDurationSeconds: breakDurationSeconds
        )
    }

    private func endAll(
        sessionStartDate: Date?,
        exerciseCount: Int,
        setCount: Int,
        breakEndDate: Date?,
        breakDurationSeconds: Double
    ) {
        inactivityTask?.cancel()
        inactivityTask = nil
        breakCompletionTask?.cancel()
        breakCompletionTask = nil
        scheduledBreakEndDate = nil
        lastRequestedState = nil

        // The controller is recreated whenever the app launches. End every
        // system-owned activity as well so restored or duplicate activities
        // cannot remain visible after the workout session has ended.
        var activities = Activity<WorkoutSessionAttributes>.activities
        if let activity, !activities.contains(where: { $0.id == activity.id }) {
            activities.append(activity)
        }

        guard !activities.isEmpty else {
            return
        }
        let activityIDs = Set(activities.map(\.id))
        endingActivityIDs.formUnion(activityIDs)

        let state = WorkoutSessionAttributes.ContentState(
            sessionStartDate: sessionStartDate ?? Date(),
            sessionEndDate: Date(),
            exerciseCount: exerciseCount,
            setCount: setCount,
            breakEndDate: breakEndDate,
            breakDurationSeconds: breakDurationSeconds
        )

        let previousUpdateTask = updateTask
        updateTask = Task { [weak self] in
            guard let self else { return }
            await previousUpdateTask?.value
            for activity in activities {
                await activity.end(
                    self.activityContent(for: state),
                    dismissalPolicy: .immediate
                )
            }
            self.endingActivityIDs.subtract(activityIDs)
        }

        self.activity = nil
    }

    var currentBreakEndDate: Date? {
        let reusableSystemActivity = Activity<WorkoutSessionAttributes>.activities.first {
            !endingActivityIDs.contains($0.id)
        }
        return (activity ?? reusableSystemActivity)?.content.state.breakEndDate
    }

    private func enqueueUpdate(
        _ activity: Activity<WorkoutSessionAttributes>,
        state: WorkoutSessionAttributes.ContentState
    ) {
        let previousUpdateTask = updateTask
        updateTask = Task {
            await previousUpdateTask?.value
            await activity.update(activityContent(for: state))
        }
    }

    /// The break deadline doubles as a system-scheduled view invalidation.
    /// At this date ActivityKit flips `context.isStale`, allowing the widget to
    /// add the overflow sign without polling or requiring the app to be awake.
    private func activityContent(
        for state: WorkoutSessionAttributes.ContentState
    ) -> ActivityContent<WorkoutSessionAttributes.ContentState> {
        ActivityContent(state: state, staleDate: state.breakEndDate ?? state.inactivityDeadline)
    }

    private func scheduleBreakCompletionAlert(
        for activity: Activity<WorkoutSessionAttributes>,
        state: WorkoutSessionAttributes.ContentState
    ) {
        guard let breakEndDate = state.breakEndDate, breakEndDate > Date() else {
            breakCompletionTask?.cancel()
            breakCompletionTask = nil
            scheduledBreakEndDate = nil
            return
        }

        guard scheduledBreakEndDate != breakEndDate else {
            return
        }

        breakCompletionTask?.cancel()
        scheduledBreakEndDate = breakEndDate
        breakCompletionTask = Task { [weak self] in
            let waitDuration = breakEndDate.timeIntervalSinceNow
            guard waitDuration > 0 else { return }

            do {
                try await Task.sleep(for: .seconds(waitDuration))
            } catch {
                return
            }

            guard !Task.isCancelled else { return }
            await self?.alertBreakCompletion(for: activity, expectedEndDate: breakEndDate)
        }
    }

    private func alertBreakCompletion(
        for scheduledActivity: Activity<WorkoutSessionAttributes>,
        expectedEndDate: Date
    ) async {
        defer {
            breakCompletionTask = nil
            scheduledBreakEndDate = nil
        }

        guard let activity = activity ?? Activity<WorkoutSessionAttributes>.activities.first,
              activity.id == scheduledActivity.id,
              activity.content.state.breakEndDate == expectedEndDate else {
            return
        }

        // On iPhone, an alert update briefly expands the Live Activity in the
        // Dynamic Island. This happens once per break, rather than repeatedly
        // polling or sending a separate notification.
        let alert = AlertConfiguration(
            title: "Break finished",
            body: "Ready for your next set?",
            sound: .default
        )
        await activity.update(
            activityContent(for: activity.content.state),
            alertConfiguration: alert
        )
    }
}
