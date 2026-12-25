package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ExerciseSearchTest {
    @Test fun substringAndCompact() {
        assertTrue(ExerciseSearch.matches("Bench Press", "bench"))
        assertTrue(ExerciseSearch.matches("Pull-Up", "pullup"))
    }

    @Test fun wordsInAnyOrderWithTypos() {
        assertTrue(ExerciseSearch.matches("Incline Dumbbell Press", "dumbel incline"))
        assertFalse(ExerciseSearch.matches("Leg Press", "bench"))
    }

    @Test fun accentsIgnored() {
        assertTrue(ExerciseSearch.matches("Développé couché", "developpe"))
    }

    @Test fun prefixMatchesSortFirst() {
        val names = listOf("Incline Bench Press", "Bench Press", "Close-Grip Bench Press")
        assertEquals("Bench Press", ExerciseSearch.filter(names, "bench") { it }.first())
    }

    @Test fun weightUnits() {
        assertEquals("100 kg", WeightUnit.KG.format(220.462))
        assertEquals(220.462, WeightUnit.KG.toLb(100.0), 0.001)
        assertEquals("8 × 185 lb", SetMetrics(MetricsKind.STRENGTH, reps = 8, weightLb = 185.0).format(WeightUnit.LB))
    }
}
