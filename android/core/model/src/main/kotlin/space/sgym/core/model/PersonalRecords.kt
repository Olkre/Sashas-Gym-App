package space.sgym.core.model

import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * SGym's personal-record rules: a strength set is a record when its weight
 * beats every earlier session, or its reps beat the best reps earlier sessions
 * managed at that weight.
 */
class PersonalRecords(history: List<ProgressEntry>) {

    enum class Feedback { NONE, CELEBRATE, UPDATE }

    data class Result(
        val feedback: Feedback,
        val title: String,
        val message: String,
    )

    private data class State(
        val weightRecord: Boolean = false,
        val repsRecord: Boolean = false,
        val previousWeight: Double? = null,
    )

    data class Performance(val weight: Double, val reps: Int)

    val performances: List<Performance> = history.flatMap { it.sets }
        .filter { it.kind == MetricsKind.STRENGTH && (it.weightLb ?: 0.0) > 0.0 && (it.reps ?: 0) > 0 }
        .map { Performance(weight = it.weightLb!!, reps = it.reps!!) }

    val bestWeight: Double? = performances.maxOfOrNull { it.weight }
    val hasBenchmark: Boolean get() = bestWeight != null

    private val states = mutableMapOf<String, State>()

    fun evaluate(setId: String, weightLb: Double, reps: Int, unit: WeightUnit = WeightUnit.LB): Result? {
        val benchmarkWeight = bestWeight ?: return null
        if (weightLb <= 0.0 || reps <= 0) {
            states.remove(setId)
            return null
        }

        val bestRepsAtWeight = bestReps(target = weightLb, performances = performances)
        val state = states[setId] ?: State()
        val newWeight = weightLb > benchmarkWeight
        val newReps = bestRepsAtWeight?.let { reps > it } ?: false

        val crossesWeight = newWeight && !state.weightRecord
        val crossesReps = newReps && (!state.repsRecord || state.previousWeight != weightLb)

        val updatedState = state.copy(
            weightRecord = newWeight,
            repsRecord = newReps,
            previousWeight = weightLb,
        )
        states[setId] = updatedState

        val feedback = when {
            crossesWeight || crossesReps -> Feedback.CELEBRATE
            newWeight || newReps -> Feedback.UPDATE
            else -> Feedback.NONE
        }

        if (feedback == Feedback.NONE) return Result(feedback = Feedback.NONE, title = "", message = "")

        val values = mutableListOf<String>()
        val previous = mutableListOf<String>()

        if (newWeight) {
            values.add(unit.format(weightLb))
            previous.add(unit.format(benchmarkWeight))
        }
        if (newReps) {
            values.add("$reps reps")
            previous.add("$bestRepsAtWeight reps")
        }

        return Result(
            feedback = feedback,
            title = "You beat your PR!",
            message = "${values.joinToString(" / ")} · Previous best: ${previous.joinToString(" / ")}",
        )
    }

    fun isRecord(setId: String): Boolean {
        val s = states[setId] ?: return false
        return s.weightRecord || s.repsRecord
    }

    fun forget(setId: String) {
        states.remove(setId)
    }

    companion object {
        /**
         * SGym's `bestReps(at:)`: the best reps at this weight,
         * counting heavier weights and interpolating between neighbors.
         */
        fun bestReps(target: Double, performances: List<Performance>): Int? {
            if (target <= 0.0) return null
            val byWeight = mutableMapOf<Double, Int>()
            for (p in performances) {
                if (p.weight <= 0.0 || p.reps <= 0) continue
                val existingKey = byWeight.keys.firstOrNull { abs(it - p.weight) < 0.001 }
                val key = existingKey ?: p.weight
                byWeight[key] = maxOf(byWeight[key] ?: 0, p.reps)
            }
            if (byWeight.isEmpty()) return null

            val candidates = mutableListOf<Int>()
            byWeight.entries.firstOrNull { abs(it.key - target) < 0.001 }?.let {
                candidates.add(it.value)
            }

            val heavierMax = byWeight.filter { it.key > target + 0.001 }.values.maxOrNull()
            if (heavierMax != null) {
                candidates.add(heavierMax)
            }

            val lighterKey = byWeight.keys.filter { it < target - 0.001 }.maxOrNull()
            val heavierKey = byWeight.keys.filter { it > target + 0.001 }.minOrNull()
            if (lighterKey != null && heavierKey != null && heavierKey > lighterKey) {
                val low = byWeight[lighterKey] ?: 0
                val high = byWeight[heavierKey] ?: 0
                val progress = (target - lighterKey) / (heavierKey - lighterKey)
                val interpolated = (low.toDouble() + progress * (high - low).toDouble()).roundToInt()
                candidates.add(maxOf(1, interpolated))
            }

            return candidates.maxOrNull()
        }
    }
}
