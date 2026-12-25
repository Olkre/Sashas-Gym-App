package space.sgym.core.model

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Test

class WeeklyTargetRecencyTest {
    private val zone = ZoneId.of("America/New_York")
    private val today = LocalDate.of(2026, 11, 29)

    @Test fun usesCalendarDaysAndCompactWeeks() {
        assertEquals("Yesterday", weeklyTargetRecency(Instant.parse("2026-11-29T04:55:00Z"), 0, today, zone))
        assertEquals("4d ago", weeklyTargetRecency(Instant.parse("2026-11-25T17:00:00Z"), 0, today, zone))
        assertEquals("2w ago", weeklyTargetRecency(Instant.parse("2026-11-15T17:00:00Z"), 0, today, zone))
        assertEquals("4w+ ago", weeklyTargetRecency(null, 0, today, zone))
        assertEquals("Today", weeklyTargetRecency(null, 1, today, zone))
    }
}
