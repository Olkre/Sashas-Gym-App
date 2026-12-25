package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class OneRepMaxTest {
    @Test
    fun epleyMatchesTheChartEstimate() {
        assertEquals(262.5, OneRepMax.estimate(225.0, 5.0), 1e-9)
        assertEquals(225.0, OneRepMax.estimate(225.0, 1.0), 1e-9)
        assertEquals(0.0, OneRepMax.estimate(0.0, 5.0), 1e-9)
        assertEquals(0.0, OneRepMax.estimate(225.0, 0.0), 1e-9)
    }

    @Test
    fun repWeightsInvertTheEstimate() {
        val max = OneRepMax.estimate(100.0, 8.0)
        assertEquals(100.0, OneRepMax.weightForReps(8, max), 1e-9)
        assertEquals(max, OneRepMax.weightForReps(1, max), 1e-9)
        assertEquals(0.0, OneRepMax.weightForReps(0, max), 1e-9)
    }

    @Test
    fun roundsToLoadablePlates() {
        assertEquals(265.0, OneRepMax.roundedToPlates(262.5, WeightUnit.LB), 1e-9)
        assertEquals(260.0, OneRepMax.roundedToPlates(261.0, WeightUnit.LB), 1e-9)
        assertEquals(102.5, OneRepMax.roundedToPlates(101.3, WeightUnit.KG), 1e-9)
    }

    @Test
    fun tableHasTwelveRowsStartingAtTheMax() {
        val rows = OneRepMax.table(262.5, WeightUnit.LB)
        assertEquals(12, rows.size)
        assertEquals(OneRepMax.RepMax(1, 265.0, 100), rows.first())
        assertEquals(OneRepMax.RepMax(5, 225.0, 86), rows[4])
        assertTrue(rows.zipWithNext().all { (a, b) -> b.weight <= a.weight })
        assertTrue(OneRepMax.table(0.0, WeightUnit.LB).isEmpty())
    }
}
