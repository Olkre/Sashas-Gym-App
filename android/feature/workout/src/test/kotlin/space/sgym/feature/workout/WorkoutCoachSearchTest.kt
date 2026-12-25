package space.sgym.feature.workout

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.DraftSet
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WorkoutDraft

class WorkoutCoachSearchTest {

    @Test
    fun detectsQuestionsAndUkrainianRequests() {
        assertTrue(WorkoutCoachSearch.isQuestion("What should I train next?"))
        assertTrue(WorkoutCoachSearch.isQuestion("recommend an exercise for upper chest"))
        assertTrue(WorkoutCoachSearch.isQuestion("порадь щось на спину"))
        assertFalse(WorkoutCoachSearch.isQuestion("bench press"))
    }

    @Test
    fun proposesStartTimeAndFormatsWorkoutContext() {
        val now = 1_700_000_000_000L
        assertTrue(WorkoutCoachSearch.editsStartTime("Started my workout 20 minutes ago"))
        assertEquals(now - 20 * 60_000L, WorkoutCoachSearch.proposedStartMillis("started 20 minutes ago", now, now))

        val draft = WorkoutDraft(
            sessionId = "s-1",
            startedAtMillis = now,
            exercises = listOf(
                DraftExercise(
                    exerciseId = "ex-1",
                    name = "Squat",
                    type = ExerciseType.BARBELL,
                    sets = listOf(DraftSet("c-1", SetMetrics(MetricsKind.STRENGTH, reps = 5, weightLb = 225.0))),
                ),
            ),
        )
        val context = WorkoutCoachSearch.workoutContext(draft)
        assertTrue(context.contains("Squat: 5 reps at 225"))
    }
}
