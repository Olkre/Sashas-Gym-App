package space.sgym.core.model

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** Calendar-day recency used by the weekly target tiles. */
fun weeklyTargetRecency(lastTrainedAt: Instant?, liveSets: Int, today: LocalDate = LocalDate.now(), zone: ZoneId = ZoneId.systemDefault()): String {
    if (liveSets > 0) return "Today"
    val date = lastTrainedAt?.atZone(zone)?.toLocalDate() ?: return "4w+ ago"
    val days = ChronoUnit.DAYS.between(date, today).coerceAtLeast(0)
    return when {
        days == 0L -> "Today"
        days == 1L -> "Yesterday"
        days >= 14 -> "${days / 7}w ago"
        else -> "${days}d ago"
    }
}
