package space.sgym.core.model

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PlanningTracesTest {
    private val now = Instant.parse("2026-11-20T12:00:00Z")

    @Test
    fun linesDescribeTheWeekThenTheSteps() {
        val targets = listOf(
            WeeklyTarget("c", "Chest", currentSets = 10, targetSets = 10, lastTrainedAt = now),
            WeeklyTarget("b", "Back", currentSets = 2, targetSets = 10, lastTrainedAt = Instant.parse("2026-11-15T12:00:00Z")),
            WeeklyTarget("x", "Calves", currentSets = 0, targetSets = 0, lastTrainedAt = null),
        )
        val lines = PlanningTraces.lines(targets, now).map { line -> line.joinToString("") { it.text } }
        assertEquals("This week: 12 of 20 target sets done", lines[0])
        assertEquals("Trained: Chest 10/10 · Back 2/10", lines[1])
        assertEquals("Behind: Back 2/10", lines[2])
        assertEquals("Back last trained 5 days ago", lines[3])
        assertEquals("Fitting it into a 45–75 min session", lines.last())
    }

    @Test
    fun noTargetsStillShowsTheSteps() {
        assertEquals(3, PlanningTraces.lines(emptyList(), now).size)
    }

    @Test
    fun progressEasesToNinetyThenCreeps() {
        assertEquals(0.0, PlanningTraces.progress(0.0, 10.0), 1e-9)
        assertEquals(0.9, PlanningTraces.progress(10.0, 10.0), 1e-9)
        val late = PlanningTraces.progress(60.0, 10.0)
        assertTrue(late > 0.9 && late < 0.97)
        assertEquals(14.0, PlanningTraces.expectedSeconds(emptyList()), 0.0)
        assertEquals(12.0, PlanningTraces.expectedSeconds(listOf(30.0, 9.0, 12.0)), 0.0)
    }
}
