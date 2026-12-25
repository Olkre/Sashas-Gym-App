import Foundation

/// Turns raw weigh-ins into what the tracker shows: one value per day, a
/// 7-day baseline that smooths out daily swings, and the weigh-in streak.
struct BodyWeightTrend {
    struct Day: Equatable, Identifiable {
        /// Start of the day the weigh-ins belong to.
        let date: Date
        /// Average of that day's weigh-ins.
        let weightLb: Double
        /// Average of the weigh-in days in the week ending on this day.
        let baselineLb: Double
        var id: Date { date }
    }

    /// Weigh-in days a week needs before its average counts as a baseline.
    static let baselineDays = 4

    /// Oldest first, one per day that has a weigh-in.
    let days: [Day]
    /// Consecutive days with a weigh-in, ending today (or yesterday while today is still open).
    let streak: Int
    let loggedToday: Bool
    /// The seven days ending today, oldest first: did that day get a weigh-in?
    let lastWeek: [Bool]
    /// Whole days since the latest weigh-in; nil without any.
    let daysSinceLast: Int?
    /// True when the week ending on the latest weigh-in has enough days to average.
    let hasBaseline: Bool
    /// The baseline now minus the baseline a week earlier; nil unless both exist.
    let weeklyChangeLb: Double?

    init(samples: [(weightLb: Double, date: Date)], now: Date = Date(), calendar: Calendar = .current) {
        var byDay: [Date: [Double]] = [:]
        for sample in samples { byDay[calendar.startOfDay(for: sample.date), default: []].append(sample.weightLb) }
        let raw = byDay.map { (date: $0.key, weightLb: $0.value.reduce(0, +) / Double($0.value.count)) }.sorted { $0.date < $1.date }
        func gap(_ from: Date, _ to: Date) -> Int { calendar.dateComponents([.day], from: from, to: to).day ?? 0 }

        var days: [Day] = []
        var counts: [Int] = []
        var first = 0
        for (index, day) in raw.enumerated() {
            while gap(raw[first].date, day.date) > 6 { first += 1 }
            let window = raw[first...index]
            days.append(Day(date: day.date, weightLb: day.weightLb, baselineLb: window.map(\.weightLb).reduce(0, +) / Double(window.count)))
            counts.append(window.count)
        }
        self.days = days

        let today = calendar.startOfDay(for: now)
        let logged = Set(raw.map(\.date))
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: -offset, to: today) ?? today }
        loggedToday = logged.contains(today)
        lastWeek = (0..<7).reversed().map { logged.contains(day($0)) }
        var streak = 0
        var offset = loggedToday ? 0 : 1
        while logged.contains(day(offset)) { streak += 1; offset += 1 }
        self.streak = streak
        daysSinceLast = days.last.map { max(0, gap($0.date, today)) }

        hasBaseline = (counts.last ?? 0) >= Self.baselineDays
        if hasBaseline, let latest = days.last,
           let index = days.lastIndex(where: { gap($0.date, latest.date) >= 7 }),
           gap(days[index].date, latest.date) <= 13, counts[index] >= Self.baselineDays {
            weeklyChangeLb = latest.baselineLb - days[index].baselineLb
        } else {
            weeklyChangeLb = nil
        }
    }

    /// The number to judge progress by: the baseline when there is one, else the latest weigh-in.
    var currentLb: Double? { days.last.map { hasBaseline ? $0.baselineLb : $0.weightLb } }

    /// Latest weigh-in minus the one before it.
    var changeSinceLastLb: Double? {
        days.count > 1 ? days[days.count - 1].weightLb - days[days.count - 2].weightLb : nil
    }

    /// Weigh-ins still needed this week before a baseline appears.
    var daysToBaseline: Int { max(0, Self.baselineDays - lastWeek.filter { $0 }.count) }
}

extension BodyWeightTrend {
    /// The weigh-ins inside one time range, and what they add up to.
    struct Period {
        /// Oldest first; never empty.
        let days: [Day]
        /// Calendar days the range covers, from its start (or the first weigh-in, if later) through today.
        let spanDays: Int

        /// Latest weigh-in in the range minus the first; nil with only one.
        var changeLb: Double? { days.count > 1 ? days[days.count - 1].weightLb - days[0].weightLb : nil }
        var averageLb: Double { days.map(\.weightLb).reduce(0, +) / Double(days.count) }
        var lowest: Day { days.min { $0.weightLb < $1.weightLb } ?? days[0] }
        var highest: Day { days.max { $0.weightLb < $1.weightLb } ?? days[0] }

        /// Least-squares slope per week, so one heavy morning can't swing it.
        /// Needs three weigh-ins spread over at least six days.
        var weeklyRateLb: Double? {
            guard days.count >= 3, let first = days.first, let last = days.last,
                  last.date.timeIntervalSince(first.date) >= 6 * 86_400 else { return nil }
            let xs = days.map { $0.date.timeIntervalSince(first.date) / 86_400 }
            let ys = days.map(\.weightLb)
            let count = Double(days.count)
            let meanX = xs.reduce(0, +) / count, meanY = ys.reduce(0, +) / count
            let sxx = xs.reduce(0) { $0 + ($1 - meanX) * ($1 - meanX) }
            guard sxx > 0 else { return nil }
            let sxy = zip(xs, ys).reduce(0) { $0 + ($1.0 - meanX) * ($1.1 - meanY) }
            return sxy / sxx * 7
        }
    }

    /// The last `lastDays` days including today, or everything when nil.
    func period(lastDays: Int?, now: Date = Date(), calendar: Calendar = .current) -> Period? {
        guard let firstLogged = days.first?.date else { return nil }
        let today = calendar.startOfDay(for: now)
        let start = lastDays.flatMap { calendar.date(byAdding: .day, value: -($0 - 1), to: today) } ?? firstLogged
        let inRange = days.filter { $0.date >= start }
        guard !inRange.isEmpty else { return nil }
        let span = (calendar.dateComponents([.day], from: max(start, firstLogged), to: today).day ?? 0) + 1
        return Period(days: inRange, spanDays: max(1, span))
    }

    /// Latest weigh-in minus the one closest to `days` days ago. A weigh-in only
    /// stands in for that day when it's within a quarter of the span (at least
    /// three days); otherwise there's nothing honest to compare with.
    func change(overDays span: Int, now: Date = Date(), calendar: Calendar = .current) -> Double? {
        guard let latest = days.last,
              let cutoff = calendar.date(byAdding: .day, value: -span, to: calendar.startOfDay(for: now)) else { return nil }
        let tolerance = Double(max(3, span / 4)) * 86_400
        let reference = days
            .filter { $0.date < latest.date && abs($0.date.timeIntervalSince(cutoff)) <= tolerance }
            .min { abs($0.date.timeIntervalSince(cutoff)) < abs($1.date.timeIntervalSince(cutoff)) }
        return reference.map { latest.weightLb - $0.weightLb }
    }
}

/// A target weight, kept on this device per account.
struct BodyWeightGoal: Equatable {
    let targetLb: Double
    /// Where the person stood when they set the goal.
    let startLb: Double

    func reached(currentLb: Double) -> Bool {
        startLb >= targetLb ? currentLb <= targetLb + 0.05 : currentLb >= targetLb - 0.05
    }

    func remainingLb(currentLb: Double) -> Double {
        reached(currentLb: currentLb) ? 0 : abs(currentLb - targetLb)
    }

    /// 0 at the start weight, 1 at the target.
    func progress(currentLb: Double) -> Double {
        if reached(currentLb: currentLb) { return 1 }
        let total = startLb - targetLb
        guard abs(total) > 0.05 else { return 0 }
        return min(1, max(0, (startLb - currentLb) / total))
    }

    /// True when `changeLb` moves toward the target.
    func isToward(changeLb: Double) -> Bool {
        startLb >= targetLb ? changeLb < 0 : changeLb > 0
    }

    /// When the target is reached at `weeklyRateLb`; nil when already there,
    /// heading the other way, barely moving, or more than two years out.
    func estimatedDate(currentLb: Double, weeklyRateLb: Double, now: Date = Date()) -> Date? {
        guard !reached(currentLb: currentLb), abs(weeklyRateLb) >= 0.05, isToward(changeLb: weeklyRateLb) else { return nil }
        let weeks = remainingLb(currentLb: currentLb) / abs(weeklyRateLb)
        guard weeks <= 104 else { return nil }
        return now.addingTimeInterval(weeks * 7 * 86_400)
    }

    static let didChange = Notification.Name("FastGym.bodyWeightGoalChanged")
    private static func key(_ account: String?) -> String { "FastGym.bodyWeightGoal.\(account ?? "local")" }

    static func load(account: String?, defaults: UserDefaults = .standard) -> BodyWeightGoal? {
        guard let saved = defaults.array(forKey: key(account)) as? [Double], saved.count == 2 else { return nil }
        return BodyWeightGoal(targetLb: saved[0], startLb: saved[1])
    }

    static func save(_ goal: BodyWeightGoal?, account: String?, defaults: UserDefaults = .standard) {
        if let goal { defaults.set([goal.targetLb, goal.startLb], forKey: key(account)) }
        else { defaults.removeObject(forKey: key(account)) }
        NotificationCenter.default.post(name: didChange, object: nil)
    }
}

extension WeightUnit {
    /// "182.4 lb", always one decimal.
    func bodyWeight(_ pounds: Double) -> String { String(format: "%.1f %@", display(pounds: pounds), rawValue) }

    /// "↓ 0.6 kg" / "↑ 0.4 kg", or "No change" under a tenth.
    func bodyWeightChange(_ pounds: Double) -> String {
        let value = display(pounds: pounds)
        guard abs(value) >= 0.05 else { return AppLanguage.text("No change") }
        return String(format: "%@ %.1f %@", value < 0 ? "↓" : "↑", abs(value), rawValue)
    }
}

enum BodyWeightCopy {
    static func streak(_ days: Int) -> String { String(format: AppLanguage.text("%d-day streak"), days) }

    /// "Today", "Yesterday" or "5 days ago" for the latest weigh-in.
    static func lastWeighIn(daysAgo: Int) -> String {
        switch daysAgo {
        case 0: AppLanguage.text("Today")
        case 1: AppLanguage.text("Yesterday")
        default: String(format: AppLanguage.text("%d days ago"), daysAgo)
        }
    }

    /// One sentence on where the trend stands and what to do next.
    static func insight(_ trend: BodyWeightTrend, unit: WeightUnit) -> String {
        guard let latest = trend.days.last else {
            return AppLanguage.text("Weigh in a few mornings a week. A 7-day baseline will smooth out the daily swings.")
        }
        if let since = trend.daysSinceLast, since >= 4 {
            return AppLanguage.text("Step on the scale to pick your trend back up.")
        }
        if trend.hasBaseline {
            let baseline = String(format: AppLanguage.text("Baseline %@"), unit.bodyWeight(latest.baselineLb))
            guard let change = trend.weeklyChangeLb else { return baseline + " · " + AppLanguage.text("7-day average") }
            return baseline + " · " + String(format: AppLanguage.text("%@ this week"), unit.bodyWeightChange(change))
        }
        let needed = trend.daysToBaseline
        let nudge = needed > 0
            ? String(format: AppLanguage.text("%d more this week for a baseline"), needed)
            : AppLanguage.text("Keep going for a baseline")
        guard let change = trend.changeSinceLastLb else { return nudge }
        return String(format: AppLanguage.text("%@ since last weigh-in"), unit.bodyWeightChange(change)) + " · " + nudge
    }

    /// "1.4 kg to goal" or "Goal reached".
    static func goal(_ goal: BodyWeightGoal, currentLb: Double, unit: WeightUnit) -> String {
        goal.reached(currentLb: currentLb)
            ? String(format: AppLanguage.text("Goal reached: %@"), unit.bodyWeight(goal.targetLb))
            : String(format: AppLanguage.text("%@ to goal"), unit.bodyWeight(goal.remainingLb(currentLb: currentLb)))
    }
}
