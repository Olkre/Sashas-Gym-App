package space.sgym.core.model

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class OthersDoingTest {
    private fun exercise(id: String, name: String) = Exercise(
        id = id,
        name = name,
        type = ExerciseType.MACHINE,
        description = null,
        icon = null,
        categories = emptyList(),
        muscles = emptyList(),
    )

    private val catalog = listOf(exercise("bench", "Bench Press"), exercise("squat", "Squat"), exercise("row", "Row"))
        .associateBy { it.id }

    private val now = Instant.parse("2026-11-12T12:00:00Z")

    private fun other(id: String, secondsAgo: Long, count: Int = 1, who: String? = "Sam Smith") = OthersExercise(
        id = id,
        name = id,
        lastStartedAt = now.minusSeconds(secondsAgo),
        activeUserCount = count,
        representativeUserName = who,
        activeUsers = emptyList(),
    )

    @Test
    fun keepsServerOrderAndSkipsAddedOrUnknownExercises() {
        val others = listOf(other("squat", 10), other("gone", 20), other("bench", 30), other("row", 40), other("squat", 50))
        val row = SessionCatalog.othersDoing(others, catalog, addedIds = setOf("row"), query = CatalogQuery())
        assertEquals(listOf("squat", "bench"), row.map { it.id })
    }

    @Test
    fun hiddenWhileSearchingOrFiltering() {
        val others = listOf(other("squat", 10))
        assertTrue(SessionCatalog.othersDoing(others, catalog, emptySet(), CatalogQuery(text = "sq")).isEmpty())
        assertTrue(SessionCatalog.othersDoing(others, catalog, emptySet(), CatalogQuery(type = ExerciseType.BARBELL)).isEmpty())
        assertTrue(
            SessionCatalog.othersDoing(others, catalog, emptySet(), CatalogQuery(muscleGroup = CatalogMuscleGroup.CHEST)).isEmpty(),
        )
        assertEquals(1, SessionCatalog.othersDoing(others, catalog, emptySet(), CatalogQuery(text = "  ")).size)
    }

    @Test
    fun labelsMatchIos() {
        assertEquals("now", other("a", 59).timeLabel(now))
        assertEquals("5m ago", other("a", 5 * 60 + 30).timeLabel(now))
        assertEquals("2h ago", other("a", 2 * 3_600 + 10).timeLabel(now))
        assertEquals("1d ago", other("a", 90_000).timeLabel(now))
        assertEquals("now", other("a", -30).timeLabel(now))
        assertEquals("Sam · now", other("a", 0).label(now))
        assertEquals("3 people · 5m ago", other("a", 300, count = 3).label(now))
        assertEquals("1 person · now", other("a", 0, who = null).label(now))
    }
}
