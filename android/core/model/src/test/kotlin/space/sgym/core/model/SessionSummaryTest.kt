package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionSummaryTest {
    @Test
    fun computesVolumeDurationAndPRs() {
        val draft = WorkoutDraft(
            startedAtMillis = 1000L,
            exercises = listOf(
                DraftExercise(
                    exerciseId = "ex1",
                    name = "Bench Press",
                    type = ExerciseType.BARBELL,
                    sets = listOf(
                        DraftSet("s1", SetMetrics(MetricsKind.STRENGTH, weightLb = 200.0, reps = 8)),
                        DraftSet("s2", SetMetrics(MetricsKind.STRENGTH, weightLb = 225.0, reps = 5)),
                    ),
                    previous = listOf(
                        SetMetrics(MetricsKind.STRENGTH, weightLb = 200.0, reps = 8),
                        SetMetrics(MetricsKind.STRENGTH, weightLb = 220.0, reps = 5),
                    ),
                ),
            ),
        )

        val summary = SessionSummaryBuilder.build(
            draft = draft,
            endedAtMillis = 1000L + 45 * 60_000L, // 45 mins
        )

        assertEquals("Bench Press", summary.title)
        assertEquals(45, summary.durationMinutes)
        assertEquals("45m", summary.formattedDuration())
        assertEquals(1, summary.exerciseCount)
        assertEquals(2, summary.setCount)
        // Volume: 200*8 + 225*5 = 1600 + 1125 = 2725
        assertEquals(2725.0, summary.volumeLb, 0.01)
        assertEquals("2.7k lb", summary.formattedVolume(WeightUnit.LB))
        // PR: 225x5 > 220x5!
        assertTrue(summary.personalRecordNames.contains("Bench Press"))
    }

    @Test
    fun countsOnlyLoggedSetsInSummaryAndMuscleCategories() {
        val blank = DraftSet("blank", SetMetrics(MetricsKind.STRENGTH, weightLb = 0.0, reps = 0))
        val workout = WorkoutDraft(
            startedAtMillis = 1_000L,
            exercises = listOf(
                DraftExercise(
                    exerciseId = "bench",
                    name = "Bench Press",
                    type = ExerciseType.BARBELL,
                    sets = listOf(blank, DraftSet("bench-set", SetMetrics(MetricsKind.STRENGTH, weightLb = 135.0, reps = 8))),
                ),
                DraftExercise(
                    exerciseId = "pullup",
                    name = "Pull-Up",
                    type = ExerciseType.CALISTHENICS,
                    sets = listOf(DraftSet("pullup-set", SetMetrics(MetricsKind.STRENGTH, reps = 7))),
                ),
                DraftExercise(
                    exerciseId = "squat",
                    name = "Squat",
                    type = ExerciseType.BARBELL,
                    sets = listOf(blank.copy(clientSetId = "blank-squat")),
                ),
            ),
        )

        val summary = SessionSummaryBuilder.build(workout, endedAtMillis = 60_000L)

        assertEquals("Bench Press + Pull-Up", summary.title)
        assertEquals(2, summary.exerciseCount)
        assertEquals(2, summary.setCount)
        assertEquals(1080.0, summary.volumeLb, 0.01)
        assertEquals(listOf(1, 1), summary.exercises.map { it.sets.size })
        assertEquals(mapOf(CatalogMuscleGroup.CHEST to 1, CatalogMuscleGroup.BACK to 1), summary.muscleCategories)
    }
}
