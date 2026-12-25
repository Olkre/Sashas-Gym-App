package space.sgym.core.model

import java.time.Duration
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BodyWeightTest {
    private val now = Instant.parse("2026-11-15T12:00:00Z")
    private fun entry(daysAgo: Long, lb: Double) =
        BodyWeightEntry("e$daysAgo", lb, now.minus(Duration.ofDays(daysAgo)))

    @Test
    fun parsesTypedWeightInTheChosenUnit() {
        assertEquals(180.5, BodyWeight.parseLb(" 180,5 ", WeightUnit.LB)!!, 0.001)
        assertEquals(176.37, BodyWeight.parseLb("80", WeightUnit.KG)!!, 0.01)
    }

    @Test
    fun rejectsWeightsTheServerWouldRefuse() {
        assertNull(BodyWeight.parseLb("", WeightUnit.LB))
        assertNull(BodyWeight.parseLb("0", WeightUnit.LB))
        assertNull(BodyWeight.parseLb("-5", WeightUnit.LB))
        assertNull(BodyWeight.parseLb("1401", WeightUnit.LB))
        assertNull(BodyWeight.parseLb("700", WeightUnit.KG))
        assertNull(BodyWeight.parseLb("abc", WeightUnit.LB))
    }

    @Test
    fun changeSinceLastNeedsTwoEntries() {
        assertNull(BodyWeight.changeSinceLastLb(listOf(entry(1, 180.0))))
        assertEquals(-1.5, BodyWeight.changeSinceLastLb(listOf(entry(3, 181.5), entry(1, 180.0)))!!, 0.001)
    }

    @Test
    fun weeklyChangeComparesTheLastTwoSevenDayAverages() {
        val entries = listOf(entry(12, 184.0), entry(9, 182.0), entry(5, 181.0), entry(1, 179.0))
        assertEquals(-3.0, BodyWeight.weeklyAverageChangeLb(entries, now)!!, 0.001)
    }

    @Test
    fun weeklyChangeNeedsBothWeeks() {
        assertNull(BodyWeight.weeklyAverageChangeLb(listOf(entry(5, 181.0), entry(1, 179.0)), now))
        assertNull(BodyWeight.weeklyAverageChangeLb(listOf(entry(20, 181.0), entry(1, 179.0)), now))
    }

    @Test
    fun rangeFilterKeepsEverythingForAll() {
        val entries = listOf(entry(100, 190.0), entry(40, 185.0), entry(2, 180.0))
        assertEquals(1, BodyWeight.within(entries, 30, now).size)
        assertEquals(2, BodyWeight.within(entries, 90, now).size)
        assertEquals(3, BodyWeight.within(entries, 0, now).size)
    }

    @Test
    fun formatsInTheChosenUnit() {
        assertEquals("180.0 lb", BodyWeight.display(180.0, WeightUnit.LB))
        assertEquals("-1.5 lb", BodyWeight.signed(-1.5, WeightUnit.LB))
        assertEquals("+0.9 kg", BodyWeight.signed(2.0, WeightUnit.KG))
    }
}
