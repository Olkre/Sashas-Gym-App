package space.sgym.feature.settings

import java.time.LocalDate
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.WeeklyTarget

class ReminderContentTest {
    private val thursday = ZonedDateTime.parse("2026-11-19T18:00:00Z")

    @Test fun streakOnlyWarnsOnRiskDayWithoutWorkout() {
        val calendar = CalendarSummary(mapOf(LocalDate.parse("2026-11-17") to 1), 3, 3)
        assertEquals("3 days in a row. Log a workout today to keep it.", ReminderContent.streak(calendar, null, thursday))
        assertNull(ReminderContent.streak(calendar, thursday.toInstant(), thursday))
        assertNull(ReminderContent.streak(calendar, null, thursday, thursday.toInstant()))
        assertNull(ReminderContent.streak(calendar.copy(streak = 1), null, thursday))
        assertNull(ReminderContent.streak(calendar, null, thursday.plusDays(1)))
        assertNull(ReminderContent.streak(calendar, null, thursday.plusHours(4)))
    }

    @Test fun targetsOnlyNamesUnmetCategoriesInProgressOrder() {
        fun target(id: String, current: Int, goal: Int) = WeeklyTarget(id, id, current, goal, null)
        val targets = listOf(target("all", 0, 10), target("Chest", 4, 10), target("Back", 1, 10), target("Legs", 5, 5))
        assertEquals("Back and Chest are behind this week. There's still time to catch up.", ReminderContent.targets(targets, thursday))
        assertNull(ReminderContent.targets(targets, thursday.plusDays(1)))
        assertNull(ReminderContent.targets(listOf(target("Legs", 5, 5)), thursday))
        assertNull(ReminderContent.targets(listOf(target("Chest", 0, 0)), thursday))
    }
}
