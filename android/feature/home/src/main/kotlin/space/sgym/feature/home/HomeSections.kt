package space.sgym.feature.home

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.progressSemantics
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.Icon
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import space.sgym.core.designsystem.DashboardSurface
import space.sgym.core.designsystem.WeeklyTargetTile
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.FastIcons
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.CommunityActivity
import space.sgym.core.model.WeeklyTarget

private val StreakTint = Color(0xFFFF5000)
private val WeeklyTint = Color(0xFF00C91B)
private const val WEEKLY_GOAL = 5

/** Streak, this month's lifts and this week against a goal of 5, like iOS `HomeHighlightsStrip`. */
@Composable
internal fun HighlightsStrip(calendar: CalendarSummary?, today: LocalDate, weekStart: LocalDate) {
    val days = calendar?.workoutDays.orEmpty()
    val month = days.filterKeys { it.year == today.year && it.month == today.month }.values.sum()
    val week = days.filterKeys { !it.isBefore(weekStart) && !it.isAfter(today) }.values.sum()
    val streak = calendar?.streak
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp).testTag("home_highlights"),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Highlight(MetricIcon.Flame, StreakTint, "Streak", streak?.let { "$it ${if (it == 1) "day" else "days"}" } ?: "—", Modifier.weight(1f))
        Highlight(
            MetricIcon.Lifter,
            Color(0xFF009BFF),
            "${today.month.getDisplayName(TextStyle.SHORT, Locale.getDefault())} lifts",
            if (calendar == null) "—" else "$month lift${if (month == 1) "" else "s"}",
            Modifier.weight(1f),
        )
        Highlight(MetricIcon.Flag, WeeklyTint, "Weekly", if (calendar == null) "—" else "$week/$WEEKLY_GOAL", Modifier.weight(1f))
    }
}

private enum class MetricIcon { Flame, Lifter, Flag }

@Composable
private fun Highlight(symbol: MetricIcon, tint: Color, label: String, value: String, modifier: Modifier) {
    Card(
        modifier,
        shape = RoundedCornerShape(18.dp),
        colors = CardDefaults.cardColors(containerColor = DashboardSurface),
    ) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(Modifier.size(24.dp).background(tint.copy(alpha = 0.16f), CircleShape), contentAlignment = Alignment.Center) {
                    MetricGlyph(symbol, tint, Modifier.size(14.dp))
                }
                Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, maxLines = 1)
        }
    }
}

@Composable
private fun MetricGlyph(kind: MetricIcon, tint: Color, modifier: Modifier = Modifier) {
    val icon = when (kind) {
        MetricIcon.Flame -> FastIcons.Flame
        MetricIcon.Lifter -> FastIcons.Training
        MetricIcon.Flag -> FastIcons.FinishFlag
    }
    Icon(icon, contentDescription = null, tint = tint, modifier = modifier)
}

/** Completed and in-progress sets share the same per-goal blocks. */
@Composable
internal fun WeeklyTargetsCard(
    targets: List<WeeklyTarget>,
    liveSets: Map<String, Int>,
    onSelectTarget: (String) -> Unit,
) {
    val liveTotal = targets.filter { it.id != "all" }.sumOf { liveSets[it.name.lowercase()] ?: 0 }
    fun pending(target: WeeklyTarget): Int =
        if (target.id == "all") liveTotal else liveSets[target.name.lowercase()] ?: 0
    val sorted = targets.sortedWith(compareBy<WeeklyTarget> { it.id == "all" }.thenBy {
        if (it.targetSets > 0) (it.currentSets + pending(it)).toDouble() / it.targetSets else 1.0
    }.thenBy { it.lastTrainedAt ?: Instant.EPOCH })
    val columns = if (LocalDensity.current.fontScale >= 1.4f) 1 else 2

    Column(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp).testTag("home_targets"),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "Weekly targets",
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.weight(1f).semantics { heading() },
            )
            TextButton(onClick = { onSelectTarget("All") }) { Text("View all") }
        }
        sorted.chunked(columns).forEach { row ->
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { target ->
                    WeeklyTargetTile(target, pending(target), space.sgym.core.model.weeklyTargetRecency(target.lastTrainedAt, pending(target)), Modifier.weight(1f).fillMaxHeight()) { onSelectTarget(target.name) }
                }
                if (row.size < columns) Spacer(Modifier.weight(1f))
            }
        }
    }
}

/** Recent workouts by people you follow, newest first (`home:activityFeed`). */
@Composable
internal fun ActivityRow(
    activity: List<CommunityActivity>,
    ranks: Map<String, Int>,
    onOpenMember: (String) -> Unit = {},
) {
    LazyRow(
        contentPadding = PaddingValues(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.testTag("home_activity"),
    ) {
        items(activity, key = { it.id }) { item ->
            Card(
                Modifier.width(200.dp).clickable { onOpenMember(item.userId) },
                shape = RoundedCornerShape(20.dp),
                colors = CardDefaults.cardColors(containerColor = DashboardSurface),
            ) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box {
                            Avatar(item.userName, size = 36.dp)
                            ranks[item.userId]?.let { rank ->
                                Box(
                                    Modifier.align(Alignment.BottomEnd).size(16.dp).background(rankColor(rank), CircleShape),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text("$rank", style = MaterialTheme.typography.labelSmall, color = Color.White)
                                }
                            }
                        }
                        Column(Modifier.weight(1f)) {
                            Text(item.userName, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(relativeTime(item.startedAt), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    Text(
                        "${item.exercisesCount} exercises · ${item.setsCount} sets",
                        style = MaterialTheme.typography.bodyMedium,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (item.durationMinutes > 0) Pill("${item.durationMinutes} min")
                        item.streak?.takeIf { it > 1 }?.let { Pill("🔥 $it") }
                        if (item.isFriend) Pill("Friend")
                    }
                }
            }
        }
    }
}

@Composable
private fun Pill(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        modifier = Modifier
            .background(MaterialTheme.colorScheme.surfaceVariant, RoundedCornerShape(50))
            .padding(horizontal = 8.dp, vertical = 3.dp),
    )
}

private fun relativeTime(instant: Instant): String {
    val minutes = Duration.between(instant, Instant.now()).toMinutes()
    return when {
        minutes < 1 -> "just now"
        minutes < 60 -> "${minutes}m ago"
        minutes < 24 * 60 -> "${minutes / 60}h ago"
        else -> relativeDays(instant)
    }
}

private fun relativeDays(instant: Instant): String {
    val days = Duration.between(instant, Instant.now()).toDays()
    return when (days) {
        0L -> "today"
        1L -> "yesterday"
        else -> "$days days ago"
    }
}

