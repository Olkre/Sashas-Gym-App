package space.sgym.core.designsystem

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test
import space.sgym.core.designsystem.bodymap.BodyMapColors
import space.sgym.core.model.MuscleUsageDisplay
import space.sgym.core.model.WeeklyTarget

class BodyMapColorsTest {
    private fun target(name: String, current: Int, goal: Int) =
        WeeklyTarget(name.lowercase(), name, currentSets = current, targetSets = goal, lastTrainedAt = null)

    private fun display(id: Int, sets: Int, activity: Double) =
        MuscleUsageDisplay(id = id, name = "Muscle $id", sets = sets, activity = activity)

    @Test
    fun upperLegsAtFiveOfTwelveStaysUnderHalfFilled() {
        val items = listOf(display(13, 5, 5.0), display(14, 5, 3.5), display(12, 5, 3.0))
        val targets = listOf(target("Upper Legs", 5, 12))

        val quads = BodyMapColors.colorForMuscle(13, items, targets, isDark = false)

        assertEquals(BodyMapColors.activityColor(5f / 12f), quads)
        assertNotEquals(BodyMapColors.activityColor(1f), quads)
        listOf(12, 14).forEach { id ->
            val color = BodyMapColors.colorForMuscle(id, items, targets, isDark = false)
            assertNotEquals(BodyMapColors.activityColor(0.5f), color)
        }
    }

    @Test
    fun assistingVolumeNeverReadsFullerThanTheWeeklyTile() {
        val items = listOf(display(3, 12, 12.0))
        val targets = listOf(target("Triceps", 1, 6))

        assertEquals(
            BodyMapColors.activityColor(1f / 6f),
            BodyMapColors.colorForMuscle(3, items, targets, isDark = false),
        )
    }

    @Test
    fun completedTargetPaintsFullColor() {
        val items = listOf(display(13, 12, 12.0))
        val targets = listOf(target("Upper Legs", 12, 12))

        assertEquals(
            BodyMapColors.activityColor(1f),
            BodyMapColors.colorForMuscle(13, items, targets, isDark = false),
        )
    }
}
