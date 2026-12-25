import Foundation

/// Big-three total for the profile 1000 club section. Backend weights are pounds;
/// convert only when formatting with `WeightUnit`.
struct ThousandClubSummary: Decodable, Equatable {
    struct Lift: Decodable, Equatable, Identifiable {
        var lift: String
        var exerciseId: String?
        var exerciseName: String?
        var recordedLb: Double?
        var recordedReps: Double?
        var estimatedLb: Double?
        var volumeWeightLb: Double?
        var volumeReps: Double?

        var id: String { lift }

        var title: String {
            switch lift {
            case "squat": "Squat"
            case "bench": "Bench"
            case "deadlift": "Deadlift"
            default: lift.capitalized
            }
        }
    }

    var goalLb: Double
    var lifts: [Lift]
    var recordedTotalLb: Double?
    var estimatedTotalLb: Double?

    func total(estimated: Bool) -> Double? {
        ThousandClub.validAmount(estimated ? estimatedTotalLb : recordedTotalLb)
    }

    func value(for lift: Lift, estimated: Bool) -> Double? {
        ThousandClub.validAmount(estimated ? lift.estimatedLb : lift.recordedLb)
    }

    var validGoalLb: Double { ThousandClub.validAmount(goalLb) ?? 1000 }

    /// Club goal in the active display unit (1000 lb, or the kg equivalent).
    var goalInCurrentUnit: Double {
        WeightUnit.current.display(pounds: validGoalLb)
    }
}

struct ThousandClubRanking: Decodable {
    let userId: String
    let name: String
    let imageUrl: String?
    let totalLb: Double
    let isSelf: Bool
    let squatLb: Double?
    let benchLb: Double?
    let deadliftLb: Double?

    private enum CodingKeys: String, CodingKey { case userId, name, imageUrl, totalLb, isSelf, squatLb, benchLb, deadliftLb }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        userId = try values.decode(String.self, forKey: .userId)
        guard !userId.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .userId, in: values, debugDescription: "Missing ranking user ID")
        }
        guard let total = ThousandClub.validAmount(try values.decode(Double.self, forKey: .totalLb)) else {
            throw DecodingError.dataCorruptedError(forKey: .totalLb, in: values, debugDescription: "Invalid ranking total")
        }
        totalLb = total
        let displayName = try values.decodeIfPresent(String.self, forKey: .name)?.trimmingCharacters(in: .whitespacesAndNewlines)
        name = displayName.flatMap { $0.isEmpty ? nil : $0 } ?? "Member"
        // Older deployments omit the photo; fall back to initials.
        imageUrl = (try? values.decodeIfPresent(String.self, forKey: .imageUrl)).flatMap { $0?.isEmpty == false ? $0 : nil }
        isSelf = try values.decode(Bool.self, forKey: .isSelf)
        squatLb = ThousandClub.validAmount(try? values.decode(Double.self, forKey: .squatLb))
        benchLb = ThousandClub.validAmount(try? values.decode(Double.self, forKey: .benchLb))
        deadliftLb = ThousandClub.validAmount(try? values.decode(Double.self, forKey: .deadliftLb))
    }
}

enum ThousandClub {
    static let estimatedPreferenceKey = "FastGym.thousandClubEstimated"

    /// Competition ranks use the unrounded pound totals, regardless of display unit.
    static func ranked(_ rows: [ThousandClubRanking]) -> [(rank: Int, row: ThousandClubRanking)] {
        let sorted = rows.enumerated().sorted {
            $0.element.totalLb == $1.element.totalLb ? $0.offset < $1.offset : $0.element.totalLb > $1.element.totalLb
        }
        var previous: Double?
        var rank = 0
        return sorted.enumerated().map { index, item in
            if item.element.totalLb != previous { rank = index + 1 }
            previous = item.element.totalLb
            return (rank, item.element)
        }
    }

    static func validAmount(_ value: Double?) -> Double? {
        guard let value, value > 0, value <= 9_007_199_254_740_991 else { return nil }
        return value
    }

    static func isValidDate(_ date: Date) -> Bool {
        date.timeIntervalSinceReferenceDate.isFinite && date >= .distantPast && date <= .distantFuture
    }

    /// Same Epley 1RM as the exercise history chart (`HistoryChartView`).
    static func estimatedOneRepMax(weight: Double, reps: Double) -> Double {
        HistoryChartView.estimatedOneRepMax(HistorySet(kind: "strength", reps: reps, weight: weight))
    }

    /// Same pick as the chart's 1RM axis: the set with the highest Epley estimate.
    static func bestEstimateSet(in sets: [(weight: Double, reps: Double)]) -> (weight: Double, reps: Double)? {
        let ranked = sets
            .filter { validAmount($0.weight) != nil && validAmount($0.reps) != nil }
            .map { set in (set: set, value: estimatedOneRepMax(weight: set.weight, reps: set.reps)) }
            .filter { validAmount($0.value) != nil }
        return ranked.max(by: { $0.value < $1.value })?.set
    }

    /// Chart-style estimated max, never below the recorded bar weight.
    static func estimatedMax(
        sets: [(weight: Double, reps: Double)],
        recordedWeight: Double?
    ) -> (value: Double, source: (weight: Double, reps: Double)?)? {
        let source = bestEstimateSet(in: sets)
        let fromSets = source.map { estimatedOneRepMax(weight: $0.weight, reps: $0.reps) }
        let recordedWeight = validAmount(recordedWeight)
        guard let fromSets else {
            return recordedWeight.map { (value: $0, source: nil) }
        }
        let value = recordedWeight.map { max(fromSets, $0) } ?? fromSets
        return (value, source)
    }

    /// Heaviest bar weight lifted (same pick as `thousandClub.pickRecordedSet`): a heavier
    /// multi-rep set beats a lighter single; ties at the same weight go to more reps.
    static func recordedSet(in sets: [(weight: Double, reps: Double)]) -> (weight: Double, reps: Double)? {
        var best: (weight: Double, reps: Double)?
        for set in sets where validAmount(set.weight) != nil && validAmount(set.reps) != nil {
            guard let current = best else { best = set; continue }
            if set.weight > current.weight + 0.001 ||
                (abs(set.weight - current.weight) <= 0.001 && set.reps > current.reps) {
                best = set
            }
        }
        return best
    }
}

/// One step of the big-three total: the running best of each lift as of `date`.
struct ThousandClubHistoryPoint: Equatable {
    var date: Date
    /// Pounds, like the backend.
    var totalLb: Double
    /// Running best per lift (lb), in `ThousandClubSummary.lifts` order.
    var liftsLb: [Double]
}

extension ThousandClub {
    private static func roundLift(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    private static func sumTotals(_ values: [Double?]) -> Double? {
        let amounts = values.compactMap { validAmount($0) }
        guard amounts.count == 3, values.count == amounts.count else { return nil }
        return validAmount(roundLift(amounts.reduce(0, +)))
    }

    /// Merges live-workout sets into a server summary so the ring can move before
    /// `thousandClub:getMine` is redeployed (or while history is still loading).
    static func applyingLiveSession(_ summary: ThousandClubSummary, session: WorkoutSession?) -> ThousandClubSummary {
        guard let session, session.status == nil || session.status == "active" else { return summary }
        var lifts = summary.lifts
        for index in lifts.indices {
            guard let exerciseId = lifts[index].exerciseId else { continue }
            var live: [(weight: Double, reps: Double)] = []
            for exercise in session.exercises where exercise.exerciseId == exerciseId {
                for workoutSet in exercise.sets {
                    let historySet = workoutSet.historySet
                    guard historySet.kind == "strength", historySet.weight > 0, historySet.reps > 0 else { continue }
                    live.append((weight: historySet.weight, reps: historySet.reps))
                }
            }
            guard !live.isEmpty else { continue }
            lifts[index] = liftByMerging(lifts[index], extraSets: live)
        }
        return summaryWithTotals(summary, lifts: lifts)
    }

    /// Rebuilds each lift from completed + live histories so the ring matches Total over time.
    static func applyingHistories(_ summary: ThousandClubSummary, histories: [[HistorySession]]) -> ThousandClubSummary {
        guard histories.count == summary.lifts.count else { return summary }
        var lifts = summary.lifts
        for index in lifts.indices {
            var sets: [(weight: Double, reps: Double)] = []
            for session in histories[index] {
                for set in session.sets {
                    guard set.kind == "strength", set.weight > 0, set.reps > 0 else { continue }
                    sets.append((weight: set.weight, reps: set.reps))
                }
            }
            guard !sets.isEmpty else { continue }
            lifts[index] = liftByMerging(lifts[index], extraSets: sets, replaceExisting: true)
        }
        return summaryWithTotals(summary, lifts: lifts)
    }

    private static func liftByMerging(
        _ lift: ThousandClubSummary.Lift,
        extraSets: [(weight: Double, reps: Double)],
        replaceExisting: Bool = false
    ) -> ThousandClubSummary.Lift {
        var sets = extraSets
        if !replaceExisting {
            if let weight = lift.volumeWeightLb, let reps = lift.volumeReps, weight > 0, reps > 0 {
                sets.append((weight, reps))
            }
            if let weight = lift.recordedLb, let reps = lift.recordedReps, weight > 0, reps > 0 {
                sets.append((weight, reps))
            }
        }
        guard !sets.isEmpty else { return lift }
        let recorded = recordedSet(in: sets)
        let estimated = estimatedMax(sets: sets, recordedWeight: recorded?.weight)
        var next = lift
        if let recorded {
            next.recordedLb = roundLift(recorded.weight)
            next.recordedReps = recorded.reps
        }
        if let estimated {
            next.estimatedLb = roundLift(estimated.value)
            if let source = estimated.source {
                next.volumeWeightLb = roundLift(source.weight)
                next.volumeReps = source.reps
            } else if let recorded {
                next.volumeWeightLb = roundLift(recorded.weight)
                next.volumeReps = recorded.reps
            }
        }
        return next
    }

    private static func summaryWithTotals(
        _ summary: ThousandClubSummary,
        lifts: [ThousandClubSummary.Lift]
    ) -> ThousandClubSummary {
        var next = summary
        next.lifts = lifts
        next.recordedTotalLb = sumTotals(lifts.map(\.recordedLb))
        next.estimatedTotalLb = sumTotals(lifts.map(\.estimatedLb))
        return next
    }

    /// Total over time from each lift's session history, using the same picks as
    /// the summary (recorded set or best Epley) over everything logged so far.
    /// Points start once every lift has a value and appear only when the total changes.
    static func totalHistory(_ histories: [[HistorySession]], estimated: Bool) -> [ThousandClubHistoryPoint] {
        guard histories.count == 3 else { return [] }
        let calendar = Calendar.current
        var byDay: [Date: [(lift: Int, sets: [(weight: Double, reps: Double)])]] = [:]
        for (lift, sessions) in histories.enumerated() {
            for session in sessions where isValidDate(session.date) {
                let sets = session.sets
                    .filter { $0.kind == "strength" && validAmount($0.weight) != nil && validAmount($0.reps) != nil }
                    .map { (weight: $0.weight, reps: $0.reps) }
                guard !sets.isEmpty else { continue }
                byDay[calendar.startOfDay(for: session.date), default: []].append((lift, sets))
            }
        }

        var cumulative = Array(repeating: [(weight: Double, reps: Double)](), count: histories.count)
        var points: [ThousandClubHistoryPoint] = []
        for day in byDay.keys.sorted() {
            for entry in byDay[day] ?? [] { cumulative[entry.lift].append(contentsOf: entry.sets) }
            let values = cumulative.map { sets -> Double? in
                let recorded = recordedSet(in: sets)?.weight
                guard estimated else { return recorded }
                return estimatedMax(sets: sets, recordedWeight: recorded)?.value
            }
            let lifts = values.compactMap { $0 }.map(roundLift)
            guard lifts.count == 3, let total = validAmount(lifts.reduce(0, +)) else { continue }
            if let last = points.last, abs(last.totalLb - total) < 0.05 { continue }
            points.append(ThousandClubHistoryPoint(date: day, totalLb: total, liftsLb: lifts))
        }
        return points
    }
}
