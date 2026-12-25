package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class SessionTitleTest {
    @Test
    fun mergesLegsArmsAndUpperBodyLikeIos() {
        assertEquals("Legs", SessionTitle.text(listOf("Quads", "Hamstrings", "Calves")))
        assertEquals("Chest, Shoulders & Arms", SessionTitle.text(listOf("Chest", "Shoulders", "Triceps", "Biceps")))
        assertEquals("Legs & Upper Body", SessionTitle.text(listOf("Quads", "Chest", "Back", "Shoulders")))
    }

    @Test
    fun summaryUsesCustomTitleThenShortExerciseListThenMuscleGroups() {
        val workout = WorkoutSummary(
            id = "workout",
            title = null,
            startedAt = java.time.Instant.EPOCH,
            setCount = 8,
            exerciseNames = listOf(" Squats ", "Leg curls", "Calf raises"),
            topCategoryNames = listOf("Upper Legs", "Calves"),
            exercises = listOf(
                WorkoutSummaryExercise("Squats", "strength", "squat", 3),
                WorkoutSummaryExercise("Leg curls", "strength", "legcurl", 4),
                WorkoutSummaryExercise("Calf raises", "strength", null, 1),
            ),
        )
        assertEquals("Legs", workout.displayTitle())
        assertEquals("Leg curls", workout.representativeExercise?.name)
        assertEquals("legcurl", workout.representativeExercise?.icon)
        assertEquals("Squats, Leg curls", workout.copy(exerciseNames = workout.exerciseNames.take(2)).displayTitle())
        assertEquals("Training day", workout.copy(title = " Training day ").displayTitle())
        assertEquals("Squats, Leg curls, Calf raises", workout.copy(topCategoryNames = emptyList()).displayTitle())
    }

    @Test
    fun nextExercisesFiltersAndChecksAnchor() {
        val next = NextExercises(
            anchorExerciseId = "ex1",
            anchorUsualSets = 3,
            usualExerciseCount = 4,
            items = listOf(
                NextExercises.Item("ex2", "Incline Press", "dumbbell", source = "habit", afterExerciseId = "ex1", afterExerciseName = "Bench Press"),
                NextExercises.Item("ex3", "Rows", "barbell", source = "others", isLive = false),
                NextExercises.Item("ex4", "Pullups", "calisthenics", source = "others", isLive = true, personName = "Sam"),
            ),
        )
        val notDone = next.strip(listOf("ex1" to 2), emptySet(), setOf("ex2", "ex3", "ex4"), hasActiveSession = true)
        assertEquals(null, notDone)

        val ready = next.strip(listOf("ex1" to 3), emptySet(), setOf("ex2", "ex3", "ex4"), hasActiveSession = true)
        assertEquals(listOf("ex2", "ex4"), ready?.items?.map { it.exerciseId })
    }
}
