package space.sgym.feature.workout

import org.junit.Assert.assertEquals
import org.junit.Test
import space.sgym.core.model.BarbellPlates
import space.sgym.core.model.SetValueScrub
import space.sgym.core.model.WeightUnit

/** Badge drawings and the plate calculator must load a weight the same way. */
class BarbellPlatesParityTest {
    @Test
    fun badgeBreakdownMatchesThePlateCalculatorForEveryRulerStep() {
        for (unit in WeightUnit.entries) {
            val bar = BarbellPlates.standardBar(unit)
            val maximum = SetValueScrub.maximum(weightScrubKind(unit))
            assertEquals(PlateLoad.preview(unit, bar).sizes, BarbellPlates.sizes(unit))
            var displayed = bar
            while (displayed <= maximum) {
                assertEquals("$displayed ${unit.symbol}", PlateLoad.preview(unit, displayed).pairs, BarbellPlates.perSide(displayed, unit))
                displayed += 2.5
            }
        }
    }
}
