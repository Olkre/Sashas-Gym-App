package space.sgym.core.model

import java.time.Instant
import java.time.ZoneId
import org.junit.Assert.*
import org.junit.Test

class YearTrainingInsightsTest {
    private val now = Instant.parse("2026-11-12T18:00:00Z")
    private val zone = ZoneId.of("America/New_York")
    private val exercise = Exercise("x", "Bench", ExerciseType.BARBELL, null, null, emptyList(), listOf(MuscleActivation("m", "Triceps", 50.0)))
    private fun row(id: String, daysAgo: Long, minutes: Long, sets: Int) = WorkoutSummary(
        id, null, now.minusSeconds(daysAgo * 86400), sets, listOf("Bench"),
        now.minusSeconds(daysAgo * 86400).plusSeconds(minutes * 60), mapOf("Bench" to sets),
    )
    @Test fun filtersDurationsAndUsesActivationWeightsAndGrowthBaseline() {
        val stats = YearTrainingInsights.build(listOf(row("a", 2, 60, 32), row("b", 70, 4, 16), row("c", 90, 301, 2)), listOf(exercise), now, zone)
        assertEquals(50, stats.totalSets)
        assertEquals(60.0, stats.totalMinutes, 0.0)
        assertEquals(60.0, stats.averageMinutes!!, 0.0)
        assertEquals(25.0, stats.favorites.single().second, 0.0)
        assertEquals("Triceps", stats.growing.single().first)
        assertEquals(77.777, stats.growing.single().second, 0.01)
        assertEquals(14, stats.usualHour)
    }
    @Test fun ignoresPriorYearAndFutureAndHandlesEmptyData() {
        val stats = YearTrainingInsights.build(listOf(row("old", 400, 60, 99), row("future", -2, 60, 99)), emptyList(), now, zone)
        assertEquals(0, stats.totalSets)
        assertNull(stats.averageMinutes)
        assertNull(stats.usualHour)
        assertTrue(stats.favorites.isEmpty())
    }
}
