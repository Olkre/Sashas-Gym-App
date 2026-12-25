package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import space.sgym.core.data.PartnerParticipant
import space.sgym.core.data.WorkoutPartner
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.runtime.key
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.PersonalRecordToastHost
import space.sgym.core.designsystem.RecordToast
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WeightUnit

/** Ruler orange from Fast Gym's `fitnessRulerAccent`. */
internal val RULER_ACCENT = Color(0xFFC05A0E)

internal val SUGGESTED_BLUE = Color(0xFF0A84FF)

/**
 * The live workout's exercise sheet, ported from Fast Gym iOS `ExercisePagerViewController`:
 * a full-height sheet paging sideways through the workout's exercises, with the break timer
 * and a close button floating top-right and page dots at the bottom. Scrolling a page never
 * closes it; the X, Back, or removing the last exercise does.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ExerciseSheet(
    partnerViewModel: PartnerWorkoutViewModel,
    startExerciseId: String,
    exercises: List<DraftExercise>,
    openedFromGroup: Boolean,
    missingOwn: Boolean,
    onAddToWorkout: (() -> Unit)?,
    progress: Map<String, ExerciseProgress>,
    unit: WeightUnit,
    restRemaining: Long?,
    onStartBreak: () -> Unit,
    onStopBreak: () -> Unit,
    onPageChange: (String) -> Unit,
    onClose: () -> Unit,
    onLogSet: (exerciseId: String, SetMetrics) -> String,
    onUpdateSet: (exerciseId: String, setId: String, SetMetrics) -> Unit,
    onCopySet: (exerciseId: String, setId: String) -> Unit,
    onRemoveSet: (exerciseId: String, setId: String) -> Unit,
    onUpdateNote: (exerciseId: String, setId: String, String?) -> Unit,
    onEditExercise: (String) -> Unit,
    onRemoveExercise: (String) -> Unit,
    plannedTargets: Map<String, List<SetMetrics>> = emptyMap(),
    onConsumePlanned: (String) -> Unit = {},
    onReorderSets: (exerciseId: String, orderedClientSetIds: List<String>) -> Unit = { _, _ -> },
    onResolveLiveSuggestion: (exerciseId: String, suggestionId: String, SetMetrics?) -> Unit = { _, _, _ -> },
    onSuggestionAccepted: (source: String, kind: MetricsKind, edited: Boolean) -> Unit = { _, _, _ -> },
    recordSetIds: Set<String> = emptySet(),
    onReplayRecord: (setId: String) -> Unit = {},
    recordToast: RecordToast? = null,
    onRecordToastDismissed: () -> Unit = {},
) {
    val partnerState by partnerViewModel.state.collectAsStateWithLifecycle()
    val partnerBusy by partnerViewModel.busy.collectAsStateWithLifecycle()
    val partnerError by partnerViewModel.error.collectAsStateWithLifecycle()
    val clientKeys by partnerViewModel.clientKeys.collectAsStateWithLifecycle()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    fun close() {
        scope.launch { sheetState.hide() }.invokeOnCompletion { onClose() }
    }
    if (exercises.isEmpty()) {
        LaunchedEffect(Unit) { onClose() }
        return
    }
    val initial = exercises.indexOfFirst { it.exerciseId == startExerciseId }.coerceAtLeast(0)
    val pager = rememberPagerState(initialPage = initial) { exercises.size }
    val haptics = LocalHapticFeedback.current

    // A just-added exercise reaches the list a moment after the sheet opens; page reports
    // wait until the sheet has reached it, so the first page can't take its place.
    var positioned by remember { mutableStateOf(initial == exercises.indexOfFirst { it.exerciseId == startExerciseId }) }
    LaunchedEffect(startExerciseId, exercises.size) {
        val index = exercises.indexOfFirst { it.exerciseId == startExerciseId }
        if (index >= 0) {
            if (index != pager.currentPage) pager.scrollToPage(index)
            positioned = true
        }
    }
    val currentExercises by rememberUpdatedState(exercises)
    LaunchedEffect(pager) {
        snapshotFlow { pager.settledPage to positioned }.collect { (page, ready) ->
            if (!ready) return@collect
            currentExercises.getOrNull(page)?.let { onPageChange(it.exerciseId) }
            haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
        }
    }

    ModalBottomSheet(
        onDismissRequest = onClose,
        sheetState = sheetState,
        dragHandle = null,
        // Pull down from the top of the page to dismiss, like the iOS sheet; the list scrolls first.
        sheetGesturesEnabled = true,
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
        shape = RoundedCornerShape(topStart = 32.dp, topEnd = 32.dp),
    ) {
        // The sheet is its own window; a toast from the page underneath would sit below it.
        PersonalRecordToastHost(recordToast, onDismissed = onRecordToastDismissed)
        Box(Modifier.fillMaxSize().statusBarsPadding()) {
            HorizontalPager(
                state = pager,
                pageSpacing = 20.dp,
                key = { exercises.getOrNull(it)?.exerciseId ?: it },
                modifier = Modifier.fillMaxSize(),
            ) { page ->
                val exercise = exercises.getOrNull(page) ?: return@HorizontalPager
                val link = partnerState.link
                val partners = link?.allPartners.orEmpty().filter { it.isActive }
                var selectedPartnerId by rememberSaveable(exercise.exerciseId, link?.invitation?.id) {
                    mutableStateOf(if (openedFromGroup) partners.firstOrNull { participant ->
                        participant.exercises.any { it.exerciseId == exercise.exerciseId }
                    }?.person?.id else null)
                }
                val activePartner = selectedPartnerId?.let { id -> partners.firstOrNull { it.person.id == id } }
                val partnerSide = activePartner != null
                LaunchedEffect(partners, selectedPartnerId) {
                    if (selectedPartnerId != null && activePartner?.isActive != true) selectedPartnerId = null
                }
                val targetId = activePartner?.person?.id
                var history by remember(exercise.exerciseId, targetId) { mutableStateOf<Result<ExerciseProgress?>?>(null) }
                var retry by remember { mutableStateOf(0) }
                LaunchedEffect(targetId, exercise.exerciseId, pager.settledPage, retry) {
                    if (targetId != null && pager.settledPage == page) {
                        history = partnerViewModel.prepare(exercise.exerciseId, targetId)
                    }
                }
                val partnerExercise = activePartner?.exercises?.firstOrNull { it.exerciseId == exercise.exerciseId }?.asDraft(clientKeys)
                Column(Modifier.fillMaxSize()) {
                    if (partners.isNotEmpty()) {
                        Text(
                            exercise.name,
                            Modifier.fillMaxWidth().padding(start = 16.dp, end = 146.dp, top = 18.dp, bottom = 16.dp),
                            style = MaterialTheme.typography.titleLarge,
                            maxLines = 2, overflow = TextOverflow.Ellipsis,
                        )
                        PartnerSidePicker(link?.me, exercise, partners, activePartner?.person?.id) {
                            selectedPartnerId = it
                        }
                    }
                    if (partnerSide) {
                        if (history?.isFailure == true) {
                            Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text("Couldn’t load this exercise and history.", Modifier.weight(1f))
                                TextButton(onClick = { history = null; retry++ }) { Text("Retry") }
                            }
                        }
                        partnerError?.let { message ->
                            Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(message, Modifier.weight(1f), color = MaterialTheme.colorScheme.error)
                                TextButton(onClick = partnerViewModel::retry, enabled = !partnerBusy) { Text("Retry") }
                                TextButton(onClick = partnerViewModel::refreshLink, enabled = !partnerBusy) { Text("Refresh") }
                            }
                        }
                    }
                    Box(Modifier.weight(1f)) {
                        val shown = if (partnerSide) partnerExercise else exercise
                        if (!partnerSide && missingOwn) {
                            Column(Modifier.padding(24.dp)) {
                                Text("Not in your workout yet.")
                                if (onAddToWorkout != null) {
                                    TextButton(onClick = onAddToWorkout) { Text("Add to my workout") }
                                }
                            }
                        } else if (shown == null) {
                            Column(Modifier.padding(24.dp)) {
                                if (history?.isFailure != true) {
                                    CircularProgressIndicator()
                                    Text("Preparing partner’s exercise…")
                                }
                            }
                        } else key(exercise.exerciseId, selectedPartnerId) {
                            val currentPartnerId = activePartner?.person?.id
                            fun partnerSet(id: String) = shown.sets.firstOrNull { it.clientSetId == id }
                            val activeProgress = if (currentPartnerId != null) {
                                history?.getOrNull()
                            } else {
                                progress[exercise.exerciseId]
                            }
                            ExerciseLogPage(
                                exercise = shown,
                                showHeader = partners.isEmpty(),
                                progress = activeProgress,
                                unit = unit,
                                // A partner's sets are judged on their phone, not here.
                                recordSetIds = if (currentPartnerId == null) recordSetIds else emptySet(),
                                onReplayRecord = onReplayRecord,
                                onLogSet = {
                                    if (currentPartnerId != null) partnerViewModel.add(exercise.exerciseId, it, currentPartnerId)
                                    else onLogSet(exercise.exerciseId, it)
                                },
                                onUpdateSet = { id, metrics ->
                                    if (currentPartnerId != null) {
                                        partnerSet(id)?.let { partnerViewModel.update(exercise.exerciseId, it, metrics, partnerUserId = currentPartnerId) }
                                    } else {
                                        onUpdateSet(exercise.exerciseId, id, metrics)
                                    }
                                },
                                onCopySet = { id ->
                                    if (currentPartnerId != null) {
                                        partnerSet(id)?.let { partnerViewModel.copy(exercise.exerciseId, it, currentPartnerId) }
                                    } else {
                                        onCopySet(exercise.exerciseId, id)
                                    }
                                },
                                onRemoveSet = { id ->
                                    if (currentPartnerId != null) {
                                        partnerSet(id)?.let { partnerViewModel.remove(exercise.exerciseId, it, currentPartnerId) }
                                    } else {
                                        onRemoveSet(exercise.exerciseId, id)
                                    }
                                },
                                onUpdateNote = { id, note ->
                                    if (currentPartnerId != null) {
                                        partnerSet(id)?.let { partnerViewModel.update(exercise.exerciseId, it, it.metrics, note, currentPartnerId) }
                                    } else {
                                        onUpdateNote(exercise.exerciseId, id, note)
                                    }
                                },
                                onReorderSets = { orderedIds ->
                                    if (!partnerSide) onReorderSets(exercise.exerciseId, orderedIds)
                                },
                                onResolveLiveSuggestion = { suggestionId, metrics ->
                                    if (!partnerSide) onResolveLiveSuggestion(exercise.exerciseId, suggestionId, metrics)
                                },
                                onSuggestionAccepted = onSuggestionAccepted,
                                onEdit = { onEditExercise(exercise.exerciseId) },
                                onRemove = { onRemoveExercise(exercise.exerciseId) },
                                showExerciseActions = !partnerSide,
                                // A plan is yours; the partner side keeps the usual suggestions.
                                planned = if (partnerSide) null else plannedTargets[exercise.exerciseId],
                                onConsumePlanned = { onConsumePlanned(exercise.exerciseId) },
                            )
                        }
                        if (partnerSide && (partnerBusy || partnerError != null)) {
                            Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface.copy(alpha = 0.2f)).clickable { }) {
                                if (partnerBusy) LinearProgressIndicator(Modifier.fillMaxWidth())
                            }
                        }
                    }
                }
            }
            Row(
                Modifier
                    .align(Alignment.TopEnd)
                    .padding(top = 12.dp, end = 15.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                BreakTimerButton(restRemaining, onStart = onStartBreak, onStop = onStopBreak)
                Surface(
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.surface.copy(alpha = 0.9f),
                    shadowElevation = 2.dp,
                    modifier = Modifier.size(44.dp),
                ) {
                    IconButton(onClick = { close() }) {
                        Icon(FastIcons.Xmark, contentDescription = "Close")
                    }
                }
            }
            if (exercises.size > 1) {
                PageDots(
                    selected = pager.currentPage,
                    titles = exercises.map { it.name },
                    onSelect = { scope.launch { pager.animateScrollToPage(it) } },
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .navigationBarsPadding()
                        .padding(bottom = 6.dp),
                )
            }
        }
    }
}

/** iOS `BreakTimerButton`: the running break's countdown, or a timer that starts one. */
@Composable
private fun BreakTimerButton(remaining: Long?, onStart: () -> Unit, onStop: () -> Unit) {
    val running = remaining != null
    val color = when {
        remaining != null && remaining < 0 -> MaterialTheme.colorScheme.error
        else -> Color(0xFF1D8CF8)
    }
    Row(
        Modifier
            .clip(RoundedCornerShape(18.dp))
            .clickable(onClickLabel = if (running) "Stop break" else "Start break") { if (running) onStop() else onStart() }
            .padding(horizontal = 8.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Icon(painterResource(DesignR.drawable.ic_bolt), contentDescription = null, tint = color, modifier = Modifier.size(20.dp))
        Text(
            if (remaining != null) formatCountdown(remaining) else "Break",
            fontSize = 20.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (running) MaterialTheme.colorScheme.onSurface else color,
        )
    }
}

internal fun formatCountdown(seconds: Long): String {
    val abs = kotlin.math.abs(seconds)
    val text = "%d:%02d".format(abs / 60, abs % 60)
    return if (seconds < 0) "-$text" else text
}

@Composable
internal fun PartnerSidePicker(
    me: WorkoutPartner?,
    exercise: DraftExercise,
    partners: List<PartnerParticipant>,
    selectedPartnerId: String?,
    onSelect: (String?) -> Unit,
) {
    Row(
        Modifier.padding(horizontal = 14.dp).fillMaxWidth().selectableGroup()
            .background(MaterialTheme.colorScheme.surfaceContainerHighest, RoundedCornerShape(24.dp))
            .padding(3.dp),
    ) {
        val compact = partners.size > 1
        AthleteSegment(
            me ?: WorkoutPartner("", "You"), "You", exercise.sets.count { it.metrics.hasWork },
            selectedPartnerId == null, compact, Modifier.weight(1f),
        ) { onSelect(null) }
        partners.forEach { partner ->
            val person = partner.person
            val row = partner.exercises.firstOrNull { it.exerciseId == exercise.exerciseId }
            AthleteSegment(
                person, person.firstName, row?.asDraft()?.sets?.count { it.metrics.hasWork } ?: 0,
                person.id == selectedPartnerId, compact, Modifier.weight(1f),
            ) { onSelect(person.id) }
        }
    }
}

@Composable
private fun AthleteSegment(
    person: WorkoutPartner,
    name: String,
    count: Int,
    selected: Boolean,
    compact: Boolean,
    modifier: Modifier,
    onSelect: () -> Unit,
) {
    val shape = RoundedCornerShape(21.dp)
    Surface(
        modifier.clip(shape).selectable(selected, role = Role.Tab, onClick = onSelect)
            .semantics { contentDescription = "${person.name}, $count " + if (count == 1) "set" else "sets" },
        shape = shape,
        color = if (selected) MaterialTheme.colorScheme.surface else Color.Transparent,
    ) {
        Row(
            Modifier.height(if (compact) 60.dp else 48.dp).padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            if (!compact) PartnerPhoto(person, 28.dp)
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                if (compact) PartnerPhoto(person, 24.dp)
                Row(Modifier.padding(horizontal = 3.dp), verticalAlignment = Alignment.CenterVertically) {
                    val style = MaterialTheme.typography.labelLarge
                    Text(
                        name, Modifier.weight(1f, fill = false), style = style,
                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                        maxLines = 1, overflow = TextOverflow.Ellipsis,
                    )
                    if (count > 0) Text(" · $count", style = style, maxLines = 1)
                }
            }
        }
    }
}
