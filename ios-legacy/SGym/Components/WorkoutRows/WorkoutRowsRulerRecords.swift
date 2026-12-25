import SwiftUI

extension WorkoutRowsContainer {
    var historicalBestWeight: Double? {
        ([personalRecordBenchmark?.weight].compactMap { $0 } + storage.historicalSets.filter { $0.weight > 0 && $0.reps > 0 }.map(\.weight)).max()
    }

    private func historicalBestReps(at weight: Double) -> Int? {
        var performances = storage.historicalSets.map { (weight: $0.weight, reps: $0.reps) }
        if let benchmark = personalRecordBenchmark {
            performances.append((weight: benchmark.weight, reps: benchmark.reps))
        }
        return HistoricalSet.bestReps(at: weight, performances: performances)
    }

    var reflectsInlineValues: Bool {
        guard !storage.isSuggestionVisible,
              let neighbor = storage.sets.last(where: { !$0.isGhostDraft }) else { return false }
        return expandedRulerSetID != neighbor.id
    }

    var reflectsSuggestion: Bool {
        storage.isSuggestionVisible && expandedRulerSetID != storage.suggestedSet.id
    }

    func celebrateRulerPersonalRecordIfNeeded(rowID: WorkoutSet.ID, weight: String, reps: String) {
        guard isSessionActive else { return }
        guard let performance = LiftPerformance(weight: weight, reps: reps) else {
            rulerRecordStates.removeValue(forKey: rowID)
            rulerRecordToasts.removeValue(forKey: rowID)
            return
        }
        guard historicalBestWeight != nil else {
            pendingPRRowIDs.insert(rowID)
            return
        }
        let bestReps = historicalBestReps(at: performance.weight)
        var state = rulerRecordStates[rowID] ?? RulerPersonalRecordState()
        let feedback = state.feedback(weight: performance.weight, reps: performance.reps,
                                      bestWeight: historicalBestWeight, bestReps: bestReps)
        rulerRecordStates[rowID] = state
        guard feedback != .none else {
            rulerRecordToasts.removeValue(forKey: rowID)
            return
        }
        var values: [String] = []
        var previous: [String] = []
        if state.weightRecord, let best = historicalBestWeight {
            values.append("\(WeightRulerPicker.numberString(performance.weight)) lb")
            previous.append("\(WeightRulerPicker.numberString(best)) lb")
        }
        if state.repsRecord, let best = bestReps {
            values.append("\(performance.reps) reps")
            previous.append("\(best) reps")
        }
        let toast = Toast.personalRecord(value: values.joined(separator: " / "), previousBest: previous.joined(separator: " / "))
        if feedback == .update, var current = rulerRecordToasts[rowID] {
            current.title = toast.title
            current.message = toast.message
            rulerRecordToasts[rowID] = current
            updatePersonalRecordToast(current)
        } else if feedback == .celebrate {
            rulerRecordToasts[rowID] = toast
            WorkoutHaptics.success()
            showPersonalRecordToast(toast)
        }
    }

    func replayRulerPersonalRecord(rowID: WorkoutSet.ID, weight: Double, reps: Int, unit: FitnessRulerUnit) {
        let toast: Toast
        switch unit {
        case .pounds:
            guard let best = historicalBestWeight, weight > best else { return }
            toast = .personalRecord(value: "\(WeightRulerPicker.numberString(weight)) lb", previousBest: "\(WeightRulerPicker.numberString(best)) lb")
        case .reps:
            guard let best = historicalBestReps(at: weight), reps > best else { return }
            toast = .personalRecord(value: "\(reps) reps", previousBest: "\(best) reps")
        }
        var state = rulerRecordStates[rowID] ?? RulerPersonalRecordState()
        _ = state.feedback(weight: weight, reps: reps, bestWeight: historicalBestWeight,
                           bestReps: historicalBestReps(at: weight))
        rulerRecordStates[rowID] = state
        rulerRecordToasts[rowID] = toast
        WorkoutHaptics.success()
        showPersonalRecordToast(toast)
    }
}
