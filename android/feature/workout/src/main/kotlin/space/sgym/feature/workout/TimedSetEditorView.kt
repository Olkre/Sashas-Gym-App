package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlin.math.roundToInt
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.SetValueScrub

/** A timed set's editor values: time in seconds, plus effort / quality (%) or distance (mi). */
internal data class TimedValues(val seconds: Int, val load: Double, val hasLoad: Boolean)

internal fun SetMetrics.timedValues(): TimedValues = when (kind) {
    // Planned holds have no quality, so they start at 100%.
    MetricsKind.HOLDS -> TimedValues(durationSeconds ?: 0, quality?.takeIf { it > 0 } ?: 100.0, true)
    MetricsKind.CARDIO -> TimedValues(((durationMinutes ?: 0.0) * 60).roundToInt(), distanceMiles ?: 0.0, (distanceMiles ?: 0.0) > 0)
    else -> TimedValues(((durationMinutes ?: 0.0) * 60).roundToInt(), effort ?: 0.0, (effort ?: 0.0) > 0)
}

internal fun TimedValues.toMetrics(kind: MetricsKind): SetMetrics {
    val load = load.takeIf { hasLoad && it > 0 }
    return when (kind) {
        MetricsKind.HOLDS -> SetMetrics(kind, durationSeconds = seconds, quality = load)
        MetricsKind.CARDIO -> SetMetrics(kind, durationMinutes = (seconds / 60.0 * 1000).roundToInt() / 1000.0, distanceMiles = load?.let { (it * 100).roundToInt() / 100.0 })
        else -> SetMetrics(kind, durationMinutes = (seconds / 60.0 * 1000).roundToInt() / 1000.0, effort = load?.roundToInt()?.toDouble())
    }
}

private fun loadTitle(kind: MetricsKind) = when (kind) {
    MetricsKind.HOLDS -> "Quality"
    MetricsKind.CARDIO -> "Distance"
    else -> "Effort"
}

private fun loadText(kind: MetricsKind, values: TimedValues): String = when {
    !values.hasLoad -> "—"
    kind == MetricsKind.CARDIO -> SetValueScrub.display(values.load, SetValueScrub.Kind.MILES).let { "${it.first} ${it.second}" }
    else -> "${values.load.roundToInt()}%"
}

private fun timeText(kind: MetricsKind, seconds: Int): String =
    SetValueScrub.display(seconds.toDouble(), if (kind == MetricsKind.HOLDS) SetValueScrub.Kind.SECONDS else SetValueScrub.Kind.MINUTES)
        .let { "${it.first} ${it.second}" }

/**
 * iOS `TimedSetEditorView`, for holds, cardio and activities: a Time card with a stopwatch and an
 * intensity card (Quality, Effort or Distance) whose pills both scrub sideways like a lift's reps
 * and weight. A suggested set (from last time or the plan) shows in the suggestion blue with a
 * note, Accept and Dismiss; an ordinary set has Duplicate, Add and Delete.
 */
@Composable
internal fun TimedSetRow(
    number: Int,
    kind: MetricsKind,
    metrics: SetMetrics,
    note: String?,
    /** "Planned" or "Suggested from last time"; null for a logged set. */
    suggestionNote: String?,
    onCommit: (SetMetrics) -> Unit,
    onDuplicate: () -> Unit,
    onAdd: () -> Unit,
    onRemove: () -> Unit,
    onEditNote: (() -> Unit)?,
    modifier: Modifier = Modifier,
    onAccept: (SetMetrics) -> Unit = onCommit,
) {
    val suggested = suggestionNote != null
    val accent = if (suggested) SUGGESTED_BLUE else RULER_ACCENT
    val haptics = LocalHapticFeedback.current
    val initial = remember(metrics) { metrics.timedValues() }
    var seconds by remember(initial) { mutableIntStateOf(initial.seconds) }
    var load by remember(initial) { mutableDoubleStateOf(initial.load) }
    var hasLoad by remember(initial) { mutableStateOf(initial.hasLoad) }
    var loadOpen by remember { mutableStateOf(false) }
    var typingTime by remember { mutableStateOf(false) }
    var timerStart by remember { mutableStateOf<Long?>(null) }
    val background = MaterialTheme.colorScheme.surface

    fun current() = TimedValues(seconds, load, hasLoad)
    fun commit() {
        if (current() != initial) onCommit(current().toMetrics(kind))
    }

    // The stopwatch counts the set's time up from where it was; tapping Time stops and saves it.
    LaunchedEffect(timerStart) {
        val start = timerStart ?: return@LaunchedEffect
        val base = seconds
        while (true) {
            seconds = base + ((System.currentTimeMillis() - start) / 1000).toInt()
            delay(250)
        }
    }
    fun stopTimer(save: Boolean = true) {
        if (timerStart == null) return
        timerStart = null
        haptics.performHapticFeedback(HapticFeedbackType.Confirm)
        if (save) commit()
    }

    Column(
        modifier
            .fillMaxWidth()
            .then(if (suggested) Modifier.border(1.5.dp, SUGGESTED_BLUE.copy(alpha = 0.45f), RoundedCornerShape(24.dp)) else Modifier)
            .animateContentSize(spring(dampingRatio = 1f, stiffness = 1400f)),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (suggestionNote != null) {
            Row(Modifier.padding(start = 16.dp, top = 10.dp, bottom = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(FastIcons.StarFill, contentDescription = null, tint = SUGGESTED_BLUE, modifier = Modifier.size(14.dp))
                Spacer(Modifier.width(4.dp))
                Text(suggestionNote, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = SUGGESTED_BLUE)
            }
        }
        TimedCard(
            title = "Time",
            shape = RoundedCornerShape(24.dp, 24.dp, 10.dp, 10.dp),
            background = background,
            onClick = { if (timerStart != null) stopTimer() else typingTime = true },
            clickLabel = if (timerStart != null) "Stop timer" else "Type a time",
            leading = {
                if (timerStart == null) {
                    Surface(
                        onClick = {
                            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                            timerStart = System.currentTimeMillis()
                        },
                        shape = CircleShape,
                        color = accent,
                        modifier = Modifier.size(30.dp),
                    ) {
                        Icon(FastIcons.PlayFill, contentDescription = "Start timer", tint = Color.White, modifier = Modifier.padding(5.dp))
                    }
                }
            },
        ) {
            ScrubbableValue(
                if (kind == MetricsKind.HOLDS) SetValueScrub.Kind.SECONDS else SetValueScrub.Kind.MINUTES,
                seconds.toDouble(),
                accent,
                enabled = timerStart == null,
                onChange = { seconds = it.roundToInt() },
                onEnd = ::commit,
            ) {
                TimedPill(timeText(kind, seconds), accent, running = timerStart != null) {
                    if (timerStart != null) stopTimer() else typingTime = true
                }
            }
        }
        TimedCard(
            title = loadTitle(kind),
            shape = RoundedCornerShape(10.dp, 10.dp, 24.dp, 24.dp),
            background = background,
            onClick = { loadOpen = !loadOpen },
            clickLabel = if (loadOpen) "Close ${loadTitle(kind)}" else "Edit ${loadTitle(kind)}",
        ) {
            ScrubbableValue(
                if (kind == MetricsKind.CARDIO) SetValueScrub.Kind.MILES else SetValueScrub.Kind.PERCENT,
                load,
                accent,
                onChange = { load = it; hasLoad = true },
                onEnd = ::commit,
            ) {
                TimedPill(loadText(kind, current()), accent) { loadOpen = !loadOpen }
            }
        }
        AnimatedVisibility(
            visible = loadOpen,
            enter = expandVertically(spring(dampingRatio = 1f, stiffness = 1400f)) + fadeIn(tween(120)),
            exit = shrinkVertically(spring(dampingRatio = 1f, stiffness = 1400f)) + fadeOut(tween(90)),
        ) {
            Slider(
                value = load.toFloat(),
                onValueChange = { load = if (kind == MetricsKind.CARDIO) (it * 10).roundToInt() / 10.0 else it.roundToInt().toDouble(); hasLoad = true },
                onValueChangeFinished = ::commit,
                valueRange = 0f..(if (kind == MetricsKind.CARDIO) 26.2f else 100f),
                colors = SliderDefaults.colors(thumbColor = accent, activeTrackColor = accent),
                modifier = Modifier.padding(horizontal = 16.dp),
            )
        }
        Row(Modifier.fillMaxWidth().padding(top = 2.dp), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
            if (onEditNote != null) {
                IconButton(onClick = onEditNote) {
                    Icon(
                        painterResource(if (note.isNullOrBlank()) DesignR.drawable.ic_chat_bubble_outline else DesignR.drawable.ic_chat_bubble_filled),
                        contentDescription = if (note.isNullOrBlank()) "Add note to set $number" else "Edit note for set $number",
                        modifier = Modifier.size(20.dp),
                    )
                }
            }
            if (suggested) {
                IconButton(onClick = { stopTimer(save = false); haptics.performHapticFeedback(HapticFeedbackType.Confirm); onAccept(current().toMetrics(kind)) }) {
                    Icon(FastIcons.Checkmark, contentDescription = "Accept suggested set", tint = SUGGESTED_BLUE)
                }
                IconButton(onClick = { stopTimer(save = false); onRemove() }) {
                    Icon(FastIcons.Xmark, contentDescription = "Dismiss suggested set")
                }
            } else {
                IconButton(onClick = { stopTimer(); onDuplicate() }) {
                    Icon(FastIcons.Copy, contentDescription = "Duplicate set $number", modifier = Modifier.size(22.dp))
                }
                IconButton(onClick = { stopTimer(); onAdd() }) { Icon(FastIcons.Plus, contentDescription = "Add set") }
                IconButton(onClick = { stopTimer(save = false); onRemove() }) { Icon(FastIcons.Xmark, contentDescription = "Remove set $number") }
            }
        }
        if (!note.isNullOrBlank() && onEditNote != null) SetNotePill(note = note, onClick = onEditNote)
    }

    if (typingTime) {
        TimeEntryDialog(
            kind = kind,
            seconds = seconds,
            onDismiss = { typingTime = false },
            onSave = { typingTime = false; seconds = it; commit() },
        )
    }
}

@Composable
private fun TimedCard(
    title: String,
    shape: Shape,
    background: Color,
    onClick: () -> Unit,
    clickLabel: String,
    leading: @Composable () -> Unit = {},
    value: @Composable () -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clip(shape)
            .background(background)
            .clickable(onClickLabel = clickLabel, onClick = onClick)
            .padding(start = 16.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        leading()
        Spacer(Modifier.width(8.dp))
        value()
    }
}

@Composable
private fun TimedPill(text: String, color: Color, running: Boolean = false, onClick: () -> Unit) {
    Text(
        text,
        fontSize = 20.sp,
        fontWeight = FontWeight.SemiBold,
        color = if (running) Color.White else color,
        modifier = Modifier
            .clip(RoundedCornerShape(12.dp))
            .background(if (running) color else color.copy(alpha = 0.12f))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp),
    )
}

/** Minutes and seconds, or seconds alone for a hold. */
@Composable
private fun TimeEntryDialog(kind: MetricsKind, seconds: Int, onDismiss: () -> Unit, onSave: (Int) -> Unit) {
    var minutes by remember { mutableStateOf((seconds / 60).toString()) }
    var secs by remember { mutableStateOf((seconds % 60).toString()) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Time") },
        text = {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(
                    value = minutes, onValueChange = { minutes = it.filter(Char::isDigit).take(4) },
                    label = { Text("min") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f),
                )
                OutlinedTextField(
                    value = secs, onValueChange = { secs = it.filter(Char::isDigit).take(2) },
                    label = { Text("s") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f),
                )
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val total = (minutes.toIntOrNull() ?: 0) * 60 + (secs.toIntOrNull() ?: 0).coerceIn(0, 59)
                onSave(total.coerceIn(0, 86_399))
            }) { Text("Done") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}
