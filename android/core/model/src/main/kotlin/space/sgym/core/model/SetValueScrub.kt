package space.sgym.core.model

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.truncate

/**
 * iOS `SetValueScrub`: drag-to-adjust maths for a set's value, kept free of Compose so it can be
 * tested. Dragging right raises the value one step for every [pointsPerStep] dp. The vertical
 * position picks the step: 5 lb (2.5 kg) at the row, 2.5 lb (1.25 kg) above it, then 10, 25 and 45
 * (5, 10, 20 kg) lower down. Reps go one at a time.
 */
class SetValueScrub(val kind: Kind, value: Double) {
    enum class Kind {
        REPS, POUNDS, KILOGRAMS,
        SECONDS,
        MINUTES,
        PERCENT,
        MILES,
        ;

        val isDuration: Boolean get() = this == SECONDS || this == MINUTES
    }

    /** A tick for every step, a firmer tap at round numbers, the strongest at landmarks (10 reps, 225 lb). */
    enum class Emphasis { TICK, ROUND, LANDMARK }

    data class Step(val value: Double, val emphasis: Emphasis)

    data class Change(
        val steps: List<Step> = emptyList(),
        val hitLimit: Boolean = false,
    )

    var value: Double = value.coerceIn(minimum(kind), maximum(kind))
        private set

    var residual: Float = 0f
        private set

    var overshoot: Float = 0f
        private set

    /** Which step is in use: 0 at the row, negative above, positive below. */
    var level: Int = 0
        private set

    val firstLevel: Int get() = firstLevel(kind)
    val levels: IntRange get() = firstLevel until (firstLevel + steps(kind).size)
    val step: Double get() = stepForLevel(kind, level)

    /** Finger travel for one step. */
    val pointsPerStep: Float
        get() = when (kind) {
            Kind.REPS, Kind.POUNDS, Kind.KILOGRAMS -> 16f
            Kind.PERCENT -> if (level == 0) 10f else 20f
            Kind.SECONDS, Kind.MINUTES, Kind.MILES -> if (level == 0) 18f else 20f
        }

    val position: Double get() = value + (residual / pointsPerStep) * step

    fun stepped(from: Double, up: Boolean): Double {
        val step = step
        val ratio = from / step
        val index = if (up) floor(ratio + 1e-6) + 1 else ceil(ratio - 1e-6) - 1
        val next = (index * step * 1000).roundToInt() / 1000.0
        return next.coerceIn(minimum(kind), maximum(kind))
    }

    /** Moves the finger to [depth] dp below where it started. True when the step size changed. */
    fun setDepth(depth: Float): Boolean {
        val next = level(depth, level, firstLevel, steps(kind).size)
        if (next == level) return false
        val points = pointsPerStep
        level = next
        residual = residual / points * pointsPerStep
        return true
    }

    /** One step from holding at a screen edge; leaves the tape's in-between residual untouched. */
    fun repeatStep(up: Boolean): Change {
        val next = stepped(value, up)
        if (next == value) return Change(hitLimit = true)
        value = next
        return Change(steps = listOf(Step(next, emphasis(next, kind))))
    }

    fun drag(by: Float): Change {
        val steps = mutableListOf<Step>()
        var hitLimit = false
        var dx = by
        if (overshoot != 0f && dx != 0f && (overshoot > 0) != (dx > 0)) {
            val take = min(abs(overshoot), abs(dx))
            val sign = if (overshoot > 0) 1f else -1f
            overshoot -= sign * take
            dx += sign * take
            if (abs(overshoot) < 0.01f) overshoot = 0f
        }
        residual += dx
        while (abs(residual) >= pointsPerStep) {
            val up = residual > 0
            val next = stepped(value, up)
            if (next == value) {
                if (overshoot == 0f) hitLimit = true
                overshoot += residual
                residual = 0f
                break
            }
            value = next
            residual -= if (up) pointsPerStep else -pointsPerStep
            steps += Step(next, emphasis(next, kind))
        }
        if ((residual > 0 && value >= maximum(kind)) || (residual < 0 && value <= minimum(kind))) {
            if (overshoot == 0f) hitLimit = true
            overshoot += residual
            residual = 0f
        }
        return Change(steps, hitLimit)
    }

    companion object {
        /** Points between levels as the finger moves down from the row. */
        const val LEVEL_SPACING = 46f
        /** Points up from the row to the finer lane (2.5 lb / 1 kg), closer so it is quick to reach. */
        const val FINE_LEVEL_SPACING = 32f

        /** How far below the row (negative: above) [level] begins. */
        fun offset(level: Int): Float = level * if (level < 0) FINE_LEVEL_SPACING else LEVEL_SPACING

        fun minimum(kind: Kind): Double = if (kind == Kind.REPS) 1.0 else 0.0

        fun maximum(kind: Kind): Double = when (kind) {
            // iOS FitnessRulerUnit maxima: 999 reps and 999 lb (453 kg, the same load).
            Kind.REPS -> 999.0
            Kind.POUNDS -> 999.0
            Kind.KILOGRAMS -> 999 * 0.45359237
            Kind.SECONDS, Kind.MINUTES -> 86_399.0
            Kind.PERCENT -> 100.0
            Kind.MILES -> 100.0
        }

        fun firstLevel(kind: Kind): Int = if (kind == Kind.POUNDS || kind == Kind.KILOGRAMS) -1 else 0

        /** Step sizes from the uppermost lane to the lowest. */
        fun steps(kind: Kind): List<Double> = when (kind) {
            Kind.REPS -> listOf(1.0)
            Kind.POUNDS -> listOf(2.5, 5.0, 10.0, 25.0, 45.0)
            Kind.KILOGRAMS -> listOf(1.0, 2.5, 5.0, 10.0, 20.0)
            Kind.SECONDS -> listOf(5.0, 15.0, 60.0)
            Kind.MINUTES -> listOf(60.0, 300.0, 900.0)
            Kind.PERCENT -> listOf(1.0, 5.0, 10.0)
            Kind.MILES -> listOf(0.1, 0.5, 1.0)
        }

        fun stepForLevel(kind: Kind, level: Int): Double {
            val list = steps(kind)
            return list[(level - firstLevel(kind)).coerceIn(0, list.lastIndex)]
        }

        fun level(depth: Float, current: Int, firstLevel: Int, count: Int): Int {
            val slack = 8f
            val next = truncate(depth / if (depth < 0) FINE_LEVEL_SPACING else LEVEL_SPACING).toInt()
            val boundary = offset(current)
            if (current > 0 && next < current && depth >= boundary - slack) return current
            if (current < 0 && next > current && depth <= boundary + slack) return current
            return next.coerceIn(firstLevel, firstLevel + count - 1)
        }

        fun emphasis(value: Double, kind: Kind): Emphasis {
            fun multiple(v: Double, of: Double): Boolean {
                val ratio = v / of
                return abs(ratio - Math.rint(ratio)) < 1e-6
            }
            return when (kind) {
                Kind.REPS -> if (multiple(value, 10.0)) Emphasis.LANDMARK else if (multiple(value, 5.0)) Emphasis.ROUND else Emphasis.TICK
                Kind.POUNDS -> if (value >= 135 && multiple(value - 45, 90.0)) Emphasis.LANDMARK
                else if (multiple(value, 25.0)) Emphasis.ROUND else Emphasis.TICK
                Kind.KILOGRAMS -> if (value >= 60 && multiple(value - 20, 40.0)) Emphasis.LANDMARK
                else if (multiple(value, 10.0)) Emphasis.ROUND else Emphasis.TICK
                Kind.SECONDS -> if (multiple(value, 60.0)) Emphasis.LANDMARK else if (multiple(value, 15.0)) Emphasis.ROUND else Emphasis.TICK
                Kind.MINUTES -> if (multiple(value, 1800.0)) Emphasis.LANDMARK else if (multiple(value, 300.0)) Emphasis.ROUND else Emphasis.TICK
                Kind.PERCENT -> if (multiple(value, 50.0)) Emphasis.LANDMARK else if (multiple(value, 10.0)) Emphasis.ROUND else Emphasis.TICK
                Kind.MILES -> if (multiple(value, 5.0)) Emphasis.LANDMARK else if (multiple(value, 1.0)) Emphasis.ROUND else Emphasis.TICK
            }
        }

        fun display(value: Double, kind: Kind): Pair<String, String> = when (kind) {
            Kind.REPS -> value.roundToInt().toString() to "reps"
            Kind.POUNDS -> number(value) to "lb"
            Kind.KILOGRAMS -> number(value) to "kg"
            Kind.PERCENT -> value.roundToInt().toString() to "%"
            Kind.MILES -> String.format(java.util.Locale.US, "%.1f", value) to "mi"
            Kind.SECONDS, Kind.MINUTES -> {
                val total = value.roundToInt()
                val hours = total / 3600
                val minutes = (total % 3600) / 60
                val seconds = total % 60
                when {
                    hours > 0 -> "%d:%02d".format(hours, minutes) to "h"
                    kind == Kind.SECONDS && minutes == 0 -> "$seconds" to "s"
                    seconds == 0 -> "$minutes" to "min"
                    else -> "%d:%02d".format(minutes, seconds) to "min"
                }
            }
        }

        fun stepLabel(step: Double, kind: Kind): String =
            if (kind.isDuration) (if (step < 60) "${step.toInt()}s" else "${(step / 60).toInt()}m") else number(step)

        fun laneLabel(step: Double, kind: Kind): String =
            if (kind.isDuration) stepLabel(step, kind) else "${number(step)} ${display(step, kind).second}"

        private fun number(value: Double): String {
            val rounded = Math.rint(value * 100) / 100
            return if (rounded % 1.0 == 0.0) rounded.toLong().toString() else rounded.toBigDecimal().stripTrailingZeros().toPlainString()
        }
    }
}
