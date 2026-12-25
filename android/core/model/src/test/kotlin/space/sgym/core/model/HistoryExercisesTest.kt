package space.sgym.core.model

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

class HistoryExercisesTest {
    private fun log(name: String, vararg reps: Int) = ExerciseLog(
        sessionExerciseId = "row-$name",
        exerciseId = name,
        name = name,
        type = ExerciseType.entries.first(),
        sets = reps.mapIndexed { index, count ->
            LoggedSet(id = "$name-$index", clientSetId = null, metrics = SetMetrics(MetricsKind.STRENGTH, reps = count, weightLb = 135.0))
        },
    )

    private fun session(status: String) = WorkoutSession(
        id = "session",
        title = null,
        status = status,
        startedAt = Instant.EPOCH,
        endedAt = null,
        exercises = listOf(log("Bench Press", 6, 4), log("T-bar Row"), log("Hammer Curl", 0)),
    )

    @Test
    fun finishedWorkoutHidesExercisesWithoutLoggedSets() {
        val finished = session("completed")
        assertEquals(listOf("Bench Press"), finished.historyExercises.map { it.name })
        assertEquals(3, finished.exercises.size)
    }

    @Test
    fun liveWorkoutKeepsPlannedExercises() {
        assertEquals(listOf("Bench Press", "T-bar Row", "Hammer Curl"), session("active").historyExercises.map { it.name })
    }
}
