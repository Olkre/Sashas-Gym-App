package space.sgym.core.data

import java.time.Instant
import java.time.ZoneOffset
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.model.ExerciseLog
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.LoggedSet
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WorkoutSession

class WorkoutDataExportTest {

    @Test
    fun csvAndJsonContainExpectedWorkoutAndEscapedNotes() {
        val session = WorkoutSession(
            id = "sess-1",
            title = "Upper, Day",
            status = "completed",
            startedAt = Instant.parse("2026-11-26T15:00:00Z"),
            endedAt = Instant.parse("2026-11-26T15:45:00Z"),
            exercises = listOf(
                ExerciseLog(
                    sessionExerciseId = "se-1",
                    exerciseId = "ex-1",
                    name = "Bench Press",
                    type = ExerciseType.BARBELL,
                    sets = listOf(
                        LoggedSet(
                            id = "s-1",
                            clientSetId = "c-1",
                            metrics = SetMetrics(kind = MetricsKind.STRENGTH, reps = 8, weightLb = 185.0),
                            notes = "Paused \"hard\"",
                        ),
                    ),
                ),
            ),
        )

        val csv = WorkoutDataExport.csv(listOf(session), zone = ZoneOffset.UTC)
        assertTrue(csv.startsWith("date,workout,workout_notes,duration_minutes,exercise"))
        assertTrue(csv.contains("\"Upper, Day\""))
        assertTrue(csv.contains("\"Paused \"\"hard\"\"\""))
        assertTrue(csv.contains("Bench Press"))

        val json = WorkoutDataExport.json(listOf(session), now = Instant.parse("2026-11-26T16:00:00Z"))
        assertTrue(json.contains("\"app\": \"SGym\""))
        assertTrue(json.contains("\"Bench Press\""))
        assertTrue(json.contains("\"weightLb\": 185.0"))
    }
}
