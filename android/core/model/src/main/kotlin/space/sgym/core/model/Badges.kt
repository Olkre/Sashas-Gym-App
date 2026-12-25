package space.sgym.core.model

import java.text.NumberFormat
import java.util.Locale

/** One badge from `badges:listMine`: the code-defined catalog entry plus the user's progress. */
data class BadgeStatus(
    val id: String,
    val name: String,
    val description: String,
    /** milestones, strength, consistency, volume or exploration. */
    val category: String,
    /** An SF Symbol name on iOS; Android picks its own artwork. */
    val icon: String,
    /** Set for plate milestones (bench, squat, deadlift, overhead_press) so the bar can be drawn. */
    val lift: String? = null,
    val earned: Boolean,
    val earnedAtMillis: Long? = null,
    val current: Double,
    val target: Double,
) {
    /** "3 / 10", or "12,400 / 50,000 lb" for volume and strength badges (iOS `progressLabel`). */
    val progressLabel: String
        get() {
            val format = NumberFormat.getIntegerInstance(Locale.US)
            val current = current.toLong()
            val target = target.toLong()
            return if (id.startsWith("volume_") || category == "strength") "${format.format(current)} / ${format.format(target)} lb"
            else "${format.format(minOf(current, target))} / ${format.format(target)}"
        }

    val fraction: Float get() = if (target > 0) (current / target).toFloat().coerceIn(0f, 1f) else 0f
}

data class BadgeList(val badges: List<BadgeStatus>, val earnedCount: Int, val totalCount: Int) {
    companion object {
        /** Display order and titles of the catalog's categories. */
        val categories = listOf(
            "milestones" to "Milestones",
            "strength" to "Strength",
            "consistency" to "Consistency",
            "volume" to "Volume",
            "exploration" to "Exploration",
        )
    }
}

/** A badge awarded since the last congratulation (`badges:pendingCelebrations`). */
data class EarnedBadge(
    val id: String,
    val name: String,
    val description: String,
    val category: String,
    val icon: String,
    val lift: String? = null,
    val target: Double,
    val earnedAtMillis: Long,
)

object BadgeCelebrationOrder {
    /** Strength milestones lead, since a loaded bar is the most fun thing to watch; then bigger targets. */
    fun ordered(badges: List<EarnedBadge>): List<EarnedBadge> = badges.sortedWith(
        compareByDescending<EarnedBadge> { if (it.lift != null) 2 else if (it.category == "strength") 1 else 0 }
            .thenByDescending { it.target },
    )
}

/**
 * Weight-to-plates maths for drawings of a loaded bar (iOS `BarbellPlates`). Uses the plate
 * calculator's sizes and heaviest-first fill, so a weight breaks down as `PlateLoad` does.
 */
object BarbellPlates {
    const val BAR_LB = 45.0

    /** The celebration's plate sizes, heaviest first. */
    val sizes = listOf(45.0, 35.0, 25.0, 10.0, 5.0, 2.5)

    /** The plate calculator's plate sizes, heaviest first. */
    fun sizes(unit: WeightUnit): List<Double> =
        if (unit == WeightUnit.LB) listOf(45.0, 35.0, 25.0, 10.0, 5.0, 2.5, 1.25)
        else listOf(25.0, 20.0, 15.0, 10.0, 5.0, 2.5, 1.25)

    fun standardBar(unit: WeightUnit): Double = if (unit == WeightUnit.LB) BAR_LB else 20.0

    /** Plates for one side, heaviest first, e.g. 225 → [45, 45]; 185 → [45, 25]. */
    fun perSide(totalLb: Double): List<Double> = perSide(totalLb, BAR_LB, sizes)

    fun perSide(total: Double, unit: WeightUnit): List<Double> = perSide(total, standardBar(unit), sizes(unit))

    /** Plates for one side, heaviest (innermost) first. Weight the plates can't make exactly is left off. */
    fun perSide(total: Double, bar: Double, sizes: List<Double>): List<Double> {
        if (!total.isFinite() || !bar.isFinite()) return emptyList()
        var remaining = maxOf(0.0, (total - bar) / 2)
        val result = mutableListOf<Double>()
        for (plate in sizes.filter { it > 0 }.sortedDescending()) {
            while (remaining + 1e-6 >= plate) {
                result += plate
                remaining -= plate
            }
        }
        return result
    }

    /** How many of [plates] (innermost first) are on the bar at [reached]: toward 315, a best of 280 loads two 45s. */
    fun loadedCount(plates: List<Double>, bar: Double, reached: Double): Int {
        if (!reached.isFinite()) return 0
        var total = bar
        var count = 0
        for (plate in plates) {
            total += 2 * plate
            if (total > reached + 1e-6) break
            count++
        }
        return count
    }
}
