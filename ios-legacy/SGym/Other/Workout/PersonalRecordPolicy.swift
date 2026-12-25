import Foundation

struct LiftPerformance: Hashable, Comparable {
    let weight: Double
    let reps: Int

    init?(weight: Double, reps: Int) {
        guard weight > 0, reps > 0 else { return nil }
        self.weight = weight
        self.reps = reps
    }

    init?(weight: String, reps: String) {
        guard let numericWeight = Double(weight.trimmingCharacters(in: .whitespacesAndNewlines)),
              let numericReps = Int(reps.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        self.init(weight: numericWeight, reps: numericReps)
    }

    static func < (lhs: LiftPerformance, rhs: LiftPerformance) -> Bool {
        if lhs.weight != rhs.weight { return lhs.weight < rhs.weight }
        return lhs.reps < rhs.reps
    }

    func isBetter(than other: LiftPerformance) -> Bool {
        self > other
    }
}

struct PersonalRecordBenchmark: Equatable {
    let performance: LiftPerformance
    let achievedAt: Date

    init?(weight: Double, reps: Int, achievedAt: Date) {
        guard let performance = LiftPerformance(weight: weight, reps: reps) else {
            return nil
        }
        self.performance = performance
        self.achievedAt = achievedAt
    }

    var weight: Double { performance.weight }
    var reps: Int { performance.reps }

    func isPersonalRecord(_ candidate: LiftPerformance) -> Bool {
        candidate.isBetter(than: performance)
    }

    func isPersonalRecord(weight: String, reps: String) -> Bool {
        guard let candidate = LiftPerformance(weight: weight, reps: reps) else {
            return false
        }
        return isPersonalRecord(candidate)
    }
}

/// A record is celebrated on crossing its historical benchmark. Further edits
/// within that record update the notification instead of starting another burst.
struct RulerPersonalRecordState {
    enum Feedback { case none, celebrate, update }
    private(set) var weightRecord = false
    private(set) var repsRecord = false
    private var previousWeight: Double?

    mutating func feedback(weight: Double, reps: Int, bestWeight: Double?, bestReps: Int?) -> Feedback {
        let newWeightRecord = bestWeight.map { weight > $0 && reps > 0 } ?? false
        let newRepsRecord = bestReps.map { reps > $0 } ?? false
        let crossesWeight = newWeightRecord && !weightRecord
        let crossesReps = newRepsRecord && (!repsRecord || previousWeight != weight)
        weightRecord = newWeightRecord
        repsRecord = newRepsRecord
        previousWeight = weight
        if crossesWeight || crossesReps { return .celebrate }
        return weightRecord || repsRecord ? .update : .none
    }
}
