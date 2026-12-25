import UIKit
import UserNotifications

/// The three opt-in local notifications. Each has its own switch in Profile
/// and at most one pending request, replaced whenever its inputs change.
enum WorkoutReminder: String, CaseIterable {
    case restTimer, streak, weeklyTargets

    var identifier: String { "FastGym.reminder.\(rawValue)" }
    private var preferenceKey: String { "FastGym.reminder.\(rawValue).enabled" }

    /// Off until the person turns it on, which is also when iOS asks for permission.
    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: preferenceKey) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: preferenceKey) }
    }
}

struct ScheduledReminder: Equatable {
    var kind: WorkoutReminder
    var title: String
    var body: String
    var fireDate: Date
}

/// When each reminder fires and what it says. Pure, so tests can pin the dates.
enum ReminderPlan {
    /// Reminders that wait for a day fire at 18:00, with a 21:00 second chance
    /// when the app was only opened after six on the day itself.
    static let eveningHour = 18
    static let lastCallHour = 21

    /// Only breaks with this much left get a notification; shorter ones would
    /// fire while the person is still looking at the timer.
    static let minimumRest: TimeInterval = 5

    /// How long a delivered "Rest is over" notification may stay in Notification
    /// Center. After this the app removes it if it is running; otherwise it is
    /// removed as soon as the app is next in front, a new break starts, the
    /// break is stopped, or the workout ends or is cancelled.
    static let restNotificationLifetime: TimeInterval = 3 * 60

    static func restExpiry(for reminder: ScheduledReminder) -> Date? {
        reminder.kind == .restTimer ? reminder.fireDate.addingTimeInterval(restNotificationLifetime) : nil
    }

    static func rest(breakEnd: Date?, now: Date = Date()) -> ScheduledReminder? {
        guard let breakEnd, breakEnd.timeIntervalSince(now) >= minimumRest else { return nil }
        return ScheduledReminder(
            kind: .restTimer, title: AppLanguage.text("Rest is over"),
            body: AppLanguage.text("Time for your next set."), fireDate: breakEnd)
    }

    /// The streak allows one rest day between workouts (`convex/streak.ts`), so
    /// it ends on the second day after the last workout unless that day has one.
    /// `workoutDays` are `home:calendarSummary`'s local "yyyy-MM-dd" days.
    static func streak(
        workoutDays: [String], streak: Int, liveWorkoutToday: Bool,
        now: Date = Date(), calendar: Calendar = .current
    ) -> ScheduledReminder? {
        guard streak >= 2 else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let today = calendar.startOfDay(for: now)
        var last = workoutDays.compactMap(formatter.date(from:)).map(calendar.startOfDay(for:)).filter { $0 <= today }.max()
        // A workout in progress will count for today once it is finished.
        if liveWorkoutToday { last = today }
        guard let last, let riskDay = calendar.date(byAdding: .day, value: 2, to: last), riskDay >= today,
              let fireDate = evening(of: riskDay, now: now, calendar: calendar) else { return nil }
        let days = "\(streak) " + AppLanguage.countUnit(streak, english: ("day", "days"), ukrainian: ("день", "дні", "днів"))
        return ScheduledReminder(
            kind: .streak, title: AppLanguage.text("Your streak ends today"),
            body: String(format: AppLanguage.text("%@ in a row. Log a workout today to keep it."), days),
            fireDate: fireDate)
    }

    /// Thursday evening of the server's Sunday-to-Saturday week, naming the
    /// muscle groups furthest behind. Nothing once every target is met.
    static func weeklyTargets(_ targets: [WeeklyTarget], now: Date = Date(), calendar: Calendar = .current) -> ScheduledReminder? {
        let items = WeeklyProgress.sorted(WeeklyProgress.items(targets: targets, sessionCounts: [:]))
        let behind = items.filter { !$0.isAll && $0.targetSets > 0 && $0.completedSets < $0.targetSets }
        guard !behind.isEmpty else { return nil }
        var week = Calendar(identifier: .gregorian)
        week.timeZone = calendar.timeZone
        week.firstWeekday = 1
        guard let weekStart = week.dateInterval(of: .weekOfYear, for: now)?.start,
              let thursday = week.date(byAdding: .day, value: 4, to: weekStart),
              let fireDate = evening(of: thursday, now: now, calendar: week) else { return nil }
        let names = behind.prefix(2).map { AppLanguage.displayName($0.name, category: "muscle") }
        let body: String
        switch behind.count {
        case 1: body = String(format: AppLanguage.text("%@ is behind this week. There's still time to catch up."), names[0])
        case 2: body = String(format: AppLanguage.text("%@ and %@ are behind this week. There's still time to catch up."), names[0], names[1])
        default: body = String(format: AppLanguage.text("%@, %@ and %d more are behind this week. There's still time to catch up."), names[0], names[1], behind.count - 2)
        }
        return ScheduledReminder(kind: .weeklyTargets, title: AppLanguage.text("This week's target"), body: body, fireDate: fireDate)
    }

    private static func evening(of day: Date, now: Date, calendar: Calendar) -> Date? {
        for hour in [eveningHour, lastCallHour] {
            if let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day), date > now { return date }
        }
        return nil
    }
}

/// The part of `UNUserNotificationCenter` the reminders use; tests replace it.
@MainActor
protocol ReminderCenter: AnyObject {
    func schedule(_ reminder: ScheduledReminder)
    func cancel(_ kinds: [WorkoutReminder])
    /// Takes already delivered notifications out of Notification Center and
    /// leaves pending requests alone.
    func removeDelivered(_ kinds: [WorkoutReminder])
    func requestAuthorization() async -> Bool
}

@MainActor
final class SystemReminderCenter: ReminderCenter {
    private let center = UNUserNotificationCenter.current()

    func schedule(_ reminder: ScheduledReminder) {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.threadIdentifier = reminder.kind.identifier
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, reminder.fireDate.timeIntervalSinceNow), repeats: false)
        // Adding a request with the same identifier replaces the pending one.
        center.add(UNNotificationRequest(identifier: reminder.kind.identifier, content: content, trigger: trigger))
    }

    func cancel(_ kinds: [WorkoutReminder]) {
        let identifiers = kinds.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func removeDelivered(_ kinds: [WorkoutReminder]) {
        center.removeDeliveredNotifications(withIdentifiers: kinds.map(\.identifier))
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }
}

/// Keeps the pending reminders in step with the break timer, Home's calendar
/// summary and the weekly targets. Notifications are not shown while the app
/// is in front, where the timer and Home already say the same thing.
@MainActor
final class WorkoutReminders {
    static let shared = WorkoutReminders()

    private let center: ReminderCenter
    private weak var store: GymStore?
    private var breakObserver: NSObjectProtocol?
    private var streakInput: (workoutDays: [String], streak: Int)?
    private var targets: [WeeklyTarget]?
    private var scheduled: [WorkoutReminder: ScheduledReminder?] = [:]
    private var restExpiry: Task<Void, Never>?

    init(center: ReminderCenter? = nil) {
        self.center = center ?? SystemReminderCenter()
    }

    func start(store: GymStore) {
        guard self.store !== store else { return }
        if let breakObserver { NotificationCenter.default.removeObserver(breakObserver) }
        self.store = store
        breakObserver = NotificationCenter.default.addObserver(forName: GymStore.breakDidChange, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(.restTimer) }
        }
        refresh(.restTimer)
    }

    /// The break timer is on screen again, so a "Rest is over" notification
    /// that fired meanwhile is only noise. Also re-checks the pending one in
    /// case the workout changed while the app was away.
    func appBecameActive() {
        // The expiry task is left running: `refresh` replaces it only when the
        // reminder changes, so a rest still pending keeps its 3-minute removal.
        center.removeDelivered([.restTimer])
        refresh(.restTimer)
    }

    /// From Home's `home:calendarSummary`, after each load.
    func update(workoutDays: [String], streak: Int) {
        streakInput = (workoutDays, streak)
        refresh(.streak)
    }

    /// From the store's `home:recommendedToTrain`, after each confirmed load.
    func update(targets: [WeeklyTarget]) {
        self.targets = targets
        refresh(.weeklyTargets)
    }

    /// Turning a reminder on asks iOS for permission; false means it was refused
    /// and the switch should go back off.
    func setEnabled(_ enabled: Bool, for kind: WorkoutReminder) async -> Bool {
        if enabled, !(await center.requestAuthorization()) {
            kind.isEnabled = false
            refresh(kind)
            return false
        }
        kind.isEnabled = enabled
        refresh(kind)
        return true
    }

    /// Sign-out: another account's streak and targets must not notify here.
    func clear() {
        streakInput = nil
        targets = nil
        scheduled = [:]
        restExpiry?.cancel()
        center.cancel(WorkoutReminder.allCases)
    }

    private func refresh(_ kind: WorkoutReminder, now: Date = Date()) {
        let reminder: ScheduledReminder?
        if !kind.isEnabled {
            reminder = nil
        } else {
            switch kind {
            case .restTimer:
                reminder = ReminderPlan.rest(breakEnd: store?.breakEnd, now: now)
            case .streak:
                guard let streakInput else { return }
                let live = store?.session.map { Calendar.current.isDate(Date(timeIntervalSince1970: $0.startedAt / 1000), inSameDayAs: now) } ?? false
                reminder = ReminderPlan.streak(workoutDays: streakInput.workoutDays, streak: streakInput.streak, liveWorkoutToday: live, now: now)
            case .weeklyTargets:
                guard let targets else { return }
                reminder = ReminderPlan.weeklyTargets(targets, now: now)
            }
        }
        // A missing entry means this launch hasn't decided yet: a request left
        // pending by an earlier launch still has to be replaced or removed.
        if let known = scheduled[kind], known == reminder { return }
        scheduled[kind] = .some(reminder)
        if kind == .restTimer {
            // The previous break's alert must not outlive the break it was for.
            restExpiry?.cancel()
            center.removeDelivered([kind])
        }
        if let reminder { center.schedule(reminder) } else { center.cancel([kind]) }
        if let reminder { scheduleRestExpiry(for: reminder, now: now) }
    }

    var hasActiveRestExpiry: Bool { restExpiry.map { !$0.isCancelled } ?? false }

    /// Removes the delivered notification a few minutes after it fires, for as
    /// long as the process is alive. A suspended app cannot run code, so
    /// `appBecameActive` is the backstop.
    private func scheduleRestExpiry(for reminder: ScheduledReminder, now: Date) {
        guard let expiry = ReminderPlan.restExpiry(for: reminder) else { return }
        restExpiry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, expiry.timeIntervalSince(now)) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.center.removeDelivered([reminder.kind])
        }
    }
}
