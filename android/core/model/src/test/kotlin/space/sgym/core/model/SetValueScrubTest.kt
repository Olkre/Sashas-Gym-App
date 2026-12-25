package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.model.SetValueScrub.Emphasis
import space.sgym.core.model.SetValueScrub.Kind

/** Mirrors ios/FastGymTests/SetValueScrubTests.swift. */
class SetValueScrubTest {

    @Test
    fun repsStepOncePerTravelAndClampAtOne() {
        val scrub = SetValueScrub(Kind.REPS, 2.0)
        var change = scrub.drag(17f)
        assertEquals(3.0, scrub.value, 0.0)
        assertEquals(1, change.steps.size)
        assertFalse(scrub.setDepth(100f))
        assertEquals(1.0, scrub.step, 0.0)
        change = scrub.drag(-80f)
        assertEquals(1.0, scrub.value, 0.0)
        assertTrue(change.hitLimit)
        assertTrue(scrub.overshoot < 0)
        scrub.drag(-scrub.overshoot)
        assertEquals(1.0, scrub.value, 0.0)
        assertEquals(0f, scrub.overshoot)
    }

    @Test
    fun poundsStartAtFiveAtTheRowAndTwoAndAHalfAbove() {
        val scrub = SetValueScrub(Kind.POUNDS, 135.0)
        assertEquals(5.0, scrub.step, 0.0)
        scrub.drag(17f)
        assertEquals(140.0, scrub.value, 0.0)
        assertTrue(scrub.setDepth(-50f))
        assertEquals(2.5, scrub.step, 0.0)
        scrub.drag(17f)
        assertEquals(142.5, scrub.value, 0.0)
    }

    @Test
    fun movingDownPicksBiggerSteps() {
        val scrub = SetValueScrub(Kind.POUNDS, 125.0)
        assertFalse(scrub.setDepth(30f))
        assertTrue(scrub.setDepth(50f))
        assertEquals(10.0, scrub.step, 0.0)
        assertTrue(scrub.setDepth(100f))
        assertEquals(25.0, scrub.step, 0.0)
        assertTrue(scrub.setDepth(150f))
        assertEquals(45.0, scrub.step, 0.0)
        assertFalse(scrub.setDepth(400f))
        // 45s land on the plate grid: 125 goes to 135, then 180.
        scrub.drag(17f)
        assertEquals(135.0, scrub.value, 0.0)
        scrub.drag(16f)
        assertEquals(180.0, scrub.value, 0.0)
        // A little slack on the way back stops flicker at a boundary.
        assertFalse(scrub.setDepth(134f))
        assertTrue(scrub.setDepth(120f))
        assertEquals(25.0, scrub.step, 0.0)
        assertTrue(scrub.setDepth(0f))
        assertEquals(5.0, scrub.step, 0.0)
    }

    @Test
    fun movingUpSelectsFinerStepsWithoutChangingWeight() {
        for ((kind, rowStep, fineStep) in listOf(Triple(Kind.POUNDS, 5.0, 2.5), Triple(Kind.KILOGRAMS, 2.5, 1.0))) {
            val scrub = SetValueScrub(kind, 90.0)
            val fine = SetValueScrub.FINE_LEVEL_SPACING
            assertFalse(scrub.setDepth(-fine + 1))
            assertEquals(rowStep, scrub.step, 0.0)
            assertTrue(scrub.setDepth(-fine))
            assertEquals(-1, scrub.level)
            assertEquals(fineStep, scrub.step, 0.0)
            assertEquals(90.0, scrub.value, 0.0)
            assertFalse(scrub.setDepth(-fine + 7))
            assertFalse(scrub.setDepth(-200f))
            val change = scrub.drag(scrub.pointsPerStep)
            assertEquals(listOf(90 + fineStep), change.steps.map { it.value })
            assertTrue(scrub.setDepth(-fine + 9))
            assertEquals(rowStep, scrub.step, 0.0)
            assertEquals(90 + fineStep, scrub.value, 0.0)
        }
    }

    @Test
    fun edgeRepeatStepAdvancesAndClamps() {
        val scrub = SetValueScrub(Kind.REPS, 998.0)
        assertEquals(999.0, scrub.repeatStep(up = true).steps.single().value, 0.0)
        assertTrue(scrub.repeatStep(up = true).hitLimit)
    }

    @Test
    fun offGridWeightLandsOnTheGridFirst() {
        val scrub = SetValueScrub(Kind.KILOGRAMS, 61.23)
        assertEquals(2.5, scrub.step, 0.0)
        assertEquals(62.5, scrub.stepped(61.23, up = true), 0.0)
        assertEquals(60.0, scrub.stepped(61.23, up = false), 0.0)
        assertEquals(62.5, scrub.stepped(60.0, up = true), 0.0)
    }

    @Test
    fun roundNumbersAndPlateLandmarks() {
        assertEquals(Emphasis.LANDMARK, SetValueScrub.emphasis(225.0, Kind.POUNDS))
        assertEquals(Emphasis.LANDMARK, SetValueScrub.emphasis(315.0, Kind.POUNDS))
        assertEquals(Emphasis.ROUND, SetValueScrub.emphasis(200.0, Kind.POUNDS))
        assertEquals(Emphasis.TICK, SetValueScrub.emphasis(140.0, Kind.POUNDS))
        assertEquals(Emphasis.LANDMARK, SetValueScrub.emphasis(100.0, Kind.KILOGRAMS))
        assertEquals(Emphasis.LANDMARK, SetValueScrub.emphasis(10.0, Kind.REPS))
        assertEquals(Emphasis.ROUND, SetValueScrub.emphasis(5.0, Kind.REPS))
        assertEquals(Emphasis.TICK, SetValueScrub.emphasis(7.0, Kind.REPS))
    }

    @Test
    fun activityTimeStepsAMinuteAndLandsOnTheGrid() {
        val scrub = SetValueScrub(Kind.MINUTES, 754.0)
        assertEquals(780.0, scrub.stepped(754.0, up = true), 0.0)
        val change = scrub.drag(scrub.pointsPerStep * 2)
        assertEquals(listOf(780.0, 840.0), change.steps.map { it.value })
        assertEquals("14", SetValueScrub.display(840.0, Kind.MINUTES).first)
        assertEquals("12:34", SetValueScrub.display(754.0, Kind.MINUTES).first)
        assertEquals("h", SetValueScrub.display(3900.0, Kind.MINUTES).second)
        assertEquals(Emphasis.LANDMARK, SetValueScrub.emphasis(1800.0, Kind.MINUTES))
    }

    @Test
    fun effortAndDistanceStopAtTheirEnds() {
        val effort = SetValueScrub(Kind.PERCENT, 99.0)
        val change = effort.drag(effort.pointsPerStep * 3)
        assertEquals(100.0, effort.value, 0.0)
        assertTrue(change.hitLimit)
        val miles = SetValueScrub(Kind.MILES, 3.0)
        miles.drag(miles.pointsPerStep)
        assertEquals(3.1, miles.value, 1e-9)
        assertEquals("3.1", SetValueScrub.display(3.1, Kind.MILES).first)
        assertEquals("5m", SetValueScrub.stepLabel(300.0, Kind.MINUTES))
        assertEquals("5s", SetValueScrub.stepLabel(5.0, Kind.SECONDS))
        assertEquals("2.5", SetValueScrub.stepLabel(2.5, Kind.POUNDS))
    }
}
