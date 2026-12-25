package space.sgym.core.designsystem

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.progressSemantics
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.unit.dp
import space.sgym.core.model.WeeklyTarget

@Composable
fun WeeklyTargetTile(target: WeeklyTarget, live: Int, recency: String?, modifier: Modifier, onClick: () -> Unit) {
    val total = target.currentSets + live
    val ratio = if (target.targetSets > 0) total.toFloat() / target.targetSets else 0f
    val tint = when {
        ratio >= 1f -> Color(0xFF30A32E)
        ratio >= 0.8f -> Color(0xFF0D9CAF)
        ratio >= 0.55f -> Color(0xFF3387E5)
        ratio >= 0.33f -> Color(0xFF8763D5)
        else -> Color(0xFFE48B25)
    }
    Surface(
        onClick = onClick,
        modifier = modifier,
        color = DashboardSurface,
        shape = RoundedCornerShape(18.dp),
    ) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Text(target.name, style = MaterialTheme.typography.titleSmall)
                    if (recency != null) {
                        Text(recency, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                Text(
                    "$total/${target.targetSets}",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Spacer(Modifier.weight(1f))
            val track = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.16f)
            Canvas(
                Modifier.fillMaxWidth().height(8.dp).progressSemantics(ratio.coerceIn(0f, 1f)),
            ) {
                val segments = target.targetSets.coerceIn(1, 24)
                val gap = minOf(2.dp.toPx(), size.width / segments * 0.25f)
                val width = (size.width - gap * (segments - 1)) / segments
                val filled = ratio * segments
                val completed = if (target.targetSets > 0) target.currentSets.toFloat() / target.targetSets * segments else 0f
                val corner = CornerRadius(minOf(2.dp.toPx(), width / 2))
                for (index in 0 until segments) {
                    val left = index * (width + gap)
                    val point = Offset(left, 0f)
                    val block = Size(width, size.height)
                    drawRoundRect(track, point, block, corner)
                    val liveWidth = (filled - index).coerceIn(0f, 1f) * width
                    val completedWidth = (completed - index).coerceIn(0f, 1f) * width
                    clipRect(left = left, right = left + liveWidth) {
                        drawRoundRect(tint.copy(alpha = 0.42f), point, block, corner)
                    }
                    clipRect(left = left, right = left + completedWidth) {
                        drawRoundRect(tint, point, block, corner)
                    }
                }
            }
        }
    }
}
