package space.sgym.core.model

import kotlin.math.roundToInt

enum class SetRole { WARMUP, WORKING }

data class SuggestedSet(
    val role: SetRole,
    val kind: MetricsKind,
    val reps: Int,
    val weightLb: Double,
    val durationSeconds: Int? = null,
    val durationMinutes: Double? = null,
) {
    fun toMetrics(): SetMetrics = when (kind) {
        MetricsKind.STRENGTH -> SetMetrics(kind = MetricsKind.STRENGTH, reps = reps, weightLb = weightLb)
        MetricsKind.CARDIO -> SetMetrics(kind = MetricsKind.CARDIO, durationMinutes = durationMinutes ?: reps.toDouble())
        MetricsKind.ACTIVITY -> SetMetrics(kind = MetricsKind.ACTIVITY, durationMinutes = durationMinutes ?: reps.toDouble())
        MetricsKind.HOLDS -> SetMetrics(kind = MetricsKind.HOLDS, durationSeconds = durationSeconds ?: reps)
    }
}

object SetSuggestions {

    data class SplitResult(val warmups: List<SetMetrics>, val working: List<SetMetrics>)

    fun split(sets: List<SetMetrics>): SplitResult {
        if (sets.isEmpty()) return SplitResult(emptyList(), emptyList())
        val firstKind = sets.first().kind
        if (firstKind != MetricsKind.STRENGTH) {
            return SplitResult(emptyList(), sets)
        }
        val peak = sets.mapNotNull { it.weightLb }.maxOrNull() ?: 0.0
        if (peak <= 0.0) return SplitResult(emptyList(), sets)

        val workingIndex = sets.indexOfFirst { (it.weightLb ?: 0.0) >= peak * 0.98 }
        if (workingIndex <= 0) return SplitResult(emptyList(), sets)

        return SplitResult(sets.subList(0, workingIndex), sets.subList(workingIndex, sets.size))
    }

    fun suggest(sessionsNewestFirst: List<ProgressEntry>): List<SuggestedSet> {
        val prepared = sessionsNewestFirst.take(6).filter { it.sets.isNotEmpty() }
        val newest = prepared.firstOrNull() ?: return emptyList()
        val splits = prepared.map { entry -> entry to split(entry.sets) }

        val firstKind = newest.sets.first().kind
        val keys = splits.map { (_, split) -> warmupKey(split.warmups, firstKind) }
        val best = repeatedKey(keys)

        val match = if (best != null) {
            splits.firstOrNull { (_, split) -> warmupKey(split.warmups, firstKind) == best }
        } else null

        val chosen = match ?: splits.first()
        return steps(warmups = chosen.second.warmups, working = chosen.second.working, kind = firstKind)
    }

    private fun steps(warmups: List<SetMetrics>, working: List<SetMetrics>, kind: MetricsKind): List<SuggestedSet> {
        val warmupSteps = warmups.take(8).map {
            SuggestedSet(
                role = SetRole.WARMUP,
                kind = kind,
                reps = it.reps ?: it.durationSeconds ?: it.durationMinutes?.roundToInt() ?: 0,
                weightLb = it.weightLb ?: 0.0,
                durationSeconds = it.durationSeconds,
                durationMinutes = it.durationMinutes,
            )
        }
        val workSteps = working.take(6).map {
            SuggestedSet(
                role = SetRole.WORKING,
                kind = kind,
                reps = it.reps ?: it.durationSeconds ?: it.durationMinutes?.roundToInt() ?: 0,
                weightLb = it.weightLb ?: 0.0,
                durationSeconds = it.durationSeconds,
                durationMinutes = it.durationMinutes,
            )
        }
        return warmupSteps + workSteps
    }

    private fun warmupKey(sets: List<SetMetrics>, kind: MetricsKind): List<Int> = sets.map { set ->
        val v = if (kind == MetricsKind.STRENGTH) set.weightLb ?: 0.0 else (set.reps ?: 0).toDouble()
        (v * 2.0).roundToInt()
    }

    private fun repeatedKey(keys: List<List<Int>>): List<Int>? {
        val counts = mutableMapOf<List<Int>, Int>()
        val firstIndices = mutableMapOf<List<Int>, Int>()
        keys.forEachIndexed { index, key ->
            counts[key] = (counts[key] ?: 0) + 1
            if (!firstIndices.containsKey(key)) firstIndices[key] = index
        }
        val best = counts.values.maxOrNull() ?: 0
        if (best < 2) return null
        return counts.filter { it.value == best }
            .minByOrNull { firstIndices[it.key] ?: 0 }
            ?.key
    }
}
