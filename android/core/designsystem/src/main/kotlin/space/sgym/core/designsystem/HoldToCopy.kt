package space.sgym.core.designsystem

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.geometry.Rect
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.ui.unit.round
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitLongPressOrCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WeightUnit

private enum class CopyPhase { HIDDEN, HELD, DONE, CANCELLED }

/**
 * Where a copied set lands. The page that logs copies provides one; [expect] snapshots the set ids
 * already on screen, the new row reports its window bounds through [arrive] and stays hidden
 * ([isArriving]) until the chip has flown into it and calls [finish] (iOS `morphCopyChip`).
 */
@Stable
class CopyLanding(private val currentIds: () -> Set<String>) {
    private var baseline by mutableStateOf<Set<String>?>(null)
    var target by mutableStateOf<Rect?>(null)
        private set

    fun expect() {
        target = null
        baseline = currentIds()
    }

    /** True for a row that appeared after [expect], while the chip is still on its way. */
    fun isArriving(id: String): Boolean = baseline?.let { id !in it } == true

    fun arrive(id: String, boundsInWindow: Rect) {
        if (isArriving(id)) target = boundsInWindow
    }

    fun finish() {
        baseline = null
        target = null
    }
}

val LocalCopyLanding = compositionLocalOf<CopyLanding?> { null }

/** Where the values start inside a set row: its padding, chevron and gap (StrengthSetRow). */
private val ROW_VALUES_INSET = 60.dp
private val ROW_HEADER_HEIGHT = 64.dp
/** Row values (20 sp) over chip values (17 sp). */
private const val ROW_SCALE = 20f / 17f

/**
 * iOS "copy a previous set": hold a past set (≈0.35 s) and it lifts off as a chip above the
 * finger with a + ring beside it; slide right to fill the ring and the set is logged. Letting go
 * before the ring fills puts it back. A plain tap does nothing, so scrolling history can't log
 * sets by accident. While held, the gesture owns the finger: the page, pager and sheet don't move.
 *
 * [content] gets `lifted` to dim the source while its chip is out.
 */
@Composable
fun HoldToCopySet(
    set: SetMetrics,
    unit: WeightUnit,
    accent: Color,
    enabled: Boolean,
    onCopy: (SetMetrics) -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable (lifted: Boolean) -> Unit,
) {
    val haptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    val copy by rememberUpdatedState(onCopy)
    val currentSet by rememberUpdatedState(set)
    var anchor by remember { mutableStateOf(IntRect.Zero) }
    var phase by remember { mutableStateOf(CopyPhase.HIDDEN) }
    var progress by remember { mutableFloatStateOf(0f) }
    var windowWidth by remember { mutableFloatStateOf(0f) }
    // Frozen while the chip is out, so it doesn't jump when the new row pushes the list down.
    var heldAnchor by remember { mutableStateOf(IntRect.Zero) }
    val landing = LocalCopyLanding.current
    val slide = with(density) { 90.dp.toPx() }
    val minSlide = with(density) { 44.dp.toPx() }
    val edge = with(density) { 12.dp.toPx() }

    val label = "Add ${setSummaryPlain(set, unit)} to this workout"
    Box(
        modifier
            .onGloballyPositioned { coordinates ->
                val origin = coordinates.localToWindow(Offset.Zero)
                anchor = IntRect(IntOffset(origin.x.toInt(), origin.y.toInt()), coordinates.size)
                windowWidth = coordinates.findRootCoordinates().size.width.toFloat()
            }
            .then(
                if (enabled) Modifier.semantics {
                    customActions = listOf(CustomAccessibilityAction(label) { copy(currentSet); true })
                } else Modifier,
            )
            .pointerInput(enabled) {
                if (!enabled) return@pointerInput
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val press = awaitLongPressOrCancellation(down.id) ?: return@awaitEachGesture
                    press.consume()
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    progress = 0f
                    heldAnchor = anchor
                    phase = CopyPhase.HELD
                    val startX = press.position.x
                    val room = windowWidth - edge - (anchor.left + startX)
                    val distance = minOf(slide, maxOf(minSlide, room))
                    var done = false
                    while (true) {
                        // Initial pass: the list, pager and sheet never see this finger again.
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        change.consume()
                        if (!change.pressed) break
                        if (done) continue
                        progress = ((change.position.x - startX) / distance).coerceIn(0f, 1f)
                        if (progress >= 1f) {
                            done = true
                            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                            landing?.expect()
                            phase = CopyPhase.DONE
                            copy(currentSet)
                        }
                    }
                    if (!done) phase = CopyPhase.CANCELLED
                }
            },
    ) {
        content(phase == CopyPhase.HELD)
        if (phase != CopyPhase.HIDDEN) {
            CopyChipPopup(
                set = set,
                unit = unit,
                accent = accent,
                anchor = heldAnchor,
                phase = phase,
                landing = landing,
                progress = progress,
                onGone = { if (phase != CopyPhase.HELD) phase = CopyPhase.HIDDEN },
            )
        }
    }
    LaunchedEffect(enabled) { if (!enabled && phase == CopyPhase.HELD) phase = CopyPhase.CANCELLED }
}

@Composable
private fun CopyChipPopup(
    set: SetMetrics,
    unit: WeightUnit,
    accent: Color,
    anchor: IntRect,
    phase: CopyPhase,
    progress: Float,
    landing: CopyLanding?,
    onGone: () -> Unit,
) {
    val chip = remember { Animatable(0f) }
    val fly = remember { Animatable(0f) }
    val plus = remember { Animatable(0f) }
    val ring = remember { Animatable(0f) }
    var chipSize by remember { mutableStateOf(IntSize.Zero) }
    var windowSize by remember { mutableStateOf(IntSize.Zero) }
    var flying by remember { mutableStateOf(false) }
    /** The row's last bounds, so the chip stays put while it fades after the row is revealed. */
    var landedAt by remember { mutableStateOf<androidx.compose.ui.geometry.Rect?>(null) }
    val density = LocalDensity.current
    // If the chip goes away early (sheet closed, page left), never leave the new row hidden.
    DisposableEffect(Unit) { onDispose { landing?.finish() } }

    val clearance = with(density) { 14.dp.toPx() }
    val margin = with(density) { 12.dp.toPx() }
    val plusRoom = with(density) { (40 + 8).dp.toPx() }
    // The chip sits over its source, raised above the finger; the + ring always goes to its right.
    fun chipOrigin(): Offset {
        val maxX = (windowSize.width - margin - plusRoom - chipSize.width).coerceAtLeast(margin)
        val x = (anchor.center.x - chipSize.width / 2f).coerceIn(margin, maxX)
        val y = (anchor.center.y - chipSize.height - clearance).coerceAtLeast(margin)
        return Offset(x, y)
    }

    LaunchedEffect(progress, phase) {
        if (phase == CopyPhase.HELD) ring.animateTo(progress, tween(60))
    }
    LaunchedEffect(phase) {
        when (phase) {
            CopyPhase.HELD -> {
                launch { chip.animateTo(1f, spring(dampingRatio = 0.7f, stiffness = 700f)) }
                plus.animateTo(1f, spring(dampingRatio = 0.6f, stiffness = 500f))
            }
            CopyPhase.DONE -> {
                ring.snapTo(1f)
                delay(160)
                launch { plus.animateTo(0f, tween(220)) }
                // Wait for the new row (local save, usually a frame or two); give up after 2 s like iOS.
                val target = landing?.let { l ->
                    withTimeoutOrNull(2_000) { snapshotFlow { l.target }.filterNotNull().first() }
                }
                if (target != null) {
                    flying = true
                    fly.animateTo(1f, spring(dampingRatio = 0.86f, stiffness = 380f))
                    landedAt = landing.target
                    landing.finish()
                    chip.animateTo(0f, tween(80))
                } else {
                    landing?.finish()
                    chip.animateTo(0f, tween(240))
                }
                onGone()
            }
            CopyPhase.CANCELLED -> {
                launch { ring.animateTo(0f, tween(150)) }
                launch { plus.animateTo(0f, tween(180)) }
                chip.animateTo(0f, spring(dampingRatio = 0.85f, stiffness = 500f))
                onGone()
            }
            CopyPhase.HIDDEN -> Unit
        }
    }
    // The popup covers the whole window so the chip can fly anywhere without being clipped; it
    // doesn't take focus, and the finger that started the gesture stays with the page.
    val fullWindow = remember {
        object : PopupPositionProvider {
            override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize) = IntOffset.Zero
        }
    }
    Popup(popupPositionProvider = fullWindow, properties = PopupProperties(focusable = false, clippingEnabled = false)) {
        Box(Modifier.fillMaxSize().onSizeChanged { windowSize = it }) {
            val ready = chipSize != IntSize.Zero && windowSize != IntSize.Zero
            Surface(
                shape = RoundedCornerShape(15.dp),
                color = MaterialTheme.colorScheme.surface,
                modifier = Modifier
                    .onSizeChanged { chipSize = it }
                    .offset { chipOrigin().round() }
                    .graphicsLayer {
                        val t = chip.value
                        val f = fly.value
                        alpha = if (ready) t.coerceIn(0f, 1f) else 0f
                        shape = RoundedCornerShape(15.dp)
                        clip = true
                        val row = if (flying) landing?.target ?: landedAt else null
                        if (f > 0f && row != null) {
                            // Aim at the row where it is now; the list may still be sliding.
                            val origin = chipOrigin()
                            val left = row.left + ROW_VALUES_INSET.toPx() - 12.dp.toPx() * ROW_SCALE
                            val centerY = row.top + ROW_HEADER_HEIGHT.toPx() / 2
                            val flight = Offset(left - origin.x, centerY - (origin.y + chipSize.height / 2f))
                            // Fly into the new row, growing to its value size from the left edge.
                            val s = 1.04f + (ROW_SCALE - 1.04f) * f
                            scaleX = s
                            scaleY = s
                            transformOrigin = TransformOrigin(0f, 0.5f)
                            translationX = flight.x * f
                            translationY = flight.y * f
                            shadowElevation = 10.dp.toPx() * (1f - f)
                        } else {
                            val s = 0.92f + 0.12f * t
                            scaleX = s
                            scaleY = s
                            transformOrigin = TransformOrigin(0.5f, 1f)
                            shadowElevation = 10.dp.toPx()
                        }
                    },
            ) {
                SetSummaryText(listOf(set), unit, color = accent, maxLines = 1, fontSize = 17.sp,
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp))
            }
            Surface(
                shape = CircleShape,
                color = MaterialTheme.colorScheme.surface,
                shadowElevation = 10.dp,
                modifier = Modifier
                    .offset {
                        val origin = chipOrigin()
                        val gap = 8.dp.toPx()
                        IntOffset(
                            (origin.x + chipSize.width + gap).toInt(),
                            (origin.y + chipSize.height / 2f - 20.dp.toPx()).toInt(),
                        )
                    }
                    .size(40.dp)
                    .graphicsLayer {
                        val t = plus.value
                        alpha = if (ready) t.coerceIn(0f, 1f) else 0f
                        val s = 0.5f + 0.5f * t
                        scaleX = s
                        scaleY = s
                    },
            ) {
                Box(contentAlignment = Alignment.Center) {
                    Canvas(Modifier.size(40.dp)) {
                        val stroke = 3.dp.toPx()
                        val inset = stroke / 2 + 1.5.dp.toPx()
                        val arcSize = androidx.compose.ui.geometry.Size(size.width - inset * 2, size.height - inset * 2)
                        val topLeft = Offset(inset, inset)
                        drawArc(accent.copy(alpha = 0.14f), 0f, 360f, false, topLeft, arcSize, style = Stroke(stroke))
                        drawArc(accent, -90f, 360f * ring.value, false, topLeft, arcSize, style = Stroke(stroke, cap = StrokeCap.Round))
                    }
                    Icon(
                        if (phase == CopyPhase.DONE) FastIcons.Checkmark else FastIcons.Plus,
                        contentDescription = null,
                        tint = accent,
                        modifier = Modifier.size(18.dp),
                    )
                }
            }
        }
    }
}

private fun setSummaryPlain(set: SetMetrics, unit: WeightUnit): String {
    val reps = set.reps
    val weight = set.weightLb ?: 0.0
    return when {
        reps != null && weight > 0 -> "$reps at ${Math.round(unit.fromLb(weight) * 10) / 10.0} ${unit.symbol}"
        reps != null -> "$reps reps"
        else -> set.format(unit)
    }
}
