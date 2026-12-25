package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.WeightUnit
import kotlin.math.roundToInt

/**
 * One exercise of the live workout (iOS `SessionExerciseCell`): icon, name and logged sets,
 * with an arrow button. Tapping opens its sheet; swiping left reveals a trash pill, and a long
 * swipe past the delete point removes it straight away (with Undo).
 */
@Composable
internal fun SessionExerciseCard(
    exercise: DraftExercise,
    unit: WeightUnit,
    revealed: Boolean,
    onRevealChange: (Boolean) -> Unit,
    onOpen: () -> Unit,
    onRemove: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val revealPx = with(density) { 86.dp.toPx() }
    val offset = remember { Animatable(0f) }
    var width by remember { mutableStateOf(1f) }
    var armed by remember { mutableStateOf(false) }
    val threshold = maxOf(revealPx + with(density) { 60.dp.toPx() }, width * 0.55f)

    LaunchedEffect(revealed) {
        if (!revealed && offset.value != 0f) offset.animateTo(0f, spring(dampingRatio = 0.85f, stiffness = 400f))
    }

    val logged = exercise.sets.filter { it.metrics.hasWork }
    val summary = if (logged.isEmpty()) "No sets yet" else logged.joinToString(", ") { setSummary(it.metrics, unit) }
    val progress = (-offset.value / revealPx).coerceIn(0f, 1f)
    val trashWidth by animateDpAsState(
        if (armed) with(density) { (-offset.value - 10.dp.toPx()).toDp() }.coerceAtLeast(76.dp) else 76.dp,
        spring(dampingRatio = 0.8f, stiffness = 700f),
        label = "trash",
    )

    Box(
        modifier
            .fillMaxWidth()
            .padding(horizontal = PAGE_GUTTER, vertical = 3.dp),
    ) {
        Surface(
            onClick = onRemove,
            shape = CircleShape,
            color = MaterialTheme.colorScheme.error,
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .width(trashWidth)
                .height(52.dp)
                .graphicsLayer {
                    alpha = progress
                    val scale = 0.6f + 0.4f * progress
                    scaleX = scale
                    scaleY = scale
                },
        ) {
            Box(contentAlignment = Alignment.Center) {
                Icon(FastIcons.Trash, contentDescription = "Remove", tint = Color.White, modifier = Modifier.size(20.dp))
            }
        }
        Surface(
            onClick = { if (offset.value < 0f) onRevealChange(false) else onOpen() },
            shape = RoundedCornerShape(22.dp),
            color = MaterialTheme.colorScheme.surface,
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 70.dp)
                .offset { IntOffset(offset.value.roundToInt(), 0) }
                .semantics {
                    contentDescription = "${exercise.name}, $summary"
                    customActions = listOf(CustomAccessibilityAction("Remove ${exercise.name}") { onRemove(); true })
                }
                .pointerInput(Unit) {
                    width = size.width.toFloat()
                    val tracker = VelocityTracker()
                    var start = 0f
                    detectHorizontalDragGestures(
                        onDragStart = {
                            start = offset.value
                            tracker.resetTracking()
                        },
                        onHorizontalDrag = { change, amount ->
                            change.consume()
                            tracker.addPosition(change.uptimeMillis, change.position)
                            start += amount
                            // Follow the finger left; resist dragging right of rest.
                            val value = if (start > 0) start * 0.2f else start
                            scope.launch { offset.snapTo(value) }
                            val nowArmed = -value >= threshold
                            if (nowArmed != armed) {
                                armed = nowArmed
                                haptics.performHapticFeedback(HapticFeedbackType.GestureThresholdActivate)
                            }
                        },
                        onDragEnd = {
                            val velocity = tracker.calculateVelocity().x
                            if (armed && velocity < 300f) {
                                armed = false
                                onRemove()
                                return@detectHorizontalDragGestures
                            }
                            armed = false
                            val reveal = velocity < -300f || (velocity < 300f && offset.value < -revealPx / 2)
                            scope.launch { offset.animateTo(if (reveal) -revealPx else 0f, spring(dampingRatio = 0.85f, stiffness = 400f)) }
                            onRevealChange(reveal)
                        },
                        onDragCancel = {
                            armed = false
                            scope.launch { offset.animateTo(0f) }
                        },
                    )
                },
        ) {
            Row(
                Modifier.padding(start = 18.dp, end = 14.dp, top = 12.dp, bottom = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                ExerciseBadge(exercise.name, exercise.icon, type = exercise.type.wire, size = 30.dp, showsBackground = false)
                Spacer(Modifier.width(18.dp))
                Column(Modifier.weight(1f)) {
                    Text(exercise.name, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    if (logged.isEmpty()) {
                        Text(summary, fontSize = 15.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    } else {
                        space.sgym.core.designsystem.SetSummaryText(logged.map { it.metrics }, unit, fontSize = 15.sp)
                    }
                }
                Spacer(Modifier.width(8.dp))
                Surface(
                    onClick = onOpen,
                    shape = CircleShape,
                    color = Color(0xFF1D8CF8).copy(alpha = 0.16f),
                    modifier = Modifier.size(width = 64.dp, height = 40.dp),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            FastIcons.ArrowRight,
                            contentDescription = "Open ${exercise.name}",
                            tint = Color(0xFF1D8CF8),
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            }
        }
    }
}
