package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

class SetSuggestionsTest {

    @Test
    fun splitsWarmupsAndWorkingSets() {
        val sets = listOf(
            SetMetrics(kind = MetricsKind.STRENGTH, reps = 10, weightLb = 135.0),
            SetMetrics(kind = MetricsKind.STRENGTH, reps = 5, weightLb = 185.0),
            SetMetrics(kind = MetricsKind.STRENGTH, reps = 5, weightLb = 225.0),
            SetMetrics(kind = MetricsKind.STRENGTH, reps = 5, weightLb = 225.0),
        )
        val split = SetSuggestions.split(sets)
        assertEquals(2, split.warmups.size)
        assertEquals(135.0, split.warmups[0].weightLb!!, 0.001)
        assertEquals(185.0, split.warmups[1].weightLb!!, 0.001)

        assertEquals(2, split.working.size)
        assertEquals(225.0, split.working[0].weightLb!!, 0.001)
        assertEquals(225.0, split.working[1].weightLb!!, 0.001)
    }

    @Test
    fun suggestsFromPreviousSessions() {
        val session1 = ProgressEntry(
            sessionId = "s1",
            date = Instant.now(),
            sets = listOf(
                SetMetrics(kind = MetricsKind.STRENGTH, reps = 10, weightLb = 135.0),
                SetMetrics(kind = MetricsKind.STRENGTH, reps = 5, weightLb = 225.0),
            )
        )
        val suggestions = SetSuggestions.suggest(listOf(session1))
        assertEquals(2, suggestions.size)
        assertEquals(SetRole.WARMUP, suggestions[0].role)
        assertEquals(135.0, suggestions[0].weightLb, 0.001)
        assertEquals(10, suggestions[0].reps)

        assertEquals(SetRole.WORKING, suggestions[1].role)
        assertEquals(225.0, suggestions[1].weightLb, 0.001)
        assertEquals(5, suggestions[1].reps)
    }

    @Test
    fun handlesEmptyHistory() {
        val suggestions = SetSuggestions.suggest(emptyList())
        assertTrue(suggestions.isEmpty())
    }
}
