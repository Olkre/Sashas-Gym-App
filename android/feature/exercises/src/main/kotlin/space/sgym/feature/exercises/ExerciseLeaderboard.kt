package space.sgym.feature.exercises

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import space.sgym.core.designsystem.Avatar
import space.sgym.core.model.LeaderboardPerformer
import space.sgym.core.model.WeightUnit

private val AVATAR = 40.dp

/**
 * iOS `LeaderboardView` (SGym's `ExerciseLeaderboardCard`): up to ten best performances in one
 * card, with the rank on the avatar's corner. Other athletes' rows open their profile.
 */
@Composable
internal fun ExerciseLeaderboard(
    performers: List<LeaderboardPerformer>?,
    failed: Boolean,
    unit: WeightUnit,
    onOpenMember: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val dates = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault()) }
    Surface(
        shape = RoundedCornerShape(20.dp),
        color = MaterialTheme.colorScheme.surfaceContainer,
        modifier = modifier.fillMaxWidth(),
    ) {
        when {
            performers == null && failed -> Message("Couldn't load the leaderboard.")
            performers == null -> Box(Modifier.fillMaxWidth().height(72.dp), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(
                    Modifier.size(22.dp).semantics { contentDescription = "Loading exercise leaderboard" },
                    strokeWidth = 2.dp,
                )
            }
            performers.isEmpty() -> Message("No recorded performance data yet.")
            else -> Column(Modifier.padding(vertical = 4.dp)) {
                performers.forEachIndexed { index, performer ->
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 14.dp + AVATAR + 12.dp))
                    PerformerRow(performer, unit, dates.format(performer.performedAt), onOpenMember)
                }
            }
        }
    }
}

@Composable
private fun Message(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().padding(vertical = 26.dp),
    )
}

@Composable
private fun PerformerRow(
    performer: LeaderboardPerformer,
    unit: WeightUnit,
    date: String,
    onOpenMember: (String) -> Unit,
) {
    val performance = performer.performance(unit)
    val opensProfile = !performer.isSelf
    Row(
        Modifier
            .fillMaxWidth()
            .then(if (opensProfile) Modifier.clickable { onOpenMember(performer.userId) } else Modifier)
            .padding(horizontal = 14.dp, vertical = 10.dp)
            .clearAndSetSemantics {
                contentDescription = listOfNotNull(
                    "Rank ${performer.rank}",
                    performer.userName,
                    if (performer.isSelf) "You" else null,
                    performance,
                    date,
                ).joinToString(", ")
            },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.size(AVATAR)) {
            Avatar(performer.userName, performer.userImageUrl, size = AVATAR)
            RankBadge(performer, Modifier.align(Alignment.BottomEnd).offset(x = 5.dp, y = 5.dp))
        }
        Row(
            Modifier.weight(1f),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                performer.userName,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            if (performer.isSelf) {
                Text(
                    "You",
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier
                        .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f), RoundedCornerShape(8.dp))
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }
        }
        Column(horizontalAlignment = Alignment.End) {
            Text(performance, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            Text(date, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun RankBadge(performer: LeaderboardPerformer, modifier: Modifier) {
    val podium = when (performer.podium) {
        LeaderboardPerformer.Podium.GOLD -> Color(0xFFFF9500)
        LeaderboardPerformer.Podium.SILVER -> Color(0xFF007AFF)
        LeaderboardPerformer.Podium.BRONZE -> Color(0xFFAF52DE)
        null -> null
    }
    Box(
        modifier
            .size(20.dp)
            .border(2.dp, MaterialTheme.colorScheme.surfaceContainer, CircleShape)
            .padding(2.dp)
            .background(podium ?: MaterialTheme.colorScheme.surfaceContainerHighest, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            "${performer.rank}",
            fontSize = 10.sp,
            fontWeight = FontWeight.Bold,
            color = if (podium != null) Color.White else MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}
