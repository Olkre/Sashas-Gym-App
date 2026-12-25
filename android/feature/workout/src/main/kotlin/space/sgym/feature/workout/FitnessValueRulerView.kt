package space.sgym.feature.workout

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * Fast Gym's weight / reps ruler (iOS `FitnessValueRulerView`): ticks slide under a fixed
 * center marker, with a label every [labelEvery] ticks. Drag or fling it; it snaps to a tick,
 * ticks with a light haptic on each step, and reports [onSettled] once it comes to rest.
 * Ticks left of the marker are dark, ticks to its right are faint.
 */
@Composable
internal fun ValueRuler(
    value: Double,
    min: Double,
    max: Double,
    step: Double,
    labelEvery: Int,
    accent: Color,
    label: String,
    onValueChange: (Double) -> Unit,
    onSettled: (Double) -> Unit,
    modifier: Modifier = Modifier,
) {
    val density = LocalDensity.current
    val spacing = with(density) { 14.dp.toPx() }
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val maxIndex = ((max - min) / step).roundToInt().toFloat()
    fun indexOf(v: Double) = ((v - min) / step).toFloat().coerceIn(0f, maxIndex)
    fun valueOf(index: Int) = min + index * step

    val position = remember { Animatable(indexOf(value)) }
    var interacting by remember { mutableStateOf(false) }
    val currentOnChange by rememberUpdatedState(onValueChange)
    val currentOnSettled by rememberUpdatedState(onSettled)

    // Follow outside changes (typed values, store refreshes) while the ruler is idle.
    LaunchedEffect(value) {
        if (!interacting && position.targetValue.roundToInt() != indexOf(value).roundToInt()) {
            position.snapTo(indexOf(value))
        }
    }
    // Live value and a haptic tick per step.
    LaunchedEffect(Unit) {
        snapshotFlow { position.value.roundToInt() }
            .distinctUntilChanged()
            .collect { index ->
                if (interacting) {
                    haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                    currentOnChange(valueOf(index))
                }
            }
    }

    val measurer = rememberTextMeasurer()
    val onSurface = MaterialTheme.colorScheme.onSurface
    val labelStyle = TextStyle(
        fontFamily = space.sgym.core.designsystem.InternFontFamily,
        fontSize = 15.sp,
        fontWeight = FontWeight.SemiBold,
        fontFeatureSettings = space.sgym.core.designsystem.TabularNumbers,
    )

    Canvas(
        modifier
            .fillMaxWidth()
            .height(78.dp)
            .semantics {
                contentDescription = label
                stateDescription = valueOf(position.value.roundToInt()).let { if (it % 1.0 == 0.0) it.toInt().toString() else it.toString() }
                setProgress { target ->
                    val index = indexOf(target.toDouble()).roundToInt()
                    scope.launch { position.snapTo(index.toFloat()) }
                    currentOnChange(valueOf(index))
                    currentOnSettled(valueOf(index))
                    true
                }
            }
            .pointerInput(maxIndex, spacing) {
                val tracker = VelocityTracker()
                detectHorizontalDragGestures(
                    onDragStart = {
                        interacting = true
                        tracker.resetTracking()
                        scope.launch { position.stop() }
                    },
                    onHorizontalDrag = { change, amount ->
                        change.consume()
                        tracker.addPosition(change.uptimeMillis, change.position)
                        scope.launch { position.snapTo((position.value - amount / spacing).coerceIn(0f, maxIndex)) }
                    },
                    onDragEnd = {
                        val velocity = -tracker.calculateVelocity().x / spacing
                        scope.launch {
                            position.updateBounds(0f, maxIndex)
                            position.animateDecay(velocity, exponentialDecay(frictionMultiplier = 2.2f))
                            position.animateTo(position.value.roundToInt().toFloat(), spring(stiffness = 600f))
                            interacting = false
                            val settled = valueOf(position.value.roundToInt())
                            currentOnChange(settled)
                            currentOnSettled(settled)
                        }
                    },
                    onDragCancel = {
                        scope.launch {
                            position.animateTo(position.value.roundToInt().toFloat())
                            interacting = false
                            currentOnSettled(valueOf(position.value.roundToInt()))
                        }
                    },
                )
            }
            // Soft fade at both ends, like the iOS ruler.
            .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen },
    ) {
        val center = size.width / 2
        val pos = position.value
        val half = center / spacing + 1
        val baseline = size.height - 14.dp.toPx()
        for (index in floor(pos - half).toInt()..ceil(pos + half).toInt()) {
            if (index < 0 || index > maxIndex) continue
            val x = center + (index - pos) * spacing
            val major = index % labelEvery == 0
            val tickHeight = if (major) 30.dp.toPx() else 20.dp.toPx()
            val passed = index <= pos + 0.01f
            val color = if (passed) onSurface else onSurface.copy(alpha = 0.25f)
            drawLine(
                color = color,
                start = Offset(x, baseline - tickHeight),
                end = Offset(x, baseline),
                strokeWidth = if (major) 2.6.dp.toPx() else 2.dp.toPx(),
                cap = StrokeCap.Round,
            )
            if (major) {
                val v = valueOf(index)
                val text = if (v % 1.0 == 0.0) v.toInt().toString() else v.toString()
                // The label over the marker stays visible, in the accent color, like iOS.
                val selected = kotlin.math.abs(index - pos) < 0.5f
                val layout = measurer.measure(text, labelStyle.copy(color = if (selected) accent else color))
                drawText(layout, topLeft = Offset(x - layout.size.width / 2f, baseline - tickHeight - layout.size.height - 2.dp.toPx()))
            }
        }
        // Center marker and its little triangle.
        drawLine(accent, Offset(center, baseline - 26.dp.toPx()), Offset(center, baseline), 3.dp.toPx(), StrokeCap.Round)
        val tri = Path().apply {
            moveTo(center, baseline + 3.dp.toPx())
            lineTo(center - 6.dp.toPx(), baseline + 12.dp.toPx())
            lineTo(center + 6.dp.toPx(), baseline + 12.dp.toPx())
            close()
        }
        drawPath(tri, accent)
        val fade = 28.dp.toPx() / size.width
        drawRect(
            Brush.horizontalGradient(
                0f to Color.Transparent, fade to Color.Black, 1f - fade to Color.Black, 1f to Color.Transparent,
            ),
            blendMode = BlendMode.DstIn,
        )
    }
}
