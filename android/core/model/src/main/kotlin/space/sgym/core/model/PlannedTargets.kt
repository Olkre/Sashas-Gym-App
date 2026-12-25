package space.sgym.core.model

/**
 * A plan's sets for one exercise, waiting to be logged (iOS `GymStore.plannedSuggestions`).
 * While an exercise has a queue, its first target is the suggested set; logging or dismissing
 * it moves to the next. Restoring suggestions switches back to the usual history-based ones.
 */
object PlannedTargets {
    /** One planned set as values for [kind]; holds use seconds, cardio and activity minutes. */
    fun metrics(set: PlannedSet, kind: MetricsKind): SetMetrics = when (kind) {
        MetricsKind.STRENGTH -> SetMetrics(kind, reps = set.reps ?: 0, weightLb = set.weightLb ?: 0.0)
        MetricsKind.HOLDS -> SetMetrics(
            kind,
            durationSeconds = set.durationSeconds?.toInt() ?: set.durationMinutes?.times(60)?.toInt() ?: 0,
            weightLb = set.weightLb,
        )
        MetricsKind.CARDIO -> SetMetrics(
            kind,
            durationMinutes = set.durationMinutes ?: set.durationSeconds?.div(60.0) ?: 0.0,
            distanceMiles = set.distanceMiles,
        )
        MetricsKind.ACTIVITY -> SetMetrics(kind, durationMinutes = set.durationMinutes ?: set.durationSeconds?.div(60.0) ?: 0.0)
    }

    /**
     * Adds [incoming] targets to an exercise's queue, skipping ones already covered by sets
     * logged so far or still queued, so importing the same plan twice adds nothing.
     * Port of iOS `PlanExerciseMatcher.merge`.
     */
    fun merge(logged: List<SetMetrics>, existing: List<SetMetrics>, incoming: List<SetMetrics>): List<SetMetrics> {
        val covered = (logged + existing).toMutableList()
        val result = existing.toMutableList()
        for (set in incoming) {
            val index = covered.indexOfFirst { same(it, set) }
            if (index >= 0) covered.removeAt(index) else result.add(set)
        }
        return result
    }

    private fun same(a: SetMetrics, b: SetMetrics): Boolean {
        if (a.kind != b.kind) return false
        fun close(x: Double?, y: Double?) = kotlin.math.abs((x ?: 0.0) - (y ?: 0.0)) < 0.001
        return when (a.kind) {
            MetricsKind.STRENGTH -> (a.reps ?: 0) == (b.reps ?: 0) && close(a.weightLb, b.weightLb)
            MetricsKind.HOLDS -> (a.durationSeconds ?: 0) == (b.durationSeconds ?: 0)
            MetricsKind.CARDIO -> close(a.durationMinutes, b.durationMinutes) && close(a.distanceMiles, b.distanceMiles)
            MetricsKind.ACTIVITY -> close(a.durationMinutes, b.durationMinutes)
        }
    }
}
