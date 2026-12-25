import XCTest
@testable import FastGym

final class BodyWeightTrendTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        return calendar
    }()

    private func date(_ day: Int, hour: Int = 8) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    private func trend(_ weights: [Int: Double], today: Int = 15) -> BodyWeightTrend {
        BodyWeightTrend(samples: weights.map { (weightLb: $0.value, date: date($0.key)) }, now: date(today, hour: 12), calendar: calendar)
    }

    func testEmptyHistoryHasNoTrend() {
        let trend = trend([:])
        XCTAssertTrue(trend.days.isEmpty)
        XCTAssertNil(trend.currentLb)
        XCTAssertNil(trend.daysSinceLast)
        XCTAssertEqual(trend.streak, 0)
        XCTAssertFalse(trend.loggedToday)
        XCTAssertEqual(trend.daysToBaseline, 4)
    }

    func testSameDayWeighInsAverageIntoOneDay() {
        let trend = BodyWeightTrend(
            samples: [(180, date(15, hour: 7)), (182, date(15, hour: 21))], now: date(15, hour: 22), calendar: calendar)
        XCTAssertEqual(trend.days.count, 1)
        XCTAssertEqual(trend.days[0].weightLb, 181, accuracy: 0.001)
        XCTAssertTrue(trend.loggedToday)
    }

    func testBaselineAveragesTheWeekEndingOnEachDay() {
        // Daily weigh-ins, 14 days, dropping a pound a day from 200.
        let trend = trend(Dictionary(uniqueKeysWithValues: (2...15).map { ($0, 200 - Double($0 - 2)) }))
        XCTAssertTrue(trend.hasBaseline)
        // Latest day weighs 187; its week is 187...193, average 190.
        XCTAssertEqual(trend.days.last?.baselineLb ?? 0, 190, accuracy: 0.001)
        XCTAssertEqual(trend.currentLb ?? 0, 190, accuracy: 0.001)
        XCTAssertEqual(trend.weeklyChangeLb ?? 0, -7, accuracy: 0.001)
    }

    func testSparseWeighInsFallBackToTheLatestValue() {
        let trend = trend([10: 181, 14: 180])
        XCTAssertFalse(trend.hasBaseline)
        XCTAssertNil(trend.weeklyChangeLb)
        XCTAssertEqual(trend.currentLb, 180)
        XCTAssertEqual(trend.changeSinceLastLb ?? 0, -1, accuracy: 0.001)
        XCTAssertEqual(trend.daysSinceLast, 1)
        XCTAssertEqual(trend.daysToBaseline, 2)
    }

    func testStreakSurvivesUntilTodayIsMissed() {
        XCTAssertEqual(trend([12: 180, 13: 180, 14: 180]).streak, 3, "today is still open")
        XCTAssertEqual(trend([12: 180, 13: 180, 14: 180, 15: 180]).streak, 4)
        XCTAssertEqual(trend([11: 180, 12: 180, 13: 180]).streak, 0, "yesterday was missed")
    }

    func testLastWeekFlagsEndToday() {
        let trend = trend([9: 180, 13: 180, 15: 180])
        XCTAssertEqual(trend.lastWeek, [true, false, false, false, true, false, true])
    }

    func testGoalProgressWhenLosing() {
        let goal = BodyWeightGoal(targetLb: 180, startLb: 200)
        XCTAssertEqual(goal.progress(currentLb: 195), 0.25, accuracy: 0.001)
        XCTAssertEqual(goal.remainingLb(currentLb: 195), 15, accuracy: 0.001)
        XCTAssertEqual(goal.progress(currentLb: 205), 0, "above the start is no progress")
        XCTAssertTrue(goal.reached(currentLb: 179.5))
        XCTAssertEqual(goal.progress(currentLb: 179.5), 1)
        XCTAssertEqual(goal.remainingLb(currentLb: 179.5), 0)
        XCTAssertTrue(goal.isToward(changeLb: -0.5))
        XCTAssertFalse(goal.isToward(changeLb: 0.5))
    }

    func testGoalProgressWhenGaining() {
        let goal = BodyWeightGoal(targetLb: 160, startLb: 150)
        XCTAssertEqual(goal.progress(currentLb: 155), 0.5, accuracy: 0.001)
        XCTAssertFalse(goal.reached(currentLb: 155))
        XCTAssertTrue(goal.reached(currentLb: 160))
        XCTAssertTrue(goal.isToward(changeLb: 0.5))
    }

    func testGoalIsStoredPerAccount() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        BodyWeightGoal.save(BodyWeightGoal(targetLb: 170, startLb: 185), account: "a", defaults: defaults)
        XCTAssertEqual(BodyWeightGoal.load(account: "a", defaults: defaults), BodyWeightGoal(targetLb: 170, startLb: 185))
        XCTAssertNil(BodyWeightGoal.load(account: "b", defaults: defaults))
        BodyWeightGoal.save(nil, account: "a", defaults: defaults)
        XCTAssertNil(BodyWeightGoal.load(account: "a", defaults: defaults))
    }

    func testPeriodSummarisesOnlyItsRange() {
        // A pound a day down from 200 on Nov 2...15; the last 7 days are Nov 9...15.
        let trend = trend(Dictionary(uniqueKeysWithValues: (2...15).map { ($0, 200 - Double($0 - 2)) }))
        let week = trend.period(lastDays: 7, now: date(15, hour: 12), calendar: calendar)!
        XCTAssertEqual(week.days.count, 7)
        XCTAssertEqual(week.spanDays, 7)
        XCTAssertEqual(week.changeLb!, -6, accuracy: 0.001)
        XCTAssertEqual(week.lowest.weightLb, 187, accuracy: 0.001)
        XCTAssertEqual(week.highest.weightLb, 193, accuracy: 0.001)
        XCTAssertEqual(week.weeklyRateLb!, -7, accuracy: 0.001)
        let all = trend.period(lastDays: nil, now: date(15, hour: 12), calendar: calendar)!
        XCTAssertEqual(all.days.count, 14)
        XCTAssertEqual(all.spanDays, 14)
    }

    func testPeriodSpanStartsAtFirstWeighInAndRateNeedsAWeek() {
        let trend = trend([12: 180, 14: 181, 15: 179])
        let month = trend.period(lastDays: 30, now: date(15, hour: 12), calendar: calendar)!
        XCTAssertEqual(month.spanDays, 4)
        XCTAssertNil(month.weeklyRateLb)
        XCTAssertNil(trend.period(lastDays: 7, now: date(25, hour: 12), calendar: calendar))
    }

    func testChangeComparesWithAWeighInNearTheCutoff() {
        let trend = trend([1: 190, 8: 186, 15: 184])
        XCTAssertEqual(trend.change(overDays: 7, now: date(15, hour: 12), calendar: calendar)!, -2, accuracy: 0.001)
        XCTAssertEqual(trend.change(overDays: 14, now: date(15, hour: 12), calendar: calendar)!, -6, accuracy: 0.001)
        // Nothing near 90 days ago.
        XCTAssertNil(trend.change(overDays: 90, now: date(15, hour: 12), calendar: calendar))
    }

    func testGoalEstimateOnlyWhenHeadingTowardIt() {
        let goal = BodyWeightGoal(targetLb: 170, startLb: 190)
        let now = date(15, hour: 12)
        let eta = goal.estimatedDate(currentLb: 180, weeklyRateLb: -1, now: now)!
        XCTAssertEqual(eta.timeIntervalSince(now) / 86_400, 70, accuracy: 0.01)
        XCTAssertNil(goal.estimatedDate(currentLb: 180, weeklyRateLb: 0.5, now: now))
        XCTAssertNil(goal.estimatedDate(currentLb: 169, weeklyRateLb: -1, now: now))
        XCTAssertNil(goal.estimatedDate(currentLb: 180, weeklyRateLb: -0.01, now: now))
    }
}
