package space.sgym.core.designsystem

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import space.sgym.core.model.WorkoutSummary

@Composable
fun WorkoutSummaryRow(session: WorkoutSummary, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val title = session.displayTitle(isUkrainianLocale())
    val date = session.startedAt.atZone(ZoneId.systemDefault()).toLocalDate()
    val daysAgo = ChronoUnit.DAYS.between(date, LocalDate.now())
    val whenText = when (daysAgo) {
        0L -> "Today"
        1L -> "Yesterday"
        in 2L..6L -> "${daysAgo}d ago"
        in 7L..27L -> "${daysAgo / 7}w ago"
        else -> date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))
    }
    val representative = session.representativeExercise
    val tint = when (session.setCount) {
        0 -> MaterialTheme.colorScheme.onSurfaceVariant
        in 1..3 -> Color(0xFF6B60CD)
        in 4..7 -> Color(0xFF2889E5)
        in 8..12 -> Color(0xFF0099B1)
        in 13..18 -> Color(0xFF30A32E)
        in 19..25 -> Color(0xFFE38916)
        else -> Color(0xFFE45147)
    }
    Surface(
        modifier = modifier.fillMaxWidth(),
        onClick = onClick,
        shape = RoundedCornerShape(18.dp),
        color = DashboardSurface,
    ) {
        Row(
            Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ExerciseBadge(
                name = representative?.name ?: session.exerciseNames.firstOrNull().orEmpty(),
                icon = representative?.icon,
                type = representative?.type,
                tint = tint,
            )
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold,
                    maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(
                    "${session.setCount} ${if (session.setCount == 1) "set" else "sets"} · $whenText",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}
