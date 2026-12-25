package space.sgym.core.designsystem

import android.text.format.DateUtils
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

/**
 * iOS `SessionActionBar`: Home's pinned Start / Continue session capsule. Black in light mode and
 * white in dark mode so it always stands out, with a bolt and a bold centred title. While a
 * workout is live it reads "Continue session" over "Started 2 hours ago with 1 exercise" and gets
 * tighter padding. It shrinks a little while pressed.
 */
@Composable
fun SessionActionBar(
    startedAtMillis: Long?,
    exerciseCount: Int,
    starting: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    failed: Boolean = false,
) {
    val dark = isSystemInDarkTheme()
    val fill = if (dark) Color.White else Color.Black
    val ink = if (dark) Color.Black else Color.White
    val inkDetail = if (dark) Color.Black.copy(alpha = 0.7f) else Color.White.copy(alpha = 0.75f)
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, tween(160), label = "pressScale")

    // "Started 2 hours ago" moves on with the clock.
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(startedAtMillis) {
        while (startedAtMillis != null) {
            now = System.currentTimeMillis()
            delay(30_000)
        }
    }
    val live = startedAtMillis != null
    val title = when {
        live -> "Continue session"
        starting -> "Starting…"
        failed -> "Try again"
        else -> "Start session"
    }
    val detail = startedAtMillis?.let { started ->
        val ago = if (now - started < DateUtils.MINUTE_IN_MILLIS) "just now"
        else DateUtils.getRelativeTimeSpanString(started, now, DateUtils.MINUTE_IN_MILLIS).toString().lowercase()
        "Started $ago with $exerciseCount ${if (exerciseCount == 1) "exercise" else "exercises"}"
    }

    Surface(
        shape = CircleShape,
        color = fill,
        contentColor = ink,
        shadowElevation = 6.dp,
        modifier = modifier
            .fillMaxWidth()
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .semantics(mergeDescendants = true) {
                contentDescription = listOfNotNull(title, detail).joinToString(", ")
            },
    ) {
        Column(
            Modifier
                .clickable(interactionSource = interaction, indication = null, enabled = !starting, role = Role.Button, onClick = onClick)
                .animateContentSize(spring(dampingRatio = 1f, stiffness = 900f))
                // The taller Start bar gives way to a tighter bar when the subtitle shows.
                .padding(horizontal = 20.dp, vertical = if (detail == null) 22.dp else 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Row(
                Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally),
            ) {
                if (starting) {
                    CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = ink)
                } else {
                    Icon(painterResource(R.drawable.ic_bolt), contentDescription = null, tint = ink, modifier = Modifier.size(22.dp))
                }
                Text(title, fontSize = 20.sp, lineHeight = 24.sp, fontWeight = FontWeight.Bold, color = ink, textAlign = TextAlign.Center)
            }
            if (detail != null) {
                Text(detail, fontSize = 13.sp, lineHeight = 16.sp, fontWeight = FontWeight.Medium, color = inkDetail, textAlign = TextAlign.Center)
            }
        }
    }
}
