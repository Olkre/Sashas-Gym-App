package space.sgym.core.model

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionCatalogTest {
    private fun exercise(id: String, name: String, muscle: String? = null, type: ExerciseType = ExerciseType.MACHINE) = Exercise(
        id = id,
        name = name,
        type = type,
        description = null,
        icon = null,
        categories = emptyList(),
        muscles = listOfNotNull(muscle?.let { MuscleActivation("m-$it", it, 80.0) }),
    )

    private val catalog = listOf(
        exercise("curl", "Barbell Curl", "Biceps"),
        exercise("hammer", "Hammer Curl", "Biceps"),
        exercise("bench", "Bench Press", "Chest"),
        exercise("fly", "Pec Fly", "Chest"),
        exercise("squat", "Squat", "Quadriceps"),
        exercise("mystery", "Mystery Move"),
    )

    @Test
    fun groupsByStrongestMuscleThenName() {
        assertEquals(CatalogMuscleGroup.BICEPS, CatalogMuscleGroup.of(catalog[0]))
        assertEquals(CatalogMuscleGroup.UPPER_LEGS, CatalogMuscleGroup.of(catalog[4]))
        assertEquals(CatalogMuscleGroup.CHEST, CatalogMuscleGroup.of(exercise("x", "Incline Bench")))
        assertEquals(CatalogMuscleGroup.OTHER, CatalogMuscleGroup.of(catalog[5]))
    }

    @Test
    fun addedExercisesMoveToTheEndAndTheirSectionLeads() {
        val ranked = SessionCatalog.rank(catalog, CatalogQuery(), emptyMap())
        val sections = SessionCatalog.sections(ranked, addedIds = setOf("bench"), weeklyRanks = emptyMap(), query = CatalogQuery())
        assertEquals(CatalogMuscleGroup.CHEST, sections.first().group)
        assertTrue(sections.first().hasAdded)
        assertEquals(listOf("fly", "bench"), sections.first().exercises.map { it.id })
        assertEquals(CatalogMuscleGroup.OTHER, sections.last().group)
    }

    @Test
    fun followsWeeklyOrderLeastCompleteFirst() {
        val targets = listOf(
            WeeklyTarget("1", "Chest", currentSets = 10, targetSets = 10, lastTrainedAt = Instant.ofEpochMilli(5)),
            WeeklyTarget("2", "Upper Legs", currentSets = 2, targetSets = 10, lastTrainedAt = Instant.ofEpochMilli(5)),
            WeeklyTarget("3", "Biceps", currentSets = 2, targetSets = 10, lastTrainedAt = Instant.ofEpochMilli(1)),
        )
        val ranks = SessionCatalog.weeklyRanks(targets, emptyMap())
        val ranked = SessionCatalog.rank(catalog, CatalogQuery(), emptyMap())
        val sections = SessionCatalog.sections(ranked, emptySet(), ranks, CatalogQuery())
        assertEquals(
            listOf(CatalogMuscleGroup.BICEPS, CatalogMuscleGroup.UPPER_LEGS, CatalogMuscleGroup.CHEST, CatalogMuscleGroup.OTHER),
            sections.map { it.group },
        )
        // Sets in this workout count toward the week.
        val withSession = SessionCatalog.weeklyRanks(targets, mapOf("biceps" to 8))
        assertEquals(1, withSession["biceps"])
    }

    @Test
    fun searchMatchesNamesBeforeMuscles() {
        val ranked = SessionCatalog.rank(catalog, CatalogQuery(text = "chest"), emptyMap())
        assertEquals(setOf("bench", "fly"), ranked.map { it.id }.toSet())
        val filtered = SessionCatalog.rank(catalog, CatalogQuery(muscleGroup = CatalogMuscleGroup.BICEPS), mapOf("hammer" to 10L))
        assertEquals(listOf("hammer", "curl"), filtered.map { it.id })
    }

    @Test
    fun searchKeepsMatchesOutsideSelectedScope() {
        val exercises = listOf(
            exercise("barbell", "Barbell Bench Press", "Chest", ExerciseType.BARBELL),
            exercise("machine", "Bench Press", "Chest"),
            exercise("curl", "Machine Curl", "Biceps"),
        )
        val scope = CatalogQuery(type = ExerciseType.BARBELL)
        val ids = SessionCatalog.rank(exercises, scope.copy(text = "bench"), mapOf("machine" to 10L)).map { it.id }
        assertEquals(listOf("barbell", "machine"), ids)
        assertEquals(listOf("barbell"), SessionCatalog.rank(exercises, scope, emptyMap()).map { it.id })
        assertEquals(listOf("machine", "barbell"), SessionCatalog.rank(exercises, CatalogQuery(text = "Bench Press"), emptyMap()).map { it.id })
    }

    @Test
    fun suggestionsFollowThePlanAndNewSetsCopyTheLastOne() {
        val plan = listOf(SetMetrics(MetricsKind.STRENGTH, reps = 10, weightLb = 50.0), SetMetrics(MetricsKind.STRENGTH, reps = 8, weightLb = 60.0))
        assertEquals(plan[1], SetSuggestion.next(plan, loggedCount = 1, kind = MetricsKind.STRENGTH))
        assertNull(SetSuggestion.next(plan, loggedCount = 2, kind = MetricsKind.STRENGTH))
        assertNull(SetSuggestion.next(plan, loggedCount = 0, kind = MetricsKind.HOLDS))
        val copied = SetSuggestion.forNewSet(null, listOf(SetMetrics(MetricsKind.STRENGTH, reps = 0, weightLb = 20.0)), emptyList(), MetricsKind.STRENGTH)
        assertEquals(1, copied.reps)
        assertFalse(SetSuggestion.forNewSet(null, emptyList(), emptyList(), MetricsKind.STRENGTH).weightLb!! > 0)
    }

    @Test
    fun timedSuggestionsRepeatTheNewestWorkoutWithEffortAndQuality() {
        val older = ProgressEntry("a", java.time.Instant.parse("2026-11-01T10:00:00Z"), listOf(SetMetrics(MetricsKind.HOLDS, durationSeconds = 30, quality = 80.0)))
        val newer = ProgressEntry("b", java.time.Instant.parse("2026-11-10T10:00:00Z"), listOf(
            SetMetrics(MetricsKind.HOLDS, durationSeconds = 45, quality = 90.0),
            SetMetrics(MetricsKind.HOLDS, durationSeconds = 0),
            SetMetrics(MetricsKind.HOLDS, durationSeconds = 40, quality = 70.0),
        ))
        val plan = SetSuggestion.plan(listOf(older, newer), emptyList(), MetricsKind.HOLDS)
        assertEquals(listOf(45, 40), plan.map { it.durationSeconds })
        assertEquals(90.0, SetSuggestion.next(plan, 0, MetricsKind.HOLDS)?.quality)
        assertNull(SetSuggestion.next(plan, 2, MetricsKind.HOLDS))
        assertNull(SetSuggestion.next(plan, 0, MetricsKind.STRENGTH))
    }

    @Test
    fun recencyLabels() {
        val day = 86_400_000L
        assertEquals("today", SessionCatalog.recencyLabel(0, 1000))
        assertEquals("3d", SessionCatalog.recencyLabel(0, 3 * day))
        assertEquals("2wk", SessionCatalog.recencyLabel(0, 14 * day))
    }
}
