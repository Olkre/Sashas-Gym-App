package space.sgym.feature.workout

import android.os.Build
import android.os.SystemClock
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseIn
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.core.EaseOut
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToLong
import kotlin.math.sign
import kotlin.math.tanh
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import space.sgym.core.model.SetValueScrub

// iOS SetValueScrubber constants.
/** A hold this long starts a scrub (`revealDelay`), and a nudge this long reveals the bubble. */
private const val HOLD_MILLIS = 300L
private const val HOLD_SLOP_DP = 8f
/** Quiet nudges: the bubble waits for this many steps, the delay above, or a lane change. */
private const val REVEAL_STEPS = 8
private val EDGE_ZONE = 44.dp
/** Steps per second when an edge hold starts; it speeds up the closer and longer it's held. */
private const val EDGE_RATE = 6.0
private const val DIM_OPACITY = 0.45f
private val BUBBLE_WIDTH = 256.dp
private val BUBBLE_HEIGHT = 112.dp
private val BUBBLE_CORNER = 28.dp
private val LANE_TAG_INSET = 32.dp

/** Live state of one pill's scrub, read by its overlay. */
@Stable
internal class ScrubState {
    var active by mutableStateOf(false)
    var revealed by mutableStateOf(false)
    var position by mutableFloatStateOf(0f)
    var value by mutableFloatStateOf(0f)
    var level by mutableIntStateOf(0)
    var levelCount by mutableIntStateOf(1)
    var firstLevel by mutableIntStateOf(0)
    var step by mutableFloatStateOf(1f)
    var kind by mutableStateOf(SetValueScrub.Kind.REPS)
    /** dp pushed past an end, for the rubber-band stretch. */
    var overshoot by mutableFloatStateOf(0f)
    /** −1 holding at the left screen edge, 1 at the right, 0 neither. */
    var edge by mutableIntStateOf(0)
    /** Window y where the scrub began and where the finger is now, px. */
    var originY by mutableFloatStateOf(0f)
    var fingerY by mutableFloatStateOf(0f)
    /** Bumped on every round or landmark value, with its emphasis, for the value pop. */
    var pops by mutableIntStateOf(0)
    var popEmphasis by mutableStateOf(SetValueScrub.Emphasis.TICK)
}

/**
 * iOS `SetValueScrubber`: drag sideways on a set's value pill to change it, or hold still on it.
 * A small nudge just changes the value; a longer drag, a hold, or a move into another step lane
 * dims the screen around the pill and grows a glass bubble out of it with the value over a
 * camera-style tape, plus a step tag beside the finger. Moving down picks bigger steps (up, finer
 * ones for weights). Holding near a screen edge keeps stepping, faster the closer and longer.
 * A vertical drag still scrolls the page and a plain tap still reaches the pill.
 *
 * [onChange] gets every new value while dragging; [onEnd] runs once the finger lifts.
 */
@Composable
internal fun ScrubbableValue(
    kind: SetValueScrub.Kind,
    value: Double,
    accent: Color,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    allowsHold: Boolean = true,
    pillCorner: Dp = 12.dp,
    onChange: (Double) -> Unit,
    onEnd: () -> Unit,
    content: @Composable () -> Unit,
) {
    val state = remember { ScrubState() }
    val haptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()
    val currentValue by rememberUpdatedState(value)
    val currentKind by rememberUpdatedState(kind)
    val change by rememberUpdatedState(onChange)
    val end by rememberUpdatedState(onEnd)
    var anchor by remember { mutableStateOf(IntRect.Zero) }
    var windowWidth by remember { mutableFloatStateOf(0f) }
    val topInset = WindowInsets.statusBars.getTop(density)
    // The pill stays put; only its tint deepens a little while held.
    val tint by animateFloatAsState(if (state.active) 0.06f else 0f, tween(200), label = "scrubTint")

    val gestures = modifier
        .onGloballyPositioned { coordinates ->
            val origin = coordinates.localToWindow(Offset.Zero)
            anchor = IntRect(IntOffset(origin.x.toInt(), origin.y.toInt()), coordinates.size)
            windowWidth = coordinates.findRootCoordinates().size.width.toFloat()
        }
        .drawWithContent {
            drawContent()
            if (tint > 0f) drawRoundRect(accent.copy(alpha = tint), cornerRadius = CornerRadius(pillCorner.toPx()))
        }
        .pointerInput(enabled, allowsHold) {
            if (!enabled) return@pointerInput
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                // Claim the touch so the set header behind the number doesn't also start its hold
                // (menu / reorder). The pill's own tap already saw the down first.
                down.consume()
                // A sideways drag starts a scrub; so does holding still. A vertical drag before
                // either is left to the page.
                val slop = viewConfiguration.touchSlop
                val holdSlop = HOLD_SLOP_DP * density.density
                var holdAllowed = allowsHold
                val holdDeadline = down.uptimeMillis + HOLD_MILLIS
                var startPosition = down.position
                var overSlop = 0f
                var held = false
                while (true) {
                    val wait = holdDeadline - SystemClock.uptimeMillis()
                    val event = if (holdAllowed && wait > 0) withTimeoutOrNull(wait) { awaitPointerEvent() } else if (holdAllowed) null else awaitPointerEvent()
                    if (event == null) {
                        held = true
                        break
                    }
                    val pointer = event.changes.firstOrNull { it.id == down.id } ?: return@awaitEachGesture
                    if (!pointer.pressed || pointer.isConsumed) return@awaitEachGesture
                    val total = pointer.position - down.position
                    if (total.getDistance() > holdSlop) holdAllowed = false
                    if (abs(total.x) > slop) {
                        pointer.consume()
                        overSlop = total.x - slop * sign(total.x)
                        startPosition = pointer.position
                        break
                    }
                    if (abs(total.y) > slop) return@awaitEachGesture
                }

                val scrub = SetValueScrub(currentKind, currentValue)
                val scrubStart = SystemClock.uptimeMillis()
                var stepsTaken = 0
                var lastTick = 0L
                var fingerX = anchor.left + startPosition.x
                fun publish() {
                    state.value = scrub.value.toFloat()
                    state.position = scrub.position.toFloat()
                    state.level = scrub.level
                    state.step = scrub.step.toFloat()
                    state.overshoot = scrub.overshoot
                }
                fun revealIfNeeded() {
                    if (state.revealed) return
                    if (stepsTaken >= REVEAL_STEPS || SystemClock.uptimeMillis() - scrubStart >= HOLD_MILLIS || scrub.level != 0) {
                        state.revealed = true
                    }
                }
                fun apply(moved: SetValueScrub.Change) {
                    val strongest = moved.steps.maxOfOrNull { it.emphasis }
                    if (strongest != null) {
                        val now = SystemClock.uptimeMillis()
                        when (strongest) {
                            SetValueScrub.Emphasis.LANDMARK -> haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                            SetValueScrub.Emphasis.ROUND -> haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            // Rapid ticks blur into a buzz; space them a little.
                            SetValueScrub.Emphasis.TICK -> if (now - lastTick > 30) haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                        }
                        lastTick = now
                        if (strongest > SetValueScrub.Emphasis.TICK) {
                            state.popEmphasis = strongest
                            state.pops++
                        }
                        change(moved.steps.last().value)
                    }
                    if (moved.hitLimit) haptics.performHapticFeedback(HapticFeedbackType.Reject)
                    stepsTaken += moved.steps.size
                    revealIfNeeded()
                }

                state.kind = currentKind
                state.firstLevel = scrub.firstLevel
                state.levelCount = scrub.levels.count()
                state.originY = anchor.top + startPosition.y
                state.fingerY = state.originY
                state.edge = 0
                state.revealed = held
                state.active = true
                publish()
                haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)

                // Frames while scrubbing: the reveal delay and the edge repeat.
                val ticker: Job = scope.launch {
                    var edgeSince = 0L
                    var carry = 0.0
                    var stalled = false
                    var lastFrame = 0L
                    val zone = EDGE_ZONE.toPx()
                    while (isActive && state.active) {
                        val frame = withFrameMillis { it }
                        val dt = if (lastFrame == 0L) 0.0 else (frame - lastFrame) / 1000.0
                        lastFrame = frame
                        revealIfNeeded()
                        val fromLeft = fingerX
                        val fromRight = windowWidth - fingerX
                        val direction = when {
                            windowWidth <= 0f -> 0
                            fromLeft < zone -> -1
                            fromRight < zone -> 1
                            else -> 0
                        }
                        if (direction == 0) {
                            edgeSince = 0L
                            carry = 0.0
                            stalled = false
                            state.edge = 0
                            continue
                        }
                        if (edgeSince == 0L) edgeSince = frame
                        val heldFor = (frame - edgeSince) / 1000.0
                        if (heldFor <= 0.25) continue
                        state.edge = direction
                        val closeness = 1.0 - max(0f, min(fromLeft, fromRight)) / zone
                        val rate = EDGE_RATE * (0.5 + closeness) * min(3.0, 1 + (heldFor - 0.25) / 0.8)
                        carry += rate * dt
                        while (carry >= 1) {
                            carry -= 1
                            val moved = scrub.repeatStep(up = direction > 0)
                            if (moved.hitLimit) {
                                if (!stalled) haptics.performHapticFeedback(HapticFeedbackType.Reject)
                                stalled = true
                                carry = 0.0
                                break
                            }
                            stalled = false
                            apply(moved)
                            publish()
                        }
                    }
                }

                fun move(dxPx: Float, localX: Float, localY: Float) {
                    fingerX = anchor.left + localX
                    state.fingerY = anchor.top + localY
                    val depth = (state.fingerY - state.originY) / density.density
                    val levelBefore = scrub.level
                    if (scrub.setDepth(depth)) {
                        haptics.performHapticFeedback(
                            if (scrub.level > levelBefore) HapticFeedbackType.ContextClick else HapticFeedbackType.SegmentFrequentTick,
                        )
                    }
                    apply(scrub.drag(dxPx / density.density))
                    publish()
                }
                move(overSlop, startPosition.x, startPosition.y)
                // Own every move until the finger lifts, straight-down ones included (they pick
                // the step size), on the Initial pass so the sheet never starts a dismiss drag,
                // the pager never pages and the pill's tap never fires.
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val pointer = event.changes.firstOrNull { it.id == down.id } ?: break
                    val moved = pointer.positionChange()
                    pointer.consume()
                    if (!pointer.pressed) break
                    move(moved.x, pointer.position.x, pointer.position.y)
                }
                ticker.cancel()
                state.active = false
                state.edge = 0
                haptics.performHapticFeedback(HapticFeedbackType.GestureEnd)
                end()
            }
        }
    Box(gestures) {
        content()
        ScrubOverlay(state, accent, anchor, pillCorner, topInset)
    }
}

/** The dim, step lanes and bubble, in one full-window popup so nothing clips them. */
@Composable
private fun ScrubOverlay(state: ScrubState, accent: Color, anchor: IntRect, pillCorner: Dp, topInset: Int) {
    val showing = state.active && state.revealed
    var mounted by remember { mutableStateOf(false) }
    val fade = remember { Animatable(0f) }
    val grow = remember { Animatable(0f) }
    val appearAlpha = remember { Animatable(0f) }
    val focus = remember { Animatable(0f) }
    val ruler = remember { Animatable(0f) }
    val exit = remember { Animatable(0f) }
    LaunchedEffect(showing) {
        if (showing) {
            exit.snapTo(0f)
            grow.snapTo(0f)
            appearAlpha.snapTo(0f)
            focus.snapTo(0f)
            ruler.snapTo(0f)
            mounted = true
            launch { fade.animateTo(1f, tween(250, easing = EaseOut)) }
            launch { appearAlpha.animateTo(1f, tween(160, easing = EaseOut)) }
            launch { focus.animateTo(1f, tween(300, delayMillis = 30, easing = EaseOut)) }
            // The tape opens out from the middle as the bubble grows in.
            launch { ruler.animateTo(1f, spring(dampingRatio = 0.78f, stiffness = 224f)) }
            // Grows out of the pill on a spring (0.42 s, bounce 0.32).
            grow.animateTo(1f, spring(dampingRatio = 0.68f, stiffness = 224f))
        } else if (mounted) {
            launch { fade.animateTo(0f, tween(220, easing = EaseIn)) }
            // Shrinks back into the pill, softening as it goes.
            exit.animateTo(1f, tween(260, easing = EaseIn))
            mounted = false
        }
    }
    if (!mounted) return

    val fullWindow = remember {
        object : PopupPositionProvider {
            override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize) = IntOffset.Zero
        }
    }
    Popup(popupPositionProvider = fullWindow, properties = PopupProperties(focusable = false, clippingEnabled = false)) {
        var window by remember { mutableStateOf(IntSize.Zero) }
        Box(Modifier.fillMaxSize().onSizeChanged { window = it }) {
            ScrubDim(anchor, pillCorner, fade.value)
            if (state.levelCount > 1) ScrubLanes(state, accent, fade.value)
            if (window != IntSize.Zero) {
                ScrubBubble(state, accent, anchor, window, topInset, grow.value, appearAlpha.value, focus.value, ruler.value, exit.value)
            }
        }
    }
}

/** Black over the rest of the screen, with a rounded cut-out that follows the pill. */
@Composable
private fun ScrubDim(anchor: IntRect, pillCorner: Dp, alpha: Float) {
    Canvas(Modifier.fillMaxSize()) {
        val inset = 2.dp.toPx()
        val hole = RoundRect(
            Rect(anchor.left - inset, anchor.top - inset, anchor.right + inset, anchor.bottom + inset),
            CornerRadius(pillCorner.toPx() + inset),
        )
        val path = Path().apply {
            fillType = PathFillType.EvenOdd
            addRect(Rect(Offset.Zero, size))
            addRoundRect(hole)
        }
        drawPath(path, Color.Black.copy(alpha = DIM_OPACITY * alpha))
    }
}

/** A glass tag beside the finger with the current step, and a small tick where each other lane begins. */
@Composable
private fun ScrubLanes(state: ScrubState, accent: Color, alpha: Float) {
    val density = LocalDensity.current
    val ink = MaterialTheme.colorScheme.onSurface
    Box(Modifier.fillMaxSize().graphicsLayer { this.alpha = alpha }) {
        Canvas(Modifier.fillMaxSize()) {
            val x = max(4.dp.toPx(), LANE_TAG_INSET.toPx() - 14.dp.toPx())
            for (level in state.firstLevel until state.firstLevel + state.levelCount) {
                if (level == 0) continue
                val y = state.originY + SetValueScrub.offset(level) * density.density
                drawRoundRect(ink.copy(alpha = 0.25f), Offset(x, y - 1.dp.toPx()), Size(8.dp.toPx(), 2.dp.toPx()), CornerRadius(1.dp.toPx()))
            }
        }
        val label = SetValueScrub.laneLabel(state.step.toDouble(), state.kind)
        Box(
            Modifier
                .offset { IntOffset(LANE_TAG_INSET.roundToPx(), (state.fingerY - 16.dp.toPx()).toInt()) }
                .height(32.dp)
                .glass(CircleShape)
                .padding(horizontal = 12.dp),
            contentAlignment = Alignment.Center,
        ) {
            Crossfade(label, animationSpec = tween(180), label = "lane") { text ->
                Text(text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = accent)
            }
        }
    }
}

/** The floating glass bubble above the pill: the live value with its unit over the tape. */
@Composable
private fun ScrubBubble(
    state: ScrubState,
    accent: Color,
    anchor: IntRect,
    window: IntSize,
    topInset: Int,
    grow: Float,
    appearAlpha: Float,
    focus: Float,
    rulerOpen: Float,
    exit: Float,
) {
    val density = LocalDensity.current
    val width = with(density) { BUBBLE_WIDTH.toPx() }
    val height = with(density) { BUBBLE_HEIGHT.toPx() }
    val margin = with(density) { 12.dp.toPx() }
    // Prefer above the pill so the finger does not cover the value; near the top, clamp into the
    // safe area instead of flipping under the finger.
    val x = (anchor.center.x - width / 2).coerceIn(margin, max(margin, window.width - width - margin))
    val y = max(anchor.top - height - with(density) { 14.dp.toPx() }, topInset + with(density) { 4.dp.toPx() })
    val toPill = Offset(anchor.center.x - (x + width / 2), anchor.center.y - (y + height / 2))

    val pop = remember { Animatable(1f) }
    LaunchedEffect(state.pops) {
        if (state.pops == 0) return@LaunchedEffect
        pop.snapTo(if (state.popEmphasis == SetValueScrub.Emphasis.LANDMARK) 1.16f else 1.07f)
        pop.animateTo(1f, spring(dampingRatio = 0.55f, stiffness = 247f))
    }
    val leftGlow = remember { Animatable(0f) }
    val rightGlow = remember { Animatable(0f) }
    LaunchedEffect(state.edge) {
        for ((glow, on) in listOf(leftGlow to (state.edge < 0), rightGlow to (state.edge > 0))) {
            launch {
                if (on) glow.animateTo(1f, tween(280, easing = EaseInOut)) else glow.animateTo(0f, tween(220, easing = EaseOut))
            }
        }
    }
    val exitAlpha = 1f - ((exit * 260f - 40f) / 200f).coerceIn(0f, 1f)
    Box(
        Modifier
            .offset { IntOffset(x.toInt(), y.toInt()) }
            .size(BUBBLE_WIDTH, BUBBLE_HEIGHT)
            .graphicsLayer {
                val scale = if (exit > 0f) 1f - 0.65f * exit else 0.3f + 0.7f * grow
                scaleX = scale
                scaleY = scale
                translationX = if (exit > 0f) toPill.x * 0.8f * exit else toPill.x * 0.85f * (1f - grow)
                translationY = if (exit > 0f) toPill.y * 0.8f * exit else toPill.y * 0.85f * (1f - grow)
                alpha = appearAlpha * exitAlpha
            }
            .glass(RoundedCornerShape(BUBBLE_CORNER)),
    ) {
        // Past an end the content stretches a little that way, like a rubber band.
        val stretch = with(density) { 10.dp.toPx() } * tanh(state.overshoot / 60f)
        Box(
            Modifier
                .fillMaxSize()
                .graphicsLayer {
                    translationX = stretch
                    translationY = 4.dp.toPx() * (1f - focus)
                }
                .then(if (Build.VERSION.SDK_INT >= 31) Modifier.blur((8f * (1f - focus)).dp) else Modifier),
        ) {
            val (text, unit) = SetValueScrub.display(state.value.toDouble(), state.kind)
            Row(
                verticalAlignment = Alignment.Bottom,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 12.dp)
                    .graphicsLayer {
                        scaleX = pop.value
                        scaleY = pop.value
                    },
            ) {
                Text(text, fontSize = 36.sp, lineHeight = 40.sp, fontWeight = FontWeight.Bold, color = accent)
                Text(
                    unit,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(start = 4.dp, bottom = 6.dp),
                )
            }
            ScrubTape(
                state = state,
                accent = accent,
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(start = 12.dp, end = 12.dp, bottom = 12.dp)
                    .width(BUBBLE_WIDTH - 24.dp)
                    .height(36.dp)
                    .graphicsLayer {
                        alpha = rulerOpen.coerceIn(0f, 1f)
                        scaleX = 0.3f + 0.7f * rulerOpen
                    },
            )
        }
        // A glow on the side where holding at the screen edge keeps stepping.
        Canvas(Modifier.fillMaxSize()) {
            val glowWidth = 64.dp.toPx()
            for ((amount, left) in listOf(leftGlow.value to true, rightGlow.value to false)) {
                if (amount <= 0.01f) continue
                val w = glowWidth * (0.2f + 0.8f * amount)
                val startX = if (left) 0f else size.width - w
                drawRect(
                    Brush.horizontalGradient(
                        if (left) listOf(accent.copy(alpha = 0.32f), Color.Transparent) else listOf(Color.Transparent, accent.copy(alpha = 0.32f)),
                        startX = startX,
                        endX = startX + w,
                    ),
                    topLeft = Offset(startX, 0f),
                    size = Size(w, size.height),
                    alpha = amount,
                )
            }
        }
    }
}

/** Untinted "glass": a translucent surface with a hairline edge and a soft shadow. */
@Composable
private fun Modifier.glass(shape: androidx.compose.ui.graphics.Shape): Modifier {
    val fill = MaterialTheme.colorScheme.surface.copy(alpha = 0.92f)
    val edge = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.08f)
    return this
        .shadow(12.dp, shape, clip = false)
        .background(fill, shape)
        .border(0.5.dp, edge, shape)
        .clip(shape)
}

/**
 * The bubble's tape, after the iPhone Camera Control zoom strip: one tick per step at a fixed
 * spacing, laid out from the current value, whose tick is the accent one. Each tick the value
 * passes lights up tall, then fades. Changing the step zooms around the current tick.
 */
@Composable
private fun ScrubTape(state: ScrubState, accent: Color, modifier: Modifier) {
    val ink = MaterialTheme.colorScheme.onSurface
    var step by remember { mutableFloatStateOf(state.step) }
    var from by remember { mutableStateOf<Float?>(null) }
    val mix = remember { Animatable(1f) }
    val passed = remember { mutableStateMapOf<Long, Long>() }
    var now by remember { mutableLongStateOf(SystemClock.uptimeMillis()) }
    var value by remember { mutableFloatStateOf(state.value) }
    var position by remember { mutableFloatStateOf(state.position) }

    fun key(v: Double): Long = (v * 1000).roundToLong()

    LaunchedEffect(Unit) {
        while (true) withFrameMillis { now = SystemClock.uptimeMillis() }
    }
    LaunchedEffect(Unit) {
        snapshotFlow { state.step }.collect { next ->
            if (next == step) return@collect
            val old = step
            step = next
            passed.clear()
            // Start from wherever the last zoom had got to.
            from = if (mix.value < 0.5f) (from ?: old) else old
            mix.snapTo(0f)
            // A critically damped spring over ~0.34 s, like SwiftUI's `.smooth`.
            launch {
                mix.animateTo(1f, spring(dampingRatio = 1f, stiffness = ((2 * PI / 0.34) * (2 * PI / 0.34)).toFloat()))
                from = null
            }
        }
    }
    LaunchedEffect(Unit) {
        snapshotFlow { state.value to state.position }.collect { (nextValue, nextPosition) ->
            val old = position.toDouble()
            value = nextValue
            position = nextPosition
            val s = step.toDouble()
            if (s <= 0) return@collect
            val low = min(old, nextPosition.toDouble())
            val high = max(old, nextPosition.toDouble())
            var tick = nextValue + ceil((low - nextValue) / s) * s
            val stamp = SystemClock.uptimeMillis()
            var count = 0
            while (tick <= high + 1e-9 && count < 400) {
                passed[key(tick)] = stamp
                tick += s
                count++
            }
        }
    }

    Canvas(
        modifier.graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen },
    ) {
        val s = step.toDouble()
        if (s <= 0) return@Canvas
        val f = (from ?: step).toDouble()
        val t = mix.value.coerceIn(0f, 1f).toDouble()
        val spacing = 12.dp.toPx()
        val center = size.width / 2
        val baseline = size.height - 2.dp.toPx()
        // Points per unit of value, eased in log space so the zoom feels even.
        val oldScale = spacing / f
        val newScale = spacing / s
        val scale = exp(ln(oldScale) + (ln(newScale) - ln(oldScale)) * t)
        val shift = ((position - value) / step) * spacing
        val minimum = SetValueScrub.minimum(state.kind)
        val maximum = SetValueScrub.maximum(state.kind)
        fun multiple(v: Double, of: Double): Boolean {
            val ratio = v / of
            return abs(ratio - Math.rint(ratio)) < 1e-6
        }
        fun grid(gs: Double): Map<Long, Pair<Float, Boolean>> {
            val result = HashMap<Long, Pair<Float, Boolean>>()
            val reach = min(300, ((center + abs(shift)) / (gs * scale)).toInt() + 2)
            for (index in -reach..reach) {
                val tick = value + index * gs
                if (tick < minimum - 1e-6 || tick > maximum + 1e-6) continue
                val major = multiple(tick, gs * 10)
                result[key(tick)] = (if (major) 16f else 12f) to (major || multiple(tick, gs * 5))
            }
            return result
        }
        val before = if (f == s) emptyMap() else grid(f)
        val after = grid(s)
        data class Tick(val rest: Float, val strong: Boolean, val alpha: Float)
        val ticks = HashMap<Long, Tick>()
        for ((k, tick) in after) {
            val old = before[k]
            ticks[k] = if (old != null) {
                Tick(old.first + (tick.first - old.first) * t.toFloat(), tick.second || old.second, 1f)
            } else {
                Tick(tick.first, tick.second, t.toFloat())
            }
        }
        for ((k, tick) in before) {
            if (after[k] == null) ticks[k] = Tick(tick.first, tick.second, ((1 - t) * (1 - t)).toFloat())
        }
        val current = key(value.toDouble())
        for ((k, tick) in ticks) {
            if (tick.alpha <= 0.01f) continue
            val x = center + ((k / 1000.0 - value) * scale).toFloat() - shift
            if (x < -4 || x > size.width + 4) continue
            val isCurrent = k == current
            val lit = if (isCurrent) 1f else wake(passed[k], now)
            val h = (tick.rest + (20f - tick.rest) * lit).dp.toPx()
            val w = (if (isCurrent) 2.4f else 2f).dp.toPx()
            val color = if (isCurrent) accent else {
                val base = if (tick.strong) 0.55f else 0.22f
                ink.copy(alpha = (base + (0.9f - base) * lit) * tick.alpha)
            }
            drawRoundRect(color, Offset(x - w / 2, baseline - h), Size(w, h), CornerRadius(w / 2))
        }
        // Fade both ends of the tape.
        drawRect(
            Brush.horizontalGradient(
                0f to Color.Transparent, 0.3f to Color.Black, 0.7f to Color.Black, 1f to Color.Transparent,
            ),
            blendMode = BlendMode.DstIn,
        )
    }
}

/** How lit a passed tick still is: held for 0.1 s, then fading over 0.5 s. */
private fun wake(time: Long?, now: Long): Float {
    if (time == null) return 0f
    val age = (now - time) / 1000f - 0.1f
    if (age <= 0) return 1f
    val fade = 1f - age / 0.5f
    return if (fade > 0) fade * fade else 0f
}

/** The scrub kind for a weight pill in the user's unit. */
internal fun weightScrubKind(unit: space.sgym.core.model.WeightUnit) =
    if (unit == space.sgym.core.model.WeightUnit.KG) SetValueScrub.Kind.KILOGRAMS else SetValueScrub.Kind.POUNDS
