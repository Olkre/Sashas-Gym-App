package space.sgym.core.designsystem

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Initials in a circle tinted from the name, so each person keeps the same colour. */
@Composable
fun Avatar(
    name: String,
    imageUrl: String? = null,
    modifier: Modifier = Modifier,
    size: Dp = 40.dp,
) {
    val tint = ExerciseIcons.tint(name)
    val initials = name.split(' ', '.', '@').filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1).uppercase() }
    Box(modifier.size(size).background(tint.copy(alpha = 0.18f), CircleShape), contentAlignment = Alignment.Center) {
        Text(
            initials.ifEmpty { "?" },
            color = tint,
            fontWeight = FontWeight.SemiBold,
            style = if (size >= 48.dp) MaterialTheme.typography.titleMedium else MaterialTheme.typography.labelLarge,
        )
    }
}
