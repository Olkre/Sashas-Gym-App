import XCTest
@testable import FastGym

@MainActor
final class WorkoutRemindersTests: XCTestCase {
    private var workoutFixtures: [(GymStore, URL, String)] = []

    private func workoutStore() throws -> GymStore {
        let id = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let defaults = UserDefaults(suiteName: id)!
        let api = ConvexClient(deployment: URL(string: "https://reminder-tests.invalid")!)
        let claims = Data(#"{"sub":"reminder-athlete","exp":4102444800}"#.utf8).base64EncodedString()
        api.token = "header.\(claims).signature"
        let store = GymStore(client: api, journalDirectory: directory, startsServices: false, breakDefaults: defaults)
        workoutFixtures.append((store, directory, id))
        let workout = try JSONDecoder().decode(WorkoutSession.self, from: Data(#"{"_id":"reminder-workout","startedAt":1000,"status":"active","exercises":[]}"#.utf8))
        try WorkoutJournal(directory: directory).save(.init(session: workout), account: XCTUnwrap(store.workoutJournalAccountKey))
        try store.restoreWorkoutJournal()
        store.networkChanged(available: false)
        return store
    }

    private final class FakeCenter: ReminderCenter {
        var granted = true
        var pending: [WorkoutReminder: ScheduledReminder] = [:]
        var cancels: [[WorkoutReminder]] = []
        var removedDelivered: [[WorkoutReminder]] = []
        func schedule(_ reminder: ScheduledReminder) { pending[reminder.kind] = reminder }
        func cancel(_ kinds: [WorkoutReminder]) { cancels.append(kinds); kinds.forEach { pending[$0] = nil } }
        func removeDelivered(_ kinds: [WorkoutReminder]) { removedDelivered.append(kinds) }
        func requestAuthorization() async -> Bool { granted }
    }

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func target(_ name: String, _ current: Int, _ goal: Int) -> WeeklyTarget {
        WeeklyTarget(id: name == "All" ? "all" : name.lowercased(), name: name, currentSets: current, targetSets: goal, lastTrainedAt: nil)
    }

    override func setUp() {
        super.setUp()
        WorkoutReminder.allCases.forEach { $0.isEnabled = false }
    }

    override func tearDown() {
        for (store, directory, suite) in workoutFixtures {
            store.deactivate()
            try? FileManager.default.removeItem(at: directory)
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        workoutFixtures = []
        WorkoutReminder.allCases.forEach { $0.isEnabled = false }
        super.tearDown()
    }

    // MARK: Rest

    func testRestFiresAtBreakEndAndSkipsFinishedBreaks() {
        let now = date(15, 10)
        XCTAssertEqual(ReminderPlan.rest(breakEnd: now.addingTimeInterval(180), now: now)?.fireDate, now.addingTimeInterval(180))
        XCTAssertNil(ReminderPlan.rest(breakEnd: nil, now: now))
        XCTAssertNil(ReminderPlan.rest(breakEnd: now.addingTimeInterval(-30), now: now), "An overdue break must not notify")
        XCTAssertNil(ReminderPlan.rest(breakEnd: now.addingTimeInterval(2), now: now))
    }

    // MARK: Streak

    func testStreakReminderWaitsForTheDayAfterTheAllowedRestDay() {
        // Last workout Friday the 13th: Saturday is the rest day, Sunday ends the streak.
        let days = ["2026-11-10", "2026-11-12", "2026-11-13"]
        let saturday = ReminderPlan.streak(workoutDays: days, streak: 5, liveWorkoutToday: false, now: date(14, 9), calendar: calendar)
        XCTAssertEqual(saturday?.fireDate, date(15, 18))
        let trainedToday = ReminderPlan.streak(workoutDays: days, streak: 5, liveWorkoutToday: false, now: date(13, 20), calendar: calendar)
        XCTAssertEqual(trainedToday?.fireDate, date(15, 18))
    }

    func testStreakReminderOnTheRiskDayUsesTheLaterSlotThenGivesUp() {
        let days = ["2026-11-12", "2026-11-13"]
        func plan(_ now: Date, live: Bool = false) -> ScheduledReminder? {
            ReminderPlan.streak(workoutDays: days, streak: 3, liveWorkoutToday: live, now: now, calendar: calendar)
        }
        XCTAssertEqual(plan(date(15, 8))?.fireDate, date(15, 18))
        XCTAssertEqual(plan(date(15, 18, minute: 30))?.fireDate, date(15, 21))
        XCTAssertNil(plan(date(15, 22)))
        XCTAssertNil(plan(date(16, 9)), "A streak that already ended has nothing to save")
        XCTAssertEqual(plan(date(15, 8), live: true)?.fireDate, date(17, 18), "A workout in progress counts for today")
    }

    func testStreakReminderNeedsAStreakWorthKeeping() {
        XCTAssertNil(ReminderPlan.streak(workoutDays: ["2026-11-14"], streak: 1, liveWorkoutToday: false, now: date(15, 9), calendar: calendar))
        XCTAssertNil(ReminderPlan.streak(workoutDays: [], streak: 0, liveWorkoutToday: false, now: date(15, 9), calendar: calendar))
    }

    // MARK: Weekly targets

    func testWeeklyNudgeIsThursdayEveningAndNamesTheFurthestBehind() throws {
        // Sunday 15 Nov 2026 starts the server's week; Thursday is the 19th.
        let targets = [target("Chest", 6, 12), target("Back", 1, 12), target("Biceps", 10, 10), target("Legs", 0, 8), target("All", 17, 42)]
        let nudge = try XCTUnwrap(ReminderPlan.weeklyTargets(targets, now: date(15, 9), calendar: calendar))
        XCTAssertEqual(nudge.fireDate, date(19, 18))
        XCTAssertTrue(nudge.body.hasPrefix("Legs, Back and 1 more"), nudge.body)
        XCTAssertEqual(ReminderPlan.weeklyTargets(targets, now: date(21, 9), calendar: calendar)?.fireDate, nil, "Saturday is too late for this week")
        XCTAssertEqual(ReminderPlan.weeklyTargets(targets, now: date(19, 19), calendar: calendar)?.fireDate, date(19, 21))
    }

    func testWeeklyNudgeIsSkippedWhenEveryTargetIsMetOrUnset() {
        XCTAssertNil(ReminderPlan.weeklyTargets([target("Chest", 12, 12), target("Back", 3, 0), target("All", 2, 40)], now: date(15, 9), calendar: calendar))
        XCTAssertNil(ReminderPlan.weeklyTargets([], now: date(15, 9), calendar: calendar))
    }

    // MARK: Scheduling

    func testRemindersStayOffUntilEnabledAndPermissionIsGranted() async throws {
        let center = FakeCenter()
        let reminders = WorkoutReminders(center: center)
        let store = try workoutStore()
        reminders.start(store: store)
        store.startBreak()
        XCTAssertNotNil(store.breakEnd)
        XCTAssertTrue(center.pending.isEmpty)

        center.granted = false
        let refused = await reminders.setEnabled(true, for: .restTimer)
        XCTAssertFalse(refused)
        XCTAssertFalse(WorkoutReminder.restTimer.isEnabled)
        XCTAssertTrue(center.pending.isEmpty)

        center.granted = true
        let allowed = await reminders.setEnabled(true, for: .restTimer)
        XCTAssertTrue(allowed)
        XCTAssertEqual(center.pending[.restTimer]?.fireDate, store.breakEnd)
        store.setBreakEnd(nil)
    }

    func testRestReminderFollowsTheBreakTimer() async throws {
        let center = FakeCenter()
        let reminders = WorkoutReminders(center: center)
        let store = try workoutStore()
        store.setBreakEnd(nil)
        reminders.start(store: store)
        _ = await reminders.setEnabled(true, for: .restTimer)

        store.startBreak(duration: 90)
        XCTAssertEqual(center.pending[.restTimer]?.fireDate, store.breakEnd)
        store.startBreak(duration: 120)
        XCTAssertEqual(center.pending[.restTimer]?.fireDate, store.breakEnd, "Restarting the break moves the notification")
        store.setBreakEnd(nil)
        XCTAssertNil(center.pending[.restTimer], "Stopping the break removes it")
    }

    func testAStaleRequestFromAnEarlierLaunchIsRemovedWhenNothingIsDue() async {
        let center = FakeCenter()
        center.pending[.weeklyTargets] = ScheduledReminder(kind: .weeklyTargets, title: "", body: "", fireDate: .distantFuture)
        let reminders = WorkoutReminders(center: center)
        _ = await reminders.setEnabled(true, for: .weeklyTargets)
        reminders.update(targets: [target("Chest", 12, 12)])
        XCTAssertNil(center.pending[.weeklyTargets])
    }

    func testSignOutClearsEveryReminder() async {
        let center = FakeCenter()
        let reminders = WorkoutReminders(center: center)
        _ = await reminders.setEnabled(true, for: .weeklyTargets)
        reminders.update(targets: [target("Chest", 0, 12)])
        // Scheduled unless the test runs after Thursday 21:00; either way clear must cancel all.
        reminders.clear()
        XCTAssertTrue(center.pending.isEmpty)
        XCTAssertEqual(center.cancels.last, WorkoutReminder.allCases)
    }

    func testRestNotificationExpiresThreeMinutesAfterItFires() throws {
        let fire = date(15, 9)
        let rest = try XCTUnwrap(ReminderPlan.rest(breakEnd: fire, now: fire.addingTimeInterval(-60)))
        XCTAssertEqual(ReminderPlan.restExpiry(for: rest), fire.addingTimeInterval(180))
        let streak = ScheduledReminder(kind: .streak, title: "", body: "", fireDate: fire)
        XCTAssertNil(ReminderPlan.restExpiry(for: streak), "Only the rest alert expires")
    }

    func testDeliveredRestAlertIsRemovedWhenTheBreakChangesOrTheAppReturns() async throws {
        let center = FakeCenter()
        let reminders = WorkoutReminders(center: center)
        let store = try workoutStore()
        store.setBreakEnd(nil)
        reminders.start(store: store)
        _ = await reminders.setEnabled(true, for: .restTimer)

        center.removedDelivered = []
        store.startBreak(duration: 90)
        XCTAssertEqual(center.removedDelivered.last, [.restTimer], "A new break clears the last one's alert")
        center.removedDelivered = []
        store.startBreak(duration: 120)
        XCTAssertEqual(center.removedDelivered.last, [.restTimer], "Restarting clears it too")
        center.removedDelivered = []
        XCTAssertTrue(reminders.hasActiveRestExpiry)
        reminders.appBecameActive()
        XCTAssertEqual(center.removedDelivered.first, [.restTimer], "Returning to the app clears it")
        XCTAssertTrue(reminders.hasActiveRestExpiry, "Foregrounding mid-rest keeps the 3-minute removal armed")
        XCTAssertNotNil(center.pending[.restTimer], "The pending request for a running break stays")
        store.setBreakEnd(nil)
        XCTAssertNil(center.pending[.restTimer])
        XCTAssertEqual(center.cancels.last, [.restTimer], "Stopping the break cancels pending and delivered")
    }
}
