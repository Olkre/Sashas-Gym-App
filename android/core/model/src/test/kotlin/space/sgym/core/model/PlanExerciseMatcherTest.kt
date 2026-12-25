package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PlanExerciseMatcherTest {

    private fun exercise(id: String, name: String, isArchived: Boolean = false) = Exercise(
        id = id,
        name = name,
        type = ExerciseType.BARBELL,
        description = null,
        icon = null,
        categories = emptyList(),
        muscles = emptyList(),
        isArchived = isArchived,
    )

    private val catalog = listOf(
        exercise("bar", "Bench Press (Barbell)"),
        exercise("db", "Bench Press (Dumbbell)"),
        exercise("sq", "Back Squat"),
        exercise("dl", "Deadlift"),
    )

    @Test
    fun exactMatchesWin() {
        val match = PlanExerciseMatcher.resolve("bench press (barbell)", catalog)
        assertEquals("bar", match?.id)
    }

    @Test
    fun ambiguousMatchReturnsNull() {
        // "Bench Press" matches both Barbell and Dumbbell when stripped
        val match = PlanExerciseMatcher.resolve("Bench Press", catalog)
        assertNull(match)
    }

    @Test
    fun singleCandidateMatchesNormalized() {
        val singleCatalog = listOf(catalog[0])
        val match = PlanExerciseMatcher.resolve("Bench Press", singleCatalog)
        assertEquals("bar", match?.id)
    }

    @Test
    fun emptyNameReturnsNull() {
        val match = PlanExerciseMatcher.resolve("", catalog)
        assertNull(match)
    }

    @Test
    fun archivedExercisesAreIgnored() {
        val archivedCatalog = listOf(exercise("old", "Bench Press", isArchived = true))
        val match = PlanExerciseMatcher.resolve("Bench Press", archivedCatalog)
        assertNull(match)
    }

    @Test
    fun exactMatchesIgnoreCaseAndWhitespace() {
        val match = PlanExerciseMatcher.resolve("  BACK SQUAT  ", catalog)
        assertEquals("sq", match?.id)
    }
}
