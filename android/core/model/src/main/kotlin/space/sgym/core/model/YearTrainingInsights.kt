package space.sgym.core.model

import java.time.Duration
import java.time.Instant
import java.time.ZoneId

/** Session-derived figures. Callers label results when the history is incomplete. */
data class YearTrainingInsights(
    val totalSets: Int,
    val setsPerWorkout: Double,
    val usualHour: Int?,
    val totalMinutes: Double,
    val averageMinutes: Double?,
    val hoursPerWeek: Double,
    val favorites: List<Pair<String, Double>>,
    val neglected: List<Pair<String, Instant?>>,
    val growing: List<Pair<String, Double>>,
) {
    companion object {
        fun build(history: List<WorkoutSummary>, catalog: List<Exercise>, now: Instant, zone: ZoneId): YearTrainingInsights {
            val today = now.atZone(zone).toLocalDate()
            val rows = history.filter { it.startedAt.atZone(zone).year == today.year && !it.startedAt.isAfter(now) }
            val lengths = rows.mapNotNull { row -> row.endedAt?.let {
                Duration.between(row.startedAt, it).toMillis() / 60_000.0
            }?.takeIf { it in 5.0..300.0 } }
            val byName = catalog.associateBy { it.name.lowercase() }
            val year = mutableMapOf<Int, Double>()
            val recent = mutableMapOf<Int, Double>()
            val before = mutableMapOf<Int, Double>()
            val last = mutableMapOf<Int, Instant>()
            for (row in rows) {
                val age = Duration.between(row.startedAt, now).toMillis() / 86_400_000.0
                for ((name, count) in row.exerciseSetCounts) {
                    if (count <= 0) continue
                    for (muscle in byName[name.lowercase()]?.muscles.orEmpty()) {
                        if (muscle.percent <= 0) continue
                        val weight = count * muscle.percent / 100
                        for (region in MuscleMapResolver.resolveIds(muscle.name)) {
                            year[region] = (year[region] ?: 0.0) + weight
                            val window = if (age < 56) recent else if (age < 112) before else null
                            if (window != null) window[region] = (window[region] ?: 0.0) + weight
                            if (muscle.percent >= 40 && (last[region] == null || row.startedAt > last.getValue(region))) last[region] = row.startedAt
                        }
                    }
                }
            }
            val regions = MuscleMapResolver.muscleMap.keys
            val sets = rows.sumOf { it.setCount }
            return YearTrainingInsights(
                totalSets = sets,
                setsPerWorkout = if (rows.isEmpty()) 0.0 else sets.toDouble() / rows.size,
                usualHour = rows.groupingBy { it.startedAt.atZone(zone).hour }.eachCount().entries
                    .sortedWith(compareByDescending<Map.Entry<Int, Int>> { it.value }.thenBy { it.key }).firstOrNull()?.key,
                totalMinutes = lengths.sum(),
                averageMinutes = lengths.takeIf { it.isNotEmpty() }?.average(),
                hoursPerWeek = lengths.sum() / 60 / (today.dayOfYear / 7.0),
                favorites = year.entries.sortedByDescending { it.value }.take(3).map { MuscleMapResolver.name(it.key) to it.value },
                neglected = if (year.isEmpty()) emptyList() else regions.sortedBy { recent[it] ?: 0.0 }.take(3).map { MuscleMapResolver.name(it) to last[it] },
                growing = regions.filter { (before[it] ?: 0.0) >= 8 && (recent[it] ?: 0.0) > before.getValue(it) }
                    .sortedByDescending { recent.getValue(it) / before.getValue(it) }.take(3)
                    .map { MuscleMapResolver.name(it) to ((recent.getValue(it) / before.getValue(it) - 1) * 100) },
            )
        }
    }
}
