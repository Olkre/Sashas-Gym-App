package space.sgym.core.model

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BodyWeightTrendTest {
    private val zone = ZoneOffset.UTC
    private val today = LocalDate.of(2026, 11, 26)
    private fun at(daysAgo: Long, lb: Double) = BodyWeightEntry(
        id = "e$daysAgo",
        weightLb = lb,
        recordedAt = today.minusDays(daysAgo).atStartOfDay(zone).toInstant().plusSeconds(3600),
    )

    @Test
    fun baselineRequiresFourDaysInSevenDayWindow() {
        val entries = listOf(at(5, 182.0), at(3, 181.0), at(1, 180.0))
        val trend = BodyWeightTrend(entries, today.atTime(12, 0).toInstant(zone), zone)
        assertFalse(trend.hasBaseline)
        assertEquals(1, trend.daysToBaseline)
        assertEquals(180.0, trend.currentLb!!, 0.001)

        val four = entries + at(0, 179.0)
        val withBaseline = BodyWeightTrend(four, today.atTime(12, 0).toInstant(zone), zone)
        assertTrue(withBaseline.hasBaseline)
        assertEquals(0, withBaseline.daysToBaseline)
        assertEquals(180.5, withBaseline.currentLb!!, 0.001)
    }

    @Test
    fun streakAndGoalProgressMatchIos() {
        val entries = listOf(at(2, 182.0), at(1, 181.0), at(0, 180.0))
        val trend = BodyWeightTrend(entries, today.atTime(12, 0).toInstant(zone), zone)
        assertEquals(3, trend.streak)
        assertTrue(trend.loggedToday)
        assertEquals(listOf(false, false, false, false, true, true, true), trend.lastWeek)

        val goal = BodyWeightGoal(targetLb = 170.0, startLb = 190.0)
        assertEquals(0.5, goal.progress(180.0), 0.001)
        assertFalse(goal.reached(180.0))
        assertTrue(goal.reached(170.0))
        assertTrue(goal.isToward(-1.0))
    }

    @Test
    fun periodComputesSlopeAndChanges() {
        val entries = listOf(at(10, 184.0), at(5, 182.0), at(0, 180.0))
        val now = today.atTime(12, 0).toInstant(zone)
        val trend = BodyWeightTrend(entries, now, zone)
        val period = trend.period(30, now, zone)!!
        assertEquals(-4.0, period.changeLb!!, 0.001)
        assertEquals(-2.8, period.weeklyRateLb!!, 0.05)
        assertNull(trend.change(90, now, zone))
    }
}
