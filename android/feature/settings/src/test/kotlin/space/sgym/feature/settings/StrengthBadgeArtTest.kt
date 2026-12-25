package space.sgym.feature.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.model.BarbellPlates
import space.sgym.core.model.WeightUnit

class StrengthBadgeArtTest {
    private val milestones = mapOf(
        "bench" to listOf(135.0, 185.0, 225.0, 275.0, 315.0, 405.0),
        "squat" to listOf(135.0, 225.0, 315.0, 405.0, 495.0),
        "deadlift" to listOf(135.0, 225.0, 315.0, 405.0, 495.0, 585.0),
        "overhead_press" to listOf(95.0, 135.0, 185.0, 225.0),
    )

    @Test
    fun everyMilestoneFitsTheTile() {
        // The Android tile is 78 × 40 dp inside its padding; iOS cards are 96 × 44.
        for ((width, height) in listOf(78f to 40f, 96f to 44f)) {
            for ((lift, weights) in milestones) {
                val setting = StrengthBadgeSetting.of(lift)!!
                for (weight in weights) {
                    val plates = BarbellPlates.perSide(weight, WeightUnit.LB)
                    val layout = StrengthBadgeLayout(setting, plates, loaded = 1, width = width, height = height)
                    val bounds = layout.bounds
                    assertTrue("$lift $weight $bounds", bounds.left >= 0f && bounds.top >= 0f && bounds.right <= width && bounds.bottom <= height)
                    assertEquals(plates.size * 2, layout.plates.size)
                    layout.plates.chunked(2).forEach { (left, right) ->
                        assertEquals(width, left.rect.center.x + right.rect.center.x, 0.001f)
                        assertTrue(right.rect.left > layout.collars[1].right)
                    }
                    assertEquals(minOf(2, plates.size * 2), layout.plates.count { it.loaded })
                }
            }
        }
    }

    @Test
    fun onlyBarbellLiftsHaveASetting() {
        assertEquals(StrengthBadgeSetting.BENCH, StrengthBadgeSetting.of("bench"))
        assertEquals(StrengthBadgeSetting.SQUAT_RACK, StrengthBadgeSetting.of("squat"))
        assertEquals(StrengthBadgeSetting.FLOOR, StrengthBadgeSetting.of("deadlift"))
        assertEquals(StrengthBadgeSetting.PRESS_RACK, StrengthBadgeSetting.of("overhead_press"))
        assertNull(StrengthBadgeSetting.of(null))
        assertNull(StrengthBadgeSetting.of("row"))
    }

    @Test
    fun plateSummaryGroupsMatchingPlates() {
        assertEquals("45 + 25 lb per side", strengthBadgePlateSummary("bench", 185.0))
        assertEquals("3 × 45 lb per side", strengthBadgePlateSummary("deadlift", 315.0))
        assertEquals("25 lb per side", strengthBadgePlateSummary("overhead_press", 95.0))
        assertNull(strengthBadgePlateSummary(null, 315.0))
        assertNull(strengthBadgePlateSummary("bench", 45.0))
    }

    @Test
    fun platesUseThePlateCalculatorColours() {
        assertEquals(0, PlateArt.rank(45.0, WeightUnit.LB))
        assertEquals(2, PlateArt.rank(25.0, WeightUnit.LB))
        assertEquals(PlateArt.steel, PlateArt.color(PlateArt.rank(2.5, WeightUnit.LB), WeightUnit.LB))
        assertEquals(PlateArt.color(0, WeightUnit.KG), PlateArt.color(3, WeightUnit.LB))
    }
}
