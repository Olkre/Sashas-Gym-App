package space.sgym.core.model

import java.time.DayOfWeek
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Test

class YearInTrainingTest {
    private fun date(value: String) = LocalDate.parse(value)

    @Test
    fun excludesOtherYearsFutureAndEmptyDaysAndCountsMultipleWorkouts() {
        val stats = YearInTraining.from(CalendarSummary(mapOf(
            date("2025-12-31") to 9,
            date("2026-01-01") to 2,
            date("2026-01-02") to 1,
            date("2026-01-03") to 0,
            date("2026-01-04") to 3,
            date("2026-01-06") to 1,
        ), 8, 100), date("2026-01-04"))
        assertEquals(6, stats.workouts)
        assertEquals(3, stats.activeDays)
        assertEquals(2, stats.longestStreak)
        assertEquals(8, stats.currentStreak)
        assertEquals(6, stats.monthly[0])
        assertEquals(3, stats.weekdays[DayOfWeek.SUNDAY])
        assertEquals(10.5, stats.perWeek, 0.001)
    }

    @Test
    fun supportsLeapDayAndIncludesItInElapsedDays() {
        val stats = YearInTraining.from(CalendarSummary(mapOf(
            date("2024-02-28") to 1,
            date("2024-02-29") to 1,
            date("2024-03-01") to 1,
        ), 3, 3), date("2024-03-01"))
        assertEquals(61, stats.elapsedDays)
        assertEquals(3, stats.longestStreak)
        assertEquals(listOf(0, 2, 1), stats.monthly.take(3))
        assertEquals(1.5, stats.perMonth, 0.001)
    }

    @Test
    fun trendUsesTwoNonoverlappingTwentyEightDayWindows() {
        val today = date("2026-11-12")
        val stats = YearInTraining.from(CalendarSummary(mapOf(
            today to 1,
            today.minusDays(27) to 2,
            today.minusDays(28) to 3,
            today.minusDays(55) to 4,
            today.minusDays(56) to 8,
        ), 1, 18), today)
        assertEquals(3, stats.recentWorkouts)
        assertEquals(7, stats.previousWorkouts)
    }

    @Test
    fun emptyYearAndJanuaryFirstHaveFiniteAverages() {
        val stats = YearInTraining.from(CalendarSummary(emptyMap(), 0, 0), date("2026-01-01"))
        assertEquals(0, stats.workouts)
        assertEquals(0, stats.longestStreak)
        assertEquals(0.0, stats.perWeek, 0.0)
        assertEquals(0.0, stats.perMonth, 0.0)
    }
}
