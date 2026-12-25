package space.sgym.core.model

import kotlin.math.roundToLong

/**
 * The app's 1RM math in both directions (iOS `OneRepMax`). Forward is the Epley estimate the
 * exercise chart, 1000 club and set suggestions use; the rep table solves the same formula for
 * weight. Unit-agnostic: pass and get back the same unit.
 */
object OneRepMax {
    /** Epley: weight × (1 + reps / 30); one rep is the weight itself. */
    fun estimate(weight: Double, reps: Double): Double = when {
        weight <= 0 || reps <= 0 -> 0.0
        reps <= 1 -> weight
        else -> weight * (1 + reps / 30)
    }

    /** The weight a lifter with this 1RM could move for [reps]. */
    fun weightForReps(reps: Int, oneRepMax: Double): Double = when {
        oneRepMax <= 0 || reps <= 0 -> 0.0
        reps == 1 -> oneRepMax
        else -> oneRepMax / (1 + reps / 30.0)
    }

    /** Nearest loadable weight: 5 lb or 2.5 kg. */
    fun roundedToPlates(value: Double, unit: WeightUnit): Double {
        val step = if (unit == WeightUnit.LB) 5.0 else 2.5
        return (value / step).roundToLong() * step
    }

    /** One row of the 1–[maxReps] rep table, rounded to plates, with its share of the max. */
    data class RepMax(val reps: Int, val weight: Double, val percent: Int)

    fun table(oneRepMax: Double, unit: WeightUnit, maxReps: Int = 12): List<RepMax> {
        if (oneRepMax <= 0) return emptyList()
        return (1..maxReps).map { reps ->
            val raw = weightForReps(reps, oneRepMax)
            RepMax(reps, roundedToPlates(raw, unit), (raw / oneRepMax * 100).roundToLong().toInt())
        }
    }
}
