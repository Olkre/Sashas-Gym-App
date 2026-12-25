package space.sgym.core.model

import java.time.Duration
import java.time.Instant

/**
 * iOS `planningTraces()`: short "thinking" lines built from the user's real week, revealed one by
 * one while "Plan this session" runs. Each line is a list of (text, bold) parts.
 */
object PlanningTraces {
    data class Part(val text: String, val bold: Boolean = false)

    fun lines(targets: List<WeeklyTarget>, now: Instant = Instant.now()): List<List<Part>> {
        val lines = mutableListOf<List<Part>>()
        val active = targets.filter { it.targetSets > 0 }
        fun list(items: List<WeeklyTarget>): List<Part> = items.flatMapIndexed { index, item ->
            (if (index > 0) listOf(Part(" · ")) else emptyList()) +
                listOf(Part(item.name, bold = true), Part(" ${item.currentSets}/${item.targetSets}"))
        }
        if (active.isNotEmpty()) {
            val done = active.sumOf { minOf(it.currentSets, it.targetSets) }
            val total = active.sumOf { it.targetSets }
            lines += listOf(Part("This week: "), Part("$done", bold = true), Part(" of $total target sets done"))
            val trained = active.filter { it.currentSets > 0 }
                .sortedByDescending { it.currentSets.toDouble() / it.targetSets }
            lines += if (trained.isEmpty()) listOf(Part("Nothing counted toward targets yet this week"))
            else listOf(Part("Trained: ")) + list(trained.take(3))
            val behind = active.filter { it.currentSets < it.targetSets }
                .sortedByDescending { it.targetSets - it.currentSets }
            if (behind.isNotEmpty()) lines += listOf(Part("Behind: ")) + list(behind.take(3))
            val stalest = behind.filter { it.lastTrainedAt != null }.minByOrNull { it.lastTrainedAt!! }
            if (stalest != null) {
                val days = Duration.between(stalest.lastTrainedAt, now).toDays()
                if (days >= 2) lines += listOf(Part(stalest.name, bold = true), Part(" last trained $days days ago"))
            }
        }
        lines += listOf(Part("Checking your last sets for progressive overload"))
        lines += listOf(Part("Picking exercises from your library"))
        lines += listOf(Part("Fitting it into a 45–75 min session"))
        return lines
    }

    /**
     * The planning bar's progress at [elapsed] seconds of [expected]: eases to 90% over the expected
     * time, then creeps toward 97% so a slow plan never looks finished or stalled.
     */
    fun progress(elapsed: Double, expected: Double): Double {
        val x = elapsed / expected.coerceAtLeast(4.0)
        return if (x <= 1) 0.9 * (1 - (1 - x) * (1 - x)) else 0.9 + 0.07 * (1 - kotlin.math.exp(-(x - 1) * 1.5))
    }

    /** Median of recent generation times on this device; 14 s before there are any. */
    fun expectedSeconds(recent: List<Double>): Double {
        if (recent.isEmpty()) return 14.0
        val sorted = recent.sorted()
        return sorted[sorted.size / 2]
    }
}
