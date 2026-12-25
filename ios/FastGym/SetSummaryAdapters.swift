extension HistorySet {
    var summarySet: SetSummary.Set {
        switch kind {
        case "holds":
            .init(weightLb: weightLb, seconds: reps, percent: weight > 0 ? weight : nil)
        case "cardio":
            .init(minutes: reps > 0 || weight <= 0 ? reps : nil, miles: weight > 0 ? weight : nil)
        case "activity":
            .init(minutes: reps, percent: weight > 0 ? weight : nil)
        default:
            .init(reps: reps, weightLb: weight)
        }
    }
}

extension SuggestedSet {
    var summarySet: SetSummary.Set {
        var summary = HistorySet(kind: kind, reps: duration ?? Double(reps), weight: weight).summarySet
        summary.warmup = role == .warmup
        return summary
    }
}

extension WorkoutPlan.PlannedSet {
    var summarySet: SetSummary.Set {
        .init(reps: reps, repsMax: repsMax, weightLb: weightLb, seconds: durationSeconds,
              minutes: durationMinutes, miles: distanceMiles, warmup: role == .warmup, note: notes)
    }
}

extension CoachPlanBlock.Exercise.Set {
    var summarySet: SetSummary.Set {
        .init(reps: reps, weightLb: weightLb, seconds: durationSeconds,
              minutes: durationMinutes, miles: distanceMiles, note: notes)
    }
}
