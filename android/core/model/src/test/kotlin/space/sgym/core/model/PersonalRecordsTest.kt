package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class PersonalRecordsTest {

    @Test
    fun benchmarkCalculation() {
        val history = listOf(
            ProgressEntry(
                sessionId = "s1",
                date = Instant.now(),
                sets = listOf(
                    SetMetrics(kind = MetricsKind.STRENGTH, reps = 10, weightLb = 135.0),
                    SetMetrics(kind = MetricsKind.STRENGTH, reps = 5, weightLb = 225.0),
                    SetMetrics(kind = MetricsKind.STRENGTH, reps = 3, weightLb = 245.0),
                )
            ),
            ProgressEntry(
                sessionId = "s2",
                date = Instant.now().minusSeconds(86400),
                sets = listOf(
                    SetMetrics(kind = MetricsKind.STRENGTH, reps = 8, weightLb = 185.0),
                    SetMetrics(kind = MetricsKind.STRENGTH, reps = 1, weightLb = 250.0),
                )
            )
        )

        val pr = PersonalRecords(history)
        assertTrue(pr.hasBenchmark)
        assertEquals(250.0, pr.bestWeight!!, 0.001)

        // Best reps at target
        assertEquals(1, PersonalRecords.bestReps(250.0, pr.performances))
        assertEquals(3, PersonalRecords.bestReps(245.0, pr.performances))
        assertEquals(5, PersonalRecords.bestReps(225.0, pr.performances))
        assertEquals(10, PersonalRecords.bestReps(135.0, pr.performances))
    }

    @Test
    fun celebratesNewWeightRecord() {
        val history = listOf(
            ProgressEntry(
                sessionId = "s1",
                date = Instant.now(),
                sets = listOf(SetMetrics(kind = MetricsKind.STRENGTH, reps = 5, weightLb = 200.0))
            )
        )
        val pr = PersonalRecords(history)

        val result = pr.evaluate(setId = "set-1", weightLb = 205.0, reps = 5)
        assertNotNull(result)
        assertEquals(PersonalRecords.Feedback.CELEBRATE, result!!.feedback)
        assertTrue(result.message.contains("205 lb"))
        assertTrue(result.message.contains("200 lb"))
        assertTrue(pr.isRecord("set-1"))

        // Subsequent edit with same or slight change only returns update, not celebrate
        val editResult = pr.evaluate(setId = "set-1", weightLb = 210.0, reps = 5)
        assertNotNull(editResult)
        assertEquals(PersonalRecords.Feedback.UPDATE, editResult!!.feedback)
    }

    @Test
    fun celebratesNewRepsRecordAtSameWeight() {
        val history = listOf(
            ProgressEntry(
                sessionId = "s1",
                date = Instant.now(),
                sets = listOf(SetMetrics(kind = MetricsKind.STRENGTH, reps = 5, weightLb = 200.0))
            )
        )
        val pr = PersonalRecords(history)

        val result = pr.evaluate(setId = "set-1", weightLb = 200.0, reps = 6)
        assertNotNull(result)
        assertEquals(PersonalRecords.Feedback.CELEBRATE, result!!.feedback)
        assertTrue(result.message.contains("6 reps"))
        assertTrue(result.message.contains("5 reps"))
        assertTrue(pr.isRecord("set-1"))
    }

    @Test
    fun ignoresNonRecordSets() {
        val history = listOf(
            ProgressEntry(
                sessionId = "s1",
                date = Instant.now(),
                sets = listOf(SetMetrics(kind = MetricsKind.STRENGTH, reps = 10, weightLb = 200.0))
            )
        )
        val pr = PersonalRecords(history)

        val result = pr.evaluate(setId = "set-1", weightLb = 180.0, reps = 8)
        assertNotNull(result)
        assertEquals(PersonalRecords.Feedback.NONE, result!!.feedback)
        assertFalse(pr.isRecord("set-1"))
    }

    @Test
    fun returnsNullWhenNoBenchmark() {
        val pr = PersonalRecords(emptyList())
        assertFalse(pr.hasBenchmark)
        assertNull(pr.evaluate("set-1", 200.0, 5))
    }
}
