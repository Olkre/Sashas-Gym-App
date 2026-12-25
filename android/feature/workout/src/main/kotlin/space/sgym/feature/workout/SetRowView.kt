package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import kotlinx.coroutines.withTimeoutOrNull
import androidx.compose.animation.core.Animatable
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.TextButton
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import space.sgym.core.designsystem.recordTint
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.SetValueScrub
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.trimmed
import kotlin.math.roundToInt

/**
 * iOS `SetRowView`: "reps @ weight" value pills with Copy and Remove that open into the reps and
 * weight rulers. A suggested row is blue with Accept / Dismiss; edits stay in the draft.
 */
/**
 * iOS `SetRowView.recordBadge`: a small gold trophy beside a record set's values. It pops in when
 * the set becomes a record, and a tap replays the personal-record toast.
 */
@Composable
private fun RecordBadge(record: Boolean, onReplay: () -> Unit) {
    val haptics = LocalHapticFeedback.current
    // Records already standing when the row appears just show; new ones pop.
    val pop = remember { Animatable(if (record) 1f else 0f) }
    LaunchedEffect(record) {
        if (record) {
            if (pop.value < 1f) { pop.snapTo(0.3f); pop.animateTo(1f, spring(dampingRatio = 0.6f, stiffness = 300f)) }
        } else pop.snapTo(0f)
    }
    if (!record) return
    Box(
        Modifier
            .size(width = 44.dp, height = 44.dp)
            .clickable(onClickLabel = "Replay the personal record notification", role = Role.Button) {
                haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                onReplay()
            }
            .semantics { contentDescription = "New best!" },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            FastIcons.Trophy,
            contentDescription = null,
            tint = recordTint,
            modifier = Modifier
                .size(18.dp)
                .graphicsLayer {
                    scaleX = pop.value
                    scaleY = pop.value
                    alpha = pop.value.coerceIn(0f, 1f)
                },
        )
    }
}

@Composable
internal fun StrengthSetRow(
    number: Int,
    metrics: SetMetrics,
    unit: WeightUnit,
    note: String?,
    suggested: Boolean,
    expanded: Boolean,
    onToggle: () -> Unit,
    onSave: (SetMetrics) -> Unit,
    onPrimary: () -> Unit,
    onAccept: (SetMetrics) -> Unit = { onPrimary() },
    onSecondary: () -> Unit,
    onEditNote: (() -> Unit)?,
    modifier: Modifier = Modifier,
    onMoveUp: (() -> Unit)? = null,
    onMoveDown: (() -> Unit)? = null,
    record: Boolean = false,
    onReplayRecord: () -> Unit = {},
    reorder: SetReorder? = null,
    exerciseId: String? = null,
    smith: Boolean = false,
) {
    val valueColor = if (suggested) SUGGESTED_BLUE else RULER_ACCENT
    val weightStep = 0.5
    fun shownWeight(m: SetMetrics) = ((unit.fromLb(m.weightLb ?: 0.0) / weightStep).roundToInt() * weightStep)
    // Live ruler values; saved once a ruler settles.
    var reps by remember(metrics) { mutableStateOf((metrics.reps ?: 0).toDouble()) }
    var weight by remember(metrics, unit) { mutableStateOf(shownWeight(metrics)) }
    var showPlates by rememberSaveable(unit) { mutableStateOf(false) }
    val focusManager = LocalFocusManager.current
    var typing by remember { mutableStateOf<String?>(null) }
    var typedText by remember { mutableStateOf("") }
    fun save(newReps: Double = reps, newWeight: Double = weight) {
        val updated = metrics.copy(reps = newReps.roundToInt(), weightLb = (unit.toLb(newWeight) * 100).roundToInt() / 100.0)
        if (updated.reps != metrics.reps || shownWeight(updated) != shownWeight(metrics)) onSave(updated)
    }
    if (showPlates) {
        PlateEditor(weight, unit, exerciseId = exerciseId, smith = smith, onDismiss = { showPlates = false }) { total ->
            showPlates = false
            weight = total
            save(newWeight = total)
        }
    }
    val inner = 10.dp
    val outer = 24.dp
    val background = MaterialTheme.colorScheme.surface
    val repsMax = SetValueScrub.maximum(SetValueScrub.Kind.REPS)
    val weightMax = kotlin.math.floor(SetValueScrub.maximum(weightScrubKind(unit)) / weightStep) * weightStep
    // iOS: a typed value is edited in the number's own place, not in a dialog.
    fun commitTyped(field: String, value: Double?) {
        typing = null
        if (value == null) return
        if (field == "reps") { reps = value.roundToInt().toDouble().coerceIn(0.0, repsMax); save(newReps = reps) }
        else { weight = ((value / weightStep).roundToInt() * weightStep).coerceIn(0.0, weightMax); save(newWeight = weight) }
    }
    @Composable
    fun Pill(field: String) {
        TypeablePill(
            text = if (field == "reps") reps.roundToInt().toString() else weight.trimmed(),
            color = valueColor,
            editing = typing == field,
            decimals = field != "reps",
            label = if (field == "reps") "Reps" else "Weight in ${unit.symbol}",
            onStart = { typedText = if (field == "reps") reps.roundToInt().toString() else weight.trimmed(); typing = field },
            onTextChange = { typedText = it },
            onCommit = { commitTyped(field, it) },
        )
    }
    var menuOpen by remember { mutableStateOf(false) }
    var lifted by remember { mutableStateOf(false) }
    val liftScale by animateFloatAsState(if (lifted) 0.97f else 1f, spring(dampingRatio = 0.7f, stiffness = 600f), label = "lift")
    val rowHaptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    var rowHeight by remember { mutableStateOf(0) }
    // iOS revealEditor: an opened editor scrolls fully into view.
    val reveal = remember { BringIntoViewRequester() }
    LaunchedEffect(expanded) {
        if (expanded) { kotlinx.coroutines.delay(260); reveal.bringIntoView() }
    }
    val currentReorder by rememberUpdatedState(reorder)

    Column(
        modifier
            .fillMaxWidth()
            .bringIntoViewRequester(reveal)
            .onSizeChanged { rowHeight = it.height }
            .then(if (suggested) Modifier.border(1.5.dp, SUGGESTED_BLUE.copy(alpha = 0.45f), RoundedCornerShape(outer)) else Modifier)
            .animateContentSize(spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        val headerShape: Shape = if (expanded) RoundedCornerShape(outer, outer, inner, inner) else RoundedCornerShape(outer)
        Box {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 64.dp)
                .graphicsLayer { scaleX = liftScale; scaleY = liftScale }
                .clip(headerShape)
                .background(background)
                .combinedClickable(
                    onClickLabel = if (expanded) "Close set editor" else "Edit set",
                    onClick = onToggle,
                )
                .semantics {
                    if (!suggested) customActions = listOfNotNull(
                        CustomAccessibilityAction("Copy set") { onPrimary(); true },
                        onEditNote?.let { CustomAccessibilityAction(if (note.isNullOrBlank()) "Add note" else "Edit note") { it(); true } },
                        CustomAccessibilityAction("Remove set") { onSecondary(); true },
                        CustomAccessibilityAction("Type reps") { typing = "reps"; true },
                        CustomAccessibilityAction("Type weight") { typing = "weight"; true },
                        onMoveUp?.let { CustomAccessibilityAction("Move set up") { it(); true } },
                        onMoveDown?.let { CustomAccessibilityAction("Move set down") { it(); true } },
                    )
                }
                // Inside the tap handler so it sees the touch first. iOS SetRowView header: hold for Note / Copy / Remove; hold and drag to reorder.
                .then(if (suggested) Modifier else Modifier.pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = true)
                        val slop = viewConfiguration.touchSlop
                        val held = withTimeoutOrNull(viewConfiguration.longPressTimeoutMillis) {
                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id } ?: return@withTimeoutOrNull false
                                if (!change.pressed || change.isConsumed || (change.position - down.position).getDistance() > slop) return@withTimeoutOrNull false
                            }
                            @Suppress("UNREACHABLE_CODE") false
                        } == null
                        if (!held) return@awaitEachGesture
                        rowHaptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        lifted = true
                        var dy = 0f
                        var dragging = false
                        var cancelled = false
                        while (true) {
                            // Initial pass: the header's tap, the sheet and the list never see this gesture.
                            val event = awaitPointerEvent(PointerEventPass.Initial)
                            val change = event.changes.firstOrNull { it.id == down.id }
                            if (change == null) { cancelled = true; break }
                            if (!change.pressed) { change.consume(); break }
                            dy += change.positionChange().y
                            change.consume()
                            val drag = currentReorder
                            if (!dragging && drag != null && kotlin.math.abs(dy) > slop) {
                                dragging = true
                                lifted = false
                                drag.onStart(rowHeight + with(density) { 8.dp.toPx() })
                            }
                            if (dragging) drag?.onDrag(dy)
                        }
                        lifted = false
                        if (dragging) currentReorder?.onEnd(cancelled)
                        else if (!cancelled) menuOpen = true
                    }
                })
                .padding(start = 16.dp, end = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (suggested && !expanded) {
                Icon(FastIcons.StarFill, contentDescription = "Suggested", tint = SUGGESTED_BLUE, modifier = Modifier.size(22.dp))
            } else {
                Icon(
                    if (expanded) FastIcons.ChevronUp else FastIcons.ChevronDown,
                    contentDescription = null,
                    modifier = Modifier.size(26.dp),
                )
            }
            Box(Modifier.width(18.dp), contentAlignment = Alignment.Center) {
                if (reorder != null && !expanded && !suggested) {
                    Icon(FastIcons.Menu, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(12.dp))
                }
            }
            if (expanded) {
                // iOS: just "Set N"; order changes by holding and dragging a collapsed set.
                Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
                    Text("Set $number", fontSize = 18.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                }
            } else {
                Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
                    // Drag sideways on a value to change it (iOS SetValueScrubber); a tap still types.
                    ScrubbableValue(SetValueScrub.Kind.REPS, reps, valueColor, onChange = { reps = it }, onEnd = { save() }) {
                        Pill("reps")
                    }
                    Text(" @ ", fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    ScrubbableValue(weightScrubKind(unit), weight, valueColor, onChange = { weight = it }, onEnd = { save() }) {
                        Pill("weight")
                    }
                    Text(" ${unit.symbol}", fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    RecordBadge(record && !suggested, onReplayRecord)
                }
            }
            if (suggested) {
                IconButton(onClick = {
                    val typed = typedText.replace(',', '.').toDoubleOrNull()
                    val finalReps = if (typing == "reps" && typed != null) typed.roundToInt().toDouble().coerceIn(0.0, repsMax) else reps
                    val finalWeight = if (typing == "weight" && typed != null) ((typed / weightStep).roundToInt() * weightStep).coerceIn(0.0, weightMax) else weight
                    typing = null
                    onAccept(metrics.copy(reps = finalReps.roundToInt(), weightLb = (unit.toLb(finalWeight) * 100).roundToInt() / 100.0))
                }) { Icon(FastIcons.Checkmark, contentDescription = "Accept set $number", tint = SUGGESTED_BLUE) }
                IconButton(onClick = onSecondary) { Icon(FastIcons.Xmark, contentDescription = "Dismiss suggestion") }
            } else {
                IconButton(onClick = { menuOpen = true }) {
                    Icon(FastIcons.Ellipsis, contentDescription = "Actions for set $number")
                }
            }
        }
        DropdownMenu(
            expanded = menuOpen,
            onDismissRequest = { menuOpen = false },
            modifier = Modifier.align(Alignment.TopEnd),
            shape = RoundedCornerShape(18.dp),
        ) {
            if (onMoveUp != null) {
                DropdownMenuItem(
                    text = { Text("Move up") },
                    leadingIcon = { Icon(FastIcons.ArrowUp, contentDescription = null) },
                    onClick = { menuOpen = false; onMoveUp() },
                )
            }
            if (onMoveDown != null) {
                DropdownMenuItem(
                    text = { Text("Move down") },
                    leadingIcon = { Icon(FastIcons.ArrowDown, contentDescription = null) },
                    onClick = { menuOpen = false; onMoveDown() },
                )
            }
            if (onEditNote != null) {
                DropdownMenuItem(
                    text = { Text(if (note.isNullOrBlank()) "Add Note" else "Edit Note") },
                    leadingIcon = { Icon(FastIcons.Note, contentDescription = null) },
                    onClick = { menuOpen = false; onEditNote() },
                )
            }
            DropdownMenuItem(
                text = { Text("Copy Set") },
                leadingIcon = { Icon(FastIcons.Copy, contentDescription = null, modifier = Modifier.size(22.dp)) },
                onClick = { menuOpen = false; onPrimary() },
            )
            DropdownMenuItem(
                text = { Text("Remove Set", color = MaterialTheme.colorScheme.error) },
                leadingIcon = { Icon(FastIcons.Backspace, contentDescription = null, tint = MaterialTheme.colorScheme.error) },
                onClick = { menuOpen = false; onSecondary() },
            )
        }
        }
        AnimatedVisibility(
            visible = expanded,
            enter = expandVertically(spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)) + fadeIn(tween(120)),
            exit = shrinkVertically(spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)) + fadeOut(tween(90)),
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                RulerCard(RoundedCornerShape(inner), background) {
                    RulerTitle("reps") { Pill("reps") }
                    ValueRuler(
                        value = reps, min = 0.0, max = SetValueScrub.maximum(SetValueScrub.Kind.REPS), step = 1.0, labelEvery = 5, accent = valueColor, label = "Reps",
                        onValueChange = { reps = it },
                        onSettled = { reps = it; save(newReps = it) },
                    )
                }
                RulerCard(RoundedCornerShape(inner, inner, outer, outer), background) {
                    RulerTitle(unit.symbol, onPlates = {
                        focusManager.clearFocus()
                        showPlates = true
                    }) { Pill("weight") }
                    ValueRuler(
                        // iOS FitnessValueRulerView: 999 reps and 999 lb (453 kg), the scrubber's limits too.
                        value = weight, min = 0.0, max = weightMax, step = weightStep,
                        labelEvery = 10, accent = valueColor, label = "Weight in ${unit.symbol}",
                        onValueChange = { weight = it },
                        onSettled = { weight = it; save(newWeight = it) },
                    )
                }
            }
        }
        if (!note.isNullOrBlank() && onEditNote != null) {
            SetNotePill(note = note, onClick = onEditNote)
        }
    }

}

/**
 * A set value that types in place: a tap turns the pill into a field with the number keyboard,
 * Done or tapping away saves, and an empty field keeps the old value.
 */
@Composable
private fun TypeablePill(
    text: String,
    color: Color,
    editing: Boolean,
    decimals: Boolean,
    label: String,
    onStart: () -> Unit,
    onTextChange: (String) -> Unit,
    onCommit: (Double?) -> Unit,
) {
    if (!editing) {
        ValuePill(text, color, onStart)
        return
    }
    var field by remember { mutableStateOf(TextFieldValue(text, TextRange(0, text.length))) }
    val focus = remember { FocusRequester() }
    var focused by remember { mutableStateOf(false) }
    val committed = remember { mutableStateOf(false) }
    fun commit() {
        if (committed.value) return
        committed.value = true
        onCommit(field.text.replace(',', '.').toDoubleOrNull())
    }
    LaunchedEffect(Unit) { focus.requestFocus() }
    BasicTextField(
        value = field,
        onValueChange = { input ->
            field = input.copy(text = input.text.filter { it.isDigit() || (decimals && (it == '.' || it == ',')) }.take(6))
            onTextChange(field.text)
        },
        singleLine = true,
        textStyle = androidx.compose.ui.text.TextStyle(fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = color, textAlign = TextAlign.Center),
        cursorBrush = androidx.compose.ui.graphics.SolidColor(color),
        keyboardOptions = KeyboardOptions(keyboardType = if (decimals) KeyboardType.Decimal else KeyboardType.Number, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { commit() }),
        modifier = Modifier
            .focusRequester(focus)
            .onFocusChanged { state ->
                if (focused && !state.isFocused) commit()
                focused = state.isFocused
            }
            .semantics { contentDescription = label }
            .clip(RoundedCornerShape(12.dp))
            .background(color.copy(alpha = 0.12f))
            .border(1.5.dp, color.copy(alpha = 0.6f), RoundedCornerShape(12.dp))
            .padding(horizontal = 12.dp, vertical = 4.dp)
            .width(IntrinsicSize.Min)
            .widthIn(min = 24.dp),
    )
}

@Composable
private fun RulerCard(shape: Shape, color: Color, content: @Composable () -> Unit) {
    Column(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(color)
            .padding(top = 14.dp, bottom = 10.dp),
    ) { content() }
}

@Composable
private fun RulerTitle(unit: String, onPlates: (() -> Unit)? = null, pill: @Composable () -> Unit) {
    Row(Modifier.padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
        pill()
        Spacer(Modifier.width(8.dp))
        Text(unit, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (onPlates != null) {
            Spacer(Modifier.weight(1f))
            TextButton(onClick = onPlates) {
                Icon(FastIcons.Dumbbell, null, Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text("Plates")
            }
        }
    }
}

@Composable
internal fun ValuePill(text: String, color: Color, onClick: () -> Unit) {
    Text(
        text,
        fontSize = 20.sp,
        fontWeight = FontWeight.SemiBold,
        color = color,
        modifier = Modifier
            .clip(RoundedCornerShape(12.dp))
            .background(color.copy(alpha = 0.12f))
            .clickable(onClickLabel = "Type a value", onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 4.dp),
    )
}

/** Set rows open and close quickly, without bounce (default springs felt sluggish). */
internal const val ROW_STIFFNESS = 1400f
