package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.ui.zIndex
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.key
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.chart.ExerciseHistoryChart
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.DraftSet
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.SetSuggestion
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.trimmed
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * One exercise page, iOS `ExerciseLogViewController`: icon tile and name, set rows (strength
 * sets open into weight and reps rulers), the suggested next set, Add set, Previously, then
 * Edit and Remove.
 */
@Composable
internal fun ExerciseLogPage(
    exercise: DraftExercise,
    progress: ExerciseProgress?,
    unit: WeightUnit,
    onLogSet: (SetMetrics) -> String,
    onUpdateSet: (String, SetMetrics) -> Unit,
    onCopySet: (String) -> Unit,
    onRemoveSet: (String) -> Unit,
    onUpdateNote: (String, String?) -> Unit,
    onEdit: () -> Unit,
    onRemove: () -> Unit,
    showExerciseActions: Boolean = true,
    /** Imported plan targets still to do, first one next; null when no plan was imported. */
    planned: List<SetMetrics>? = null,
    onConsumePlanned: () -> Unit = {},
    onReorderSets: (List<String>) -> Unit = {},
    onResolveLiveSuggestion: (suggestionId: String, SetMetrics?) -> Unit = { _, _ -> },
    onSuggestionAccepted: (source: String, kind: MetricsKind, edited: Boolean) -> Unit = { _, _, _ -> },
    recordSetIds: Set<String> = emptySet(),
    onReplayRecord: (String) -> Unit = {},
    showHeader: Boolean = true,
) {
    val kind = exercise.type.metricsKind
    val haptics = LocalHapticFeedback.current
    var expandedId by rememberSaveable(exercise.exerciseId) { mutableStateOf<String?>(null) }
    var suggestionsEnabled by rememberSaveable(exercise.exerciseId) { mutableStateOf(true) }
    var confirmRemove by remember { mutableStateOf(false) }
    var noteTarget by remember { mutableStateOf<DraftSet?>(null) }
    val plan = remember(progress?.history, exercise.previous) { SetSuggestion.plan(progress?.history, exercise.previous, kind) }
    // iOS: planned targets come first until done; "Suggest sets" switches back to history-based ones.
    var contextualRequested by rememberSaveable(exercise.exerciseId) { mutableStateOf(false) }
    val usingPlan = planned != null && !contextualRequested
    val suggestion = when {
        !suggestionsEnabled -> null
        usingPlan -> planned!!.firstOrNull()?.takeIf { it.kind == kind }
        else -> SetSuggestion.next(plan, exercise.sets.size, kind)
    }
    fun consumeIfPlanned() {
        if (usingPlan && !planned.isNullOrEmpty()) onConsumePlanned()
    }
    val showsRestore = (!suggestionsEnabled && (plan.isNotEmpty() || usingPlan)) ||
        (usingPlan && planned.isNullOrEmpty() && plan.isNotEmpty())
    // The draft row keeps the user's ruler edits until the suggestion itself changes.
    var draftValues by remember(exercise.exerciseId, suggestion, exercise.sets.size, planned?.size) { mutableStateOf(suggestion) }
    val listState = rememberLazyListState()
    // iOS set reordering: hold a logged set's header and drag. The list previews the new order
    // and saves it once, on release.
    var dragId by remember { mutableStateOf<String?>(null) }
    var dragStartIndex by remember { mutableStateOf(0) }
    var dragDy by remember { mutableFloatStateOf(0f) }
    var dragStep by remember { mutableFloatStateOf(1f) }
    var preview by remember { mutableStateOf<List<String>?>(null) }
    val orderedSets = preview?.mapNotNull { id -> exercise.sets.firstOrNull { it.clientSetId == id } }
        ?.takeIf { it.size == exercise.sets.size } ?: exercise.sets

    fun addSet() {
        haptics.performHapticFeedback(HapticFeedbackType.Confirm)
        val values = SetSuggestion.forNewSet(draftValues, exercise.sets.map { it.metrics }, exercise.previous, kind)
        expandedId = onLogSet(values)
        if (draftValues != null) {
            onSuggestionAccepted(if (usingPlan) "planned" else "history", kind, false)
            consumeIfPlanned()
        }
    }

    // A set copied from "Previously" flies into its new row (iOS morphCopyChip).
    val currentSetIds by rememberUpdatedState(exercise.sets.map { it.clientSetId }.toSet())
    val landing = remember { space.sgym.core.designsystem.CopyLanding { currentSetIds } }
    CompositionLocalProvider(space.sgym.core.designsystem.LocalCopyLanding provides landing) {
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize().imePadding(),
        contentPadding = PaddingValues(start = 15.dp, end = 15.dp, top = 20.dp, bottom = 96.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (showHeader) item(key = "header") {
            ExerciseHeader(exercise)
            Spacer(Modifier.height(19.dp))
        }
        if (kind == MetricsKind.STRENGTH) {
            itemsIndexed(orderedSets, key = { _, set -> set.clientSetId }) { index, set ->
                val dragging = dragId == set.clientSetId
                fun move(by: Int) {
                    val ids = exercise.sets.map { it.clientSetId }.toMutableList()
                    val from = ids.indexOf(set.clientSetId)
                    val to = (from + by).coerceIn(0, ids.lastIndex)
                    if (from < 0 || to == from) return
                    ids.add(to, ids.removeAt(from))
                    onReorderSets(ids)
                }
                StrengthSetRow(
                    number = index + 1,
                    metrics = set.metrics,
                    unit = unit,
                    note = set.notes,
                    suggested = false,
                    record = set.clientSetId in recordSetIds,
                    onReplayRecord = { onReplayRecord(set.clientSetId) },
                    expanded = expandedId == set.clientSetId,
                    onToggle = { expandedId = if (expandedId == set.clientSetId) null else set.clientSetId },
                    onSave = { onUpdateSet(set.clientSetId, it) },
                    // iOS duplicate: a light tap, and the copy lands at the end.
                    onPrimary = { haptics.performHapticFeedback(HapticFeedbackType.SegmentTick); onCopySet(set.clientSetId) },
                    onSecondary = {
                        // iOS remove: a warning buzz as the row fades away.
                        haptics.performHapticFeedback(HapticFeedbackType.Reject)
                        if (expandedId == set.clientSetId) expandedId = null
                        onRemoveSet(set.clientSetId)
                    },
                    onEditNote = { noteTarget = set },
                    exerciseId = exercise.exerciseId,
                    smith = exercise.type == space.sgym.core.model.ExerciseType.SMITH,
                    onMoveUp = if (showExerciseActions && index > 0) { { move(-1) } } else null,
                    onMoveDown = if (showExerciseActions && index < exercise.sets.lastIndex) { { move(1) } } else null,
                    reorder = if (showExerciseActions && exercise.sets.size > 1 && expandedId == null) SetReorder(
                        onStart = { step ->
                            dragId = set.clientSetId
                            dragStartIndex = exercise.sets.indexOfFirst { it.clientSetId == set.clientSetId }
                            dragStep = step
                            dragDy = 0f
                            preview = exercise.sets.map { it.clientSetId }
                        },
                        onDrag = { dy ->
                            dragDy = dy
                            val ids = exercise.sets.map { it.clientSetId }.toMutableList()
                            val target = (dragStartIndex + kotlin.math.round(dy / dragStep).toInt()).coerceIn(0, ids.lastIndex)
                            ids.add(target, ids.removeAt(dragStartIndex))
                            if (ids != preview) {
                                haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                                preview = ids
                            }
                        },
                        onEnd = { cancelled ->
                            val order = preview
                            if (!cancelled && order != null && order != exercise.sets.map { it.clientSetId }) onReorderSets(order)
                            dragId = null
                            preview = null
                            dragDy = 0f
                        },
                    ) else null,
                    modifier = Modifier
                        .then(
                            if (dragging) Modifier.zIndex(1f)
                            else Modifier.animateItem(placementSpec = spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)),
                        )
                        .onGloballyPositioned { landing.arrive(set.clientSetId, it.boundsInWindow()) }
                        .graphicsLayer {
                            alpha = if (landing.isArriving(set.clientSetId)) 0f else 1f
                            if (dragging) {
                                // Follow the finger, relative to the slot the preview put this row in.
                                translationY = dragDy - (index - dragStartIndex) * dragStep
                                scaleX = 1.03f
                                scaleY = 1.03f
                                shadowElevation = 12.dp.toPx()
                                shape = RoundedCornerShape(24.dp)
                                clip = false
                            }
                        },
                )
            }
            if (showExerciseActions) {
                itemsIndexed(exercise.liveSetSuggestions, key = { _, item -> "live-${item.id}" }) { offset, live ->
                    val liveKey = "live-${live.id}"
                    var liveDraft by remember(live.id, live.metrics) { mutableStateOf(live.metrics) }
                    StrengthSetRow(
                        number = exercise.sets.size + offset + 1,
                        metrics = liveDraft,
                        unit = unit,
                        note = live.source?.let { "Suggested ($it)" } ?: "Coach suggestion",
                        suggested = true,
                        expanded = expandedId == liveKey,
                        onToggle = { expandedId = if (expandedId == liveKey) null else liveKey },
                        onSave = { liveDraft = it },
                        onPrimary = {},
                        onAccept = { values ->
                            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                            onResolveLiveSuggestion(live.id, values)
                        },
                        onSecondary = { onResolveLiveSuggestion(live.id, null) },
                        onEditNote = null,
                        exerciseId = exercise.exerciseId,
                        smith = exercise.type == space.sgym.core.model.ExerciseType.SMITH,
                        modifier = Modifier.animateItem(placementSpec = spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)),
                    )
                }
            }
            val draft = draftValues
            if (draft != null) {
                item(key = "draft-${exercise.sets.size}") {
                    StrengthSetRow(
                        number = exercise.sets.size + 1,
                        metrics = draft,
                        unit = unit,
                        note = null,
                        suggested = true,
                        expanded = expandedId == "draft",
                        onToggle = { expandedId = if (expandedId == "draft") null else "draft" },
                        onSave = { draftValues = it },
                        onPrimary = {},
                        onAccept = { values ->
                            val edited = values != suggestion
                            // iOS: a success tap for the suggestion as offered; an edited one already gave feedback.
                            if (!edited) haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                            val keepsEditorOpen = expandedId == "draft"
                            val newId = onLogSet(values)
                            onSuggestionAccepted(if (usingPlan) "planned" else "history", kind, edited)
                            consumeIfPlanned()
                            // iOS acceptDraft(keepsEditorOpen:): an open editor stays open, now on the logged set.
                            if (keepsEditorOpen) expandedId = newId
                        },
                        // Dismissing a planned target skips to the next one; otherwise suggestions turn off.
                        onSecondary = {
                            haptics.performHapticFeedback(HapticFeedbackType.SegmentFrequentTick)
                            if (usingPlan) { if (expandedId == "draft") expandedId = null; consumeIfPlanned() } else suggestionsEnabled = false
                        },
                        onEditNote = null,
                        exerciseId = exercise.exerciseId,
                        smith = exercise.type == space.sgym.core.model.ExerciseType.SMITH,
                        modifier = Modifier.animateItem(placementSpec = spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)),
                    )
                }
            }
        } else {
            // iOS TimedSetEditorView: Time and Effort / Quality / Distance pills that scrub sideways.
            itemsIndexed(exercise.sets, key = { _, set -> set.clientSetId }) { index, set ->
                TimedSetRow(
                    number = index + 1,
                    kind = kind,
                    metrics = set.metrics,
                    note = set.notes,
                    suggestionNote = null,
                    onCommit = { onUpdateSet(set.clientSetId, it) },
                    onDuplicate = { haptics.performHapticFeedback(HapticFeedbackType.Confirm); onCopySet(set.clientSetId) },
                    onAdd = ::addSet,
                    onRemove = { onRemoveSet(set.clientSetId) },
                    onEditNote = { noteTarget = set },
                    modifier = Modifier.animateItem(placementSpec = spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)),
                )
            }
            val draft = draftValues
            if (draft != null) {
                item(key = "timed-draft-${exercise.sets.size}") {
                    TimedSetRow(
                        number = exercise.sets.size + 1,
                        kind = kind,
                        metrics = draft,
                        note = null,
                        suggestionNote = if (usingPlan) "Planned" else "Suggested from last time",
                        onCommit = { draftValues = it },
                        onAccept = { edited ->
                            onLogSet(edited)
                            onSuggestionAccepted(if (usingPlan) "planned" else "history", kind, edited != suggestion)
                            consumeIfPlanned()
                        },
                        onDuplicate = {},
                        onAdd = {},
                        // Dismissing a planned target skips to the next one; otherwise suggestions turn off.
                        onRemove = { if (usingPlan) consumeIfPlanned() else suggestionsEnabled = false },
                        onEditNote = null,
                        modifier = Modifier.animateItem(placementSpec = spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS)),
                    )
                }
            }
        }
        item(key = "add") {
            Column(Modifier.animateItem(placementSpec = spring(dampingRatio = 1f, stiffness = ROW_STIFFNESS))) {
                AddSetButton(onClick = ::addSet)
                if (showsRestore) {
                    TextButton(onClick = {
                        contextualRequested = true
                        suggestionsEnabled = true
                    }) {
                        Icon(FastIcons.StarFill, contentDescription = null, modifier = Modifier.size(16.dp), tint = SUGGESTED_BLUE)
                        Spacer(Modifier.width(6.dp))
                        Text("Suggest sets", color = SUGGESTED_BLUE, fontWeight = FontWeight.SemiBold)
                    }
                }
                Spacer(Modifier.height(19.dp))
            }
        }
        item(key = "previously") {
            PreviouslySection(
                exercise = exercise,
                progress = progress,
                unit = unit,
                onQuickAdd = { metrics ->
                    haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                    onLogSet(metrics)
                },
            )
        }
        if (showExerciseActions) item(key = "actions") {
            Column(Modifier.padding(top = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                PillButton("Edit Exercise Properties", FastIcons.Pencil, Color(0xFF1D8CF8), onEdit)
                PillButton("Remove Exercise", FastIcons.Trash, MaterialTheme.colorScheme.error) { confirmRemove = true }
            }
        }
    }
    }

    if (confirmRemove) {
        AlertDialog(
            onDismissRequest = { confirmRemove = false },
            title = { Text("Remove exercise?") },
            text = {
                Text(
                    if (exercise.sets.none { it.metrics.hasWork }) "Remove this exercise from the current workout?"
                    else "Remove this exercise and its logged sets from the current workout?",
                )
            },
            confirmButton = {
                TextButton(onClick = { confirmRemove = false; onRemove() }) {
                    Text("Remove Exercise", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmRemove = false }) { Text("Cancel") } },
        )
    }
    noteTarget?.let { target ->
        SetNoteDialog(
            title = "Set ${exercise.sets.indexOfFirst { it.clientSetId == target.clientSetId } + 1} note",
            subtitle = exercise.name,
            initialNote = target.notes,
            onDismiss = { noteTarget = null },
            onSave = { onUpdateNote(target.clientSetId, it); noteTarget = null },
        )
    }
}

@Composable
private fun ExerciseHeader(exercise: DraftExercise) {
    val tint = SUGGESTED_BLUE
    Column {
        Box(
            Modifier
                .size(92.dp)
                .background(tint.copy(alpha = 0.28f), RoundedCornerShape(27.dp)),
            contentAlignment = Alignment.Center,
        ) {
            ExerciseBadge(exercise.name, exercise.icon, type = exercise.type.wire, size = 60.dp, showsBackground = false, tint = tint)
        }
        Spacer(Modifier.height(18.dp))
        Text(
            exercise.name,
            fontSize = 28.sp,
            lineHeight = 33.sp,
            fontWeight = FontWeight.Bold,
            // Leave room for the timer and close button on the first line.
            modifier = Modifier.padding(end = 8.dp),
        )
    }
}

/** iOS `RulerAddSetButton`: a wide glass row that adds a set and opens it. */
@Composable
private fun AddSetButton(onClick: () -> Unit) {
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(24.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.6f),
        border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f)),
        modifier = Modifier.fillMaxWidth().height(64.dp),
    ) {
        Row(Modifier.padding(start = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(40.dp), contentAlignment = Alignment.Center) {
                Icon(FastIcons.Plus, contentDescription = null)
            }
            Spacer(Modifier.width(8.dp))
            Text("Add set", fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun PillButton(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, color: Color, onClick: () -> Unit) {
    Surface(
        onClick = onClick,
        shape = CircleShape,
        color = color.copy(alpha = 0.12f),
        modifier = Modifier.fillMaxWidth().heightIn(min = 60.dp),
    ) {
        Row(Modifier.padding(horizontal = 20.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, contentDescription = null, tint = color, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
            Text(title, color = color, fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
        }
    }
}

/** iOS "Previously": the history chart and earlier sessions of this exercise. */
@Composable
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
private fun PreviouslySection(
    exercise: DraftExercise,
    progress: ExerciseProgress?,
    unit: WeightUnit,
    onQuickAdd: (SetMetrics) -> Unit = {},
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        ExerciseHistoryChart(
            exerciseType = exercise.type,
            progress = progress,
            currentSets = exercise.sets,
            unit = unit,
            workoutStyle = true,
            onCopySet = onQuickAdd,
            // The page pads 15 dp; the bars run under it to the screen edges, as on iOS.
            bleed = 15.dp,
        )
        val entries = progress?.history.orEmpty().sortedByDescending { it.date }.take(12)
        if (progress != null && entries.isEmpty()) {
            Text(
                "No earlier sessions yet.",
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 6.dp),
            )
        }
        val formatter = remember { DateTimeFormatter.ofPattern("MMM d") }
        entries.forEach { entry ->
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(20.dp))
                    .background(MaterialTheme.colorScheme.surface)
                    .padding(horizontal = 18.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    entry.date.atZone(ZoneId.systemDefault()).format(formatter),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    fontSize = 14.sp,
                    modifier = Modifier.width(64.dp),
                )
                FlowRow(Modifier.weight(1f)) {
                    entry.sets.forEachIndexed { index, set ->
                        if (index > 0) Text(", ", color = MaterialTheme.colorScheme.onSurfaceVariant)
                        // Hold a set, then slide right to log it (iOS copy previous); a tap does nothing.
                        space.sgym.core.designsystem.HoldToCopySet(
                            set = set,
                            unit = unit,
                            accent = RULER_ACCENT,
                            enabled = set.hasWork,
                            onCopy = onQuickAdd,
                        ) { lifted ->
                            space.sgym.core.designsystem.SetSummaryText(
                                listOf(set), unit,
                                modifier = Modifier.graphicsLayer { alpha = if (lifted) 0.15f else 1f },
                                maxLines = 1,
                                fontSize = 15.sp,
                            )
                        }
                    }
                }
                Text(
                    space.sgym.core.model.SessionCatalog.recencyLabel(entry.date.toEpochMilli()).let { if (it == "today") it else "$it ago" },
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    fontSize = 14.sp,
                )
            }
        }
    }
}

/** "8 @ 135 lb", "8 reps", or the kind's own label; shared with the session cards. */
internal fun setSummary(metrics: SetMetrics, unit: WeightUnit): String = when {
    metrics.kind == MetricsKind.STRENGTH && (metrics.weightLb ?: 0.0) > 0 ->
        "${metrics.reps ?: 0} @ ${(Math.round(unit.fromLb(metrics.weightLb ?: 0.0) * 10) / 10.0).trimmed()} ${unit.symbol}"
    metrics.kind == MetricsKind.STRENGTH -> "${metrics.reps ?: 0} reps"
    else -> metrics.format(unit)
}
