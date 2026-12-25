package space.sgym.feature.exercises

import java.time.Instant
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import space.sgym.core.model.BodyWeightEntry
import space.sgym.core.model.WeightUnit

class PercentileProfileTest {
    private fun entry(id: String, lb: Double, epochSecond: Long) = BodyWeightEntry(id, lb, Instant.ofEpochSecond(epochSecond))

    @Test fun usesTheProfileSexAndTheMostRecentWeighIn() {
        val profile = PercentileProfile.from(" Female ", listOf(entry("new", 150.5, 200), entry("old", 160.0, 100)))
        assertEquals("female", profile.sex)
        assertEquals(150.5, profile.bodyWeightLb!!, 0.0001)
    }

    @Test fun leavesUnknownValuesEmpty() {
        val profile = PercentileProfile.from("other", emptyList())
        assertNull(profile.sex)
        assertNull(profile.bodyWeightLb)
        assertNull(PercentileProfile.from(null, listOf(entry("zero", 0.0, 1), entry("nan", Double.NaN, 2))).bodyWeightLb)
        assertEquals("", profile.bodyWeightText(WeightUnit.LB))
    }

    @Test fun showsTheWeightInTheDisplayedUnit() {
        val profile = PercentileProfile(sex = "male", bodyWeightLb = 185.0)
        assertEquals("185", profile.bodyWeightText(WeightUnit.LB, Locale.US))
        assertEquals("83.91", profile.bodyWeightText(WeightUnit.KG, Locale.US))
        assertEquals("83,91", profile.bodyWeightText(WeightUnit.KG, Locale.GERMANY))
    }
}
