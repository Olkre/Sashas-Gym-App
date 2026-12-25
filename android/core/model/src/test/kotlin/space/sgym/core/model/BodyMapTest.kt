package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BodyMapTest {
    @Test
    fun resolvesCategoriesToRegions() {
        assertEquals(listOf(1, 2), MuscleMapResolver.resolveIds("Chest"))
        assertEquals(listOf(4, 5, 8), MuscleMapResolver.resolveIds("Shoulders"))
        assertEquals(listOf(7, 15, 17), MuscleMapResolver.resolveIds("Back"))
        assertEquals(listOf(10, 11), MuscleMapResolver.resolveIds("Core"))
        assertEquals(listOf(3, 6, 9), MuscleMapResolver.resolveIds("Arms"))
    }

    @Test
    fun resolvesAliasesAndDirectNames() {
        assertEquals(listOf(18), MuscleMapResolver.resolveIds("Neck"))
        assertEquals(listOf(6), MuscleMapResolver.resolveIds("Biceps"))
        assertEquals(listOf(7), MuscleMapResolver.resolveIds("Lats"))
        assertEquals(listOf(7), MuscleMapResolver.resolveIds("latissimus dorsi"))
        assertEquals(listOf(13), MuscleMapResolver.resolveIds("Quads"))
        assertEquals(listOf(14), MuscleMapResolver.resolveIds("Glutes"))
        assertEquals(listOf(16), MuscleMapResolver.resolveIds("Calves"))
    }

    @Test
    fun resolvesDisplayItemsDistributingSets() {
        val items = listOf(
            MuscleUsageItem(
                name = "Chest",
                sets = 4,
                activationWeightedSets = 4.0,
                exercises = listOf(MuscleUsageExercise("Bench Press", 4.0)),
            ),
            MuscleUsageItem(
                name = "Biceps",
                sets = 3,
                activationWeightedSets = 3.0,
                exercises = listOf(MuscleUsageExercise("Barbell Curl", 3.0)),
            ),
        )

        val displays = MuscleMapResolver.resolveDisplayItems(items)
        assertEquals(3, displays.size)

        // Lower chest & Upper chest get 2 sets each
        val lowerChest = displays.first { it.id == 1 }
        assertEquals(2, lowerChest.sets)
        assertEquals("Bench Press", lowerChest.exercises.first().name)

        val upperChest = displays.first { it.id == 2 }
        assertEquals(2, upperChest.sets)

        val biceps = displays.first { it.id == 6 }
        assertEquals(3, biceps.sets)
        assertEquals("Barbell Curl", biceps.exercises.first().name)
    }

    @Test
    fun resolvesTargetSets() {
        val targets = listOf(
            WeeklyTarget("1", "Chest", currentSets = 6, targetSets = 10, lastTrainedAt = null),
        )
        // Every chest region is measured against the whole weekly goal.
        assertEquals(10f, MuscleMapTargetResolver.targetSets(1, targets) ?: 0f, 0.01f)
        assertEquals(10f, MuscleMapTargetResolver.targetSets(2, targets) ?: 0f, 0.01f)
    }

    @Test
    fun goalFillPrefersPrimaryOverSecondary() {
        assertEquals(8.0, BodyMapGoalFill.score(sets = 8, activity = 8.0), 0.001)
        // 50% secondary: weighted 3, then scaled again → 1.5
        assertEquals(1.5, BodyMapGoalFill.score(sets = 6, activity = 3.0), 0.001)
        assertEquals(4.8 * 0.4, BodyMapGoalFill.score(sets = 12, activity = 4.8), 0.001)
    }

    @Test
    fun focusedSetsComeFromWeeklyTarget() {
        val targets = listOf(
            WeeklyTarget("1", "Forearms", currentSets = 0, targetSets = 4, lastTrainedAt = null),
            WeeklyTarget("2", "Chest", currentSets = 6, targetSets = 12, lastTrainedAt = null),
        )
        // Forearms is region 9.
        assertEquals(0, MuscleMapTargetResolver.focusedSets(9, targets))
        assertEquals(6, MuscleMapTargetResolver.focusedSets(1, targets))
    }
}
