package space.sgym.core.model

import kotlinx.serialization.Serializable

@Serializable
enum class MetricsKind(val wire: String) {
    STRENGTH("strength"),
    CARDIO("cardio"),
    ACTIVITY("activity"),
    HOLDS("holds"),
    ;

    companion object {
        fun fromWire(value: String?): MetricsKind? = entries.firstOrNull { it.wire == value }
    }
}

/**
 * One set's values, mirroring `setMetricsArg` in convex/sessions.ts.
 * Strength: [reps] + [weightLb]. Cardio: [durationMinutes] + [distanceMiles].
 * Activity: [durationMinutes]. Holds: [durationSeconds].
 * [effort] (cardio, activity) and [quality] (holds) are 0–100 percents; null when unset.
 */
@Serializable
data class SetMetrics(
    val kind: MetricsKind,
    val reps: Int? = null,
    val weightLb: Double? = null,
    val durationMinutes: Double? = null,
    val distanceMiles: Double? = null,
    val durationSeconds: Int? = null,
    val effort: Double? = null,
    val quality: Double? = null,
) {
    /** True when the set records real work; empty sets are dropped when a workout finishes. */
    val hasWork: Boolean
        get() = when (kind) {
            MetricsKind.STRENGTH -> (reps ?: 0) > 0
            MetricsKind.CARDIO -> (durationMinutes ?: 0.0) > 0 || (distanceMiles ?: 0.0) > 0
            MetricsKind.ACTIVITY -> (durationMinutes ?: 0.0) > 0
            MetricsKind.HOLDS -> (durationSeconds ?: 0) > 0
        }

    fun format(unit: WeightUnit): String = when (kind) {
        MetricsKind.STRENGTH -> {
            val weight = weightLb?.takeIf { it > 0 }
            if (weight == null) "${reps ?: 0} reps" else "${reps ?: 0} × ${unit.format(weight)}"
        }
        MetricsKind.CARDIO -> listOfNotNull(
            durationMinutes?.takeIf { it > 0 }?.let { "${it.trimmed()} min" },
            distanceMiles?.takeIf { it > 0 }?.let { "${it.trimmed()} mi" },
        ).joinToString(" · ").ifEmpty { "—" }
        MetricsKind.ACTIVITY -> durationMinutes?.takeIf { it > 0 }?.let { "${it.trimmed()} min" } ?: "—"
        MetricsKind.HOLDS -> "${durationSeconds ?: 0} s"
    }

    companion object {
        fun empty(kind: MetricsKind): SetMetrics = when (kind) {
            MetricsKind.STRENGTH -> SetMetrics(kind, reps = 0)
            MetricsKind.HOLDS -> SetMetrics(kind, durationSeconds = 0)
            else -> SetMetrics(kind)
        }
    }
}

/** The server stores pounds. Kilograms are a display/entry preference only. */
enum class WeightUnit(val symbol: String) {
    LB("lb"),
    KG("kg"),
    ;

    fun fromLb(lb: Double): Double = if (this == KG) lb * KG_PER_LB else lb
    fun toLb(value: Double): Double = if (this == KG) value / KG_PER_LB else value

    fun format(lb: Double): String = "${(Math.round(fromLb(lb) * 10) / 10.0).trimmed()} $symbol"

    private companion object {
        const val KG_PER_LB = 0.45359237
    }
}

fun Double.trimmed(): String = if (this % 1.0 == 0.0) toLong().toString() else "%.1f".format(this).trimEnd('0').trimEnd('.')
