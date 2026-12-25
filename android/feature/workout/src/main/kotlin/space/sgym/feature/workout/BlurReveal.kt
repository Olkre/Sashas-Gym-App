package space.sgym.feature.workout

import android.os.Build
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

/**
 * Blur-in: the view arrives from a soft blur, a little low and transparent, after [delayMillis].
 * Re-runs whenever [key] changes, which is how rows stagger in after a plan arrives or changes.
 */
@Composable
internal fun Modifier.blurIn(key: Any?, delayMillis: Int = 0): Modifier {
    val progress = remember(key) { Animatable(0f) }
    LaunchedEffect(key) {
        delay(delayMillis.toLong())
        progress.animateTo(1f, spring(dampingRatio = 1f, stiffness = 260f))
    }
    val t = progress.value
    return this
        .graphicsLayer {
            alpha = t
            translationY = (1f - t) * 8.dp.toPx()
            scaleX = 0.98f + 0.02f * t
            scaleY = 0.98f + 0.02f * t
        }
        .then(if (Build.VERSION.SDK_INT >= 31 && t < 1f) Modifier.blur(((1f - t) * 10f).dp) else Modifier)
}
