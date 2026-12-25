package space.sgym.core.designsystem

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutLinearInEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The record amber (iOS `HistoryChartView.recordColor`). */
val RecordColor = Color(0xFFFFAE2E)

/** Trophy tint: the record amber on dark backgrounds, a deeper amber that stays visible on light ones. */
val recordTint: Color
    @Composable get() = if (isSystemInDarkTheme()) RecordColor else Color(0xFFE38700)

/**
 * One personal-record message. A new [id] shows the toast again (haptic, fresh 3.5 s timer); the
 * same id with new text refreshes the open toast in place.
 */
@Immutable
data class RecordToast(val id: Long, val title: String, val message: String)

/**
 * iOS `PersonalRecordToast`: a glass card that slides down over everything, just under the status
 * bar, so it never pushes the page around. It hides itself after 3.5 s; a tap hides it sooner.
 * Only one shows at a time.
 *
 * It lives in its own window, made when a toast appears, so it also sits above an open sheet.
 */
@Composable
fun PersonalRecordToastHost(toast: RecordToast?, onDismissed: () -> Unit) {
    // Kept while the exit animation runs after [toast] clears.
    var shown by remember { mutableStateOf(toast) }
    if (toast != null) shown = toast
    val current = shown ?: return
    val onDismissedNow by rememberUpdatedState(onDismissed)

    val density = LocalDensity.current
    val top = WindowInsets.statusBars.getTop(density) + with(density) { 6.dp.roundToPx() }
    val cardWidth = LocalConfiguration.current.screenWidthDp.dp - 32.dp
    val position = remember(top) {
        object : PopupPositionProvider {
            override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize) =
                IntOffset((windowSize.width - popupContentSize.width) / 2, top)
        }
    }
    val haptics = LocalHapticFeedback.current
    val y = remember { Animatable(-24f) }
    val scale = remember { Animatable(0.92f) }
    val alpha = remember { Animatable(0f) }
    var leaving by remember { mutableStateOf(false) }

    suspend fun hide() {
        if (leaving) return
        leaving = true
        val out = tween<Float>(250, easing = FastOutLinearInEasing)
        kotlinx.coroutines.coroutineScope {
            launch { y.animateTo(-16f, out) }
            launch { scale.animateTo(0.95f, out) }
            alpha.animateTo(0f, out)
        }
        shown = null
        onDismissedNow()
    }

    // A new record (or a replay) pops it in; the timer restarts on every change of text too.
    LaunchedEffect(current.id) {
        haptics.performHapticFeedback(HapticFeedbackType.Confirm)
        if (leaving || alpha.value == 0f) {
            leaving = false
            y.snapTo(-24f); scale.snapTo(0.92f)
            val inSpring = spring<Float>(dampingRatio = 0.75f, stiffness = 200f)
            launch { y.animateTo(0f, inSpring) }
            launch { scale.animateTo(1f, inSpring) }
            launch { alpha.animateTo(1f, tween(180)) }
        }
    }
    LaunchedEffect(current) {
        delay(3_500)
        hide()
    }
    var tapped by remember { mutableStateOf(0) }
    LaunchedEffect(tapped) { if (tapped > 0) hide() }
    // Cleared from outside (e.g. the set was removed): leave the same way.
    LaunchedEffect(toast == null) { if (toast == null) hide() }

    Popup(popupPositionProvider = position, properties = PopupProperties(focusable = false, clippingEnabled = false)) {
        val shape = RoundedCornerShape(28.dp)
        Row(
            Modifier
                .width(cardWidth)
                .graphicsLayer {
                    translationY = y.value * density.density
                    scaleX = scale.value
                    scaleY = scale.value
                    this.alpha = alpha.value
                }
                .shadow(16.dp, shape, clip = false)
                .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.94f), shape)
                .border(0.5.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f), shape)
                .clip(shape)
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { tapped++ }
                .semantics { liveRegion = LiveRegionMode.Polite }
                .padding(horizontal = 18.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Icon(painterResource(R.drawable.ic_trophy), contentDescription = null, tint = recordTint, modifier = Modifier.size(28.dp))
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(current.title, fontSize = 17.sp, lineHeight = 21.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onSurface)
                Text(
                    current.message,
                    fontSize = 14.sp,
                    lineHeight = 18.sp,
                    fontWeight = FontWeight.Medium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
