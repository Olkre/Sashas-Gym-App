package space.sgym.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test

class WorkoutBaselinePersistenceTest {
    @Test fun restartRetainsAcknowledgedBaselineSeparatelyFromPendingEdits() {
        val baseline = DraftExercise("press", "Press", ExerciseType.BARBELL,
            listOf(DraftSet("stable-key", SetMetrics(MetricsKind.STRENGTH, reps = 8, weightLb = 100.0), "server-set", "cue")))
        val pending = baseline.copy(sets = listOf(baseline.sets.single().copy(metrics = baseline.sets.single().metrics.copy(reps = 10))))
        val draft = WorkoutDraft("session", 1000, listOf(pending), revision = 2, syncedRevision = 1, syncedExercises = listOf(baseline))
        val restored = Json.decodeFromString(WorkoutDraft.serializer(), Json.encodeToString(WorkoutDraft.serializer(), draft))
        assertFalse(restored.isSynced)
        assertEquals(10, restored.exercises.single().sets.single().metrics.reps)
        assertEquals(8, restored.syncedExercises!!.single().sets.single().metrics.reps)
        assertEquals("stable-key", restored.syncedExercises.single().sets.single().clientSetId)
    }
    @Test fun oldDraftsLoadWithoutInventingABaseline() {
        val restored = Json.decodeFromString(WorkoutDraft.serializer(), """{"startedAtMillis":1000,"exercises":[]}""")
        assertNull(restored.syncedExercises)
    }
}
