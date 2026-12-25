package space.sgym.feature.workout

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.io.ByteArrayOutputStream
import javax.inject.Inject
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.AnalyticsEvents
import space.sgym.core.data.AnalyticsTracker
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.NoOpAnalyticsTracker
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.OthersExercise
import space.sgym.core.model.PersonalRecords
import space.sgym.core.model.SessionSummaryBuilder
import space.sgym.core.model.SessionSummaryData
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.WeeklyTarget
import space.sgym.core.model.WorkoutDraft
import space.sgym.core.model.WorkoutPlan

sealed interface WorkoutEvent {
    data class ExerciseRemoved(val exerciseName: String) : WorkoutEvent
    data class PrCelebrated(val title: String, val message: String) : WorkoutEvent
    data class PhotoUploadFailed(val message: String) : WorkoutEvent
    /** A plan went into the workout; Undo takes it back out. [skipped] names couldn't be matched. */
    data class PlanAdded(val title: String, val skipped: List<String>) : WorkoutEvent
    data class PlanFailed(val message: String) : WorkoutEvent
    /** A generated plan arrived after [seconds], for pacing the next one. */
    data class PlanGenerated(val seconds: Double) : WorkoutEvent
}

/** The AI plan under the body map: "Plan this session" and the plan card (iOS `SessionViewController`). */
data class PlanUiState(
    val plan: WorkoutPlan? = null,
    /** The first suggestion check finished, so the prompt may show. */
    val loaded: Boolean = false,
    val phase: PlanPhase = PlanPhase.IDLE,
    val adjusting: Boolean = false,
    val adding: Boolean = false,
    /** Dismissed earlier today; the grid menu's "AI plan" brings it back. */
    val dismissedToday: WorkoutPlan? = null,
)

enum class PlanPhase { IDLE, THINKING, READY }

data class WorkoutUiState(
    val draft: WorkoutDraft? = null,
    val unit: WeightUnit = WeightUnit.LB,
    val isLoaded: Boolean = false,
    val summary: SessionSummaryData? = null,
    val activePr: space.sgym.core.designsystem.RecordToast? = null,
    /** Logged strength sets that beat earlier sessions; their rows show a trophy. */
    val recordSetIds: Set<String> = emptySet(),
    val isUploadingPhoto: Boolean = false,
    val progressMap: Map<String, ExerciseProgress> = emptyMap(),
    val catalog: List<Exercise> = emptyList(),
    val weeklyMuscleUsage: List<MuscleUsageItem> = emptyList(),
    val weeklyTargets: List<WeeklyTarget> = emptyList(),
    /** Exercise id to when it was last done, in epoch millis. */
    val lastUsed: Map<String, Long> = emptyMap(),
    /** The break started after logging a set, and by the break tile. */
    val breakSeconds: Int = 180,
    val aiEnabled: Boolean = true,
    val restNotificationEnabled: Boolean = true,
    val inputScrubFamiliar: Boolean = true,
    val nextExercises: space.sgym.core.model.NextExercises? = null,
    val hiddenNextIds: Set<String> = emptySet(),
)

@HiltViewModel
class WorkoutViewModel @Inject constructor(
    private val workout: ActiveWorkoutRepository,
    private val exercises: ExerciseRepository,
    private val settings: SettingsRepository,
    private val home: HomeRepository? = null,
    private val plans: space.sgym.core.data.WorkoutRepository? = null,
    private val badges: space.sgym.core.data.BadgeRepository? = null,
    private val analytics: AnalyticsTracker = NoOpAnalyticsTracker,
) : ViewModel() {

    private val _plan = MutableStateFlow(PlanUiState())
    val planState: StateFlow<PlanUiState> = _plan
    private var pendingPlanUndo: Pair<WorkoutPlan, space.sgym.core.data.ImportedPlan>? = null
    private var restoredPlanId: String? = null

    private val _summary = MutableStateFlow<SessionSummaryData?>(null)
    private val _activePr = MutableStateFlow<space.sgym.core.designsystem.RecordToast?>(null)
    /** Set id to its record result, for the inline trophy and its replay. */
    private val _recordResults = MutableStateFlow<Map<String, PersonalRecords.Result>>(emptyMap())
    /** The values each set was last judged at, so only changed sets are judged again. */
    private val recordValues = mutableMapOf<String, Pair<Double, Int>>()
    private var toastId = 0L
    private val _progressMap = MutableStateFlow<Map<String, ExerciseProgress>>(emptyMap())
    private val _catalog = MutableStateFlow<List<Exercise>>(emptyList())
    private val _weeklyMuscleUsage = MutableStateFlow<List<MuscleUsageItem>>(emptyList())
    private val _weeklyTargets = MutableStateFlow<List<WeeklyTarget>>(emptyList())
    private val _lastUsed = MutableStateFlow<Map<String, Long>>(emptyMap())
    private val _breakSeconds = MutableStateFlow(180)
    private val _nextExercises = MutableStateFlow<space.sgym.core.model.NextExercises?>(null)
    private val _hiddenNextIds = MutableStateFlow<Set<String>>(emptySet())
    private var catalogMap: Map<String, Exercise> = emptyMap()

    private val _othersDoing = MutableStateFlow<List<OthersExercise>>(emptyList())

    /** Exercises in other people's live workouts, for the catalog's "Others are doing" row. */
    val othersDoing: StateFlow<List<OthersExercise>> = _othersDoing

    private var lastRemovedExercise: Pair<DraftExercise, Int>? = null
    private val prTrackers = mutableMapOf<String, PersonalRecords>()

    private val _events = Channel<WorkoutEvent>(Channel.BUFFERED)
    val events: Flow<WorkoutEvent> = _events.receiveAsFlow()

    init {
        viewModelScope.launch { settings.breakDurationSeconds.collect { _breakSeconds.value = it } }
        viewModelScope.launch {
            exercises.observeExercises().collect { list ->
                catalogMap = list.associateBy { it.id }
                _catalog.value = list
            }
        }

        if (home != null) {
            viewModelScope.launch {
                home.observeMuscleUsageSummary().collect { result ->
                    result.getOrNull()?.let { list ->
                        _weeklyMuscleUsage.value = list
                    }
                }
            }
            viewModelScope.launch {
                home.observeWeeklyTargets().collect { result -> result.getOrNull()?.let { _weeklyTargets.value = it } }
            }
            viewModelScope.launch {
                home.observeRecentExercisesWithin(days = 90).collect { result ->
                    result.getOrNull()?.let { list -> _lastUsed.value = list.associate { it.id to it.lastUsedAt.toEpochMilli() } }
                }
            }
            viewModelScope.launch {
                // A failed refresh keeps the last row rather than flashing it away.
                home.observeOthersDoing().collect { result -> result.getOrNull()?.let { _othersDoing.value = it } }
            }
        }

        viewModelScope.launch {
            workout.draft.collect { draft -> checkRecords(draft) }
        }
        viewModelScope.launch {
            workout.draft.collect { draft ->
                draft?.exercises?.forEach { draftEx ->
                    if (!prTrackers.containsKey(draftEx.exerciseId)) {
                        launch {
                            exercises.observeProgress(draftEx.exerciseId).collect { result ->
                                result.getOrNull()?.let { synced ->
                                    // The live workout syncs as it goes; keep it out of its own "Previously".
                                    val liveId = workout.draft.value?.sessionId
                                    val progress = synced.copy(history = synced.history.filter { it.sessionId != liveId })
                                    _progressMap.update { current -> current + (draftEx.exerciseId to progress) }
                                    prTrackers[draftEx.exerciseId] = PersonalRecords(progress.history)
                                    resetRecords(draftEx.exerciseId)
                                }
                            }
                        }
                    }
                }
            }
        }
        if (home != null) {
            refreshNextExercises()
        }
    }

    private fun refreshNextExercises() {
        val h = home ?: return
        viewModelScope.launch {
            val draft = workout.draft.value
            val ids = draft?.exercises?.map { it.exerciseId }.orEmpty()
            h.nextExercises(
                sessionId = draft?.sessionId,
                workoutExerciseIds = ids,
                afterExerciseId = ids.lastOrNull(),
                excludeExerciseIds = _hiddenNextIds.value.toList(),
                limit = 4,
            ).onSuccess { _nextExercises.value = it }
        }
    }

    private val _isUploadingPhoto = MutableStateFlow(false)

    private data class LocalWorkoutMeta(
        val summary: SessionSummaryData?,
        val activePr: space.sgym.core.designsystem.RecordToast?,
        val isUploadingPhoto: Boolean,
        val recordSetIds: Set<String>,
    )

    private data class SettingsAndNext(
        val aiEnabled: Boolean,
        val restNotificationEnabled: Boolean,
        val scrubFamiliar: Boolean,
        val next: space.sgym.core.model.NextExercises?,
        val hiddenNext: Set<String>,
    )

    private val extraPrefsFlow = combine(
        settings.aiEnabled,
        settings.restNotificationEnabled,
        settings.inputScrubFamiliar,
        _nextExercises,
        _hiddenNextIds,
    ) { ai, rest, familiar, next, hidden ->
        SettingsAndNext(ai, rest, familiar, next, hidden)
    }

    val uiState: StateFlow<WorkoutUiState> = combine(
        workout.draft,
        settings.weightUnit,
        combine(_summary, _activePr, _isUploadingPhoto, _recordResults) { summary, pr, uploading, records ->
            LocalWorkoutMeta(summary, pr, uploading, records.keys)
        },
        combine(_progressMap, _catalog, _weeklyMuscleUsage) { progressMap, catalog, muscles ->
            Triple(progressMap, catalog, muscles)
        },
        combine(_weeklyTargets, _lastUsed, _breakSeconds) { targets, lastUsed, breakSeconds ->
            Triple(targets, lastUsed, breakSeconds)
        },
    ) { draft, unit, meta, (progressMap, catalog, muscles), (targets, lastUsed, breakSeconds) ->
        WorkoutUiState(
            draft = draft,
            unit = unit,
            isLoaded = true,
            summary = meta.summary,
            activePr = meta.activePr,
            recordSetIds = meta.recordSetIds,
            isUploadingPhoto = meta.isUploadingPhoto,
            progressMap = progressMap,
            catalog = catalog,
            weeklyMuscleUsage = muscles,
            weeklyTargets = targets,
            lastUsed = lastUsed,
            breakSeconds = breakSeconds,
        )
    }.combine(extraPrefsFlow) { base, extras ->
        base.copy(
            aiEnabled = extras.aiEnabled,
            restNotificationEnabled = extras.restNotificationEnabled,
            inputScrubFamiliar = extras.scrubFamiliar,
            nextExercises = extras.next,
            hiddenNextIds = extras.hiddenNext,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), WorkoutUiState())

    fun markInputScrubFamiliar() {
        viewModelScope.launch { settings.markInputScrubFamiliar() }
    }

    fun hideNextExercise(exerciseId: String) {
        _hiddenNextIds.update { it + exerciseId }
    }

    fun reorderSets(exerciseId: String, orderedClientSetIds: List<String>) {
        workout.reorderSets(exerciseId, orderedClientSetIds)
    }

    fun resolveLiveSetSuggestion(exerciseId: String, suggestionId: String, acceptMetrics: SetMetrics?) {
        viewModelScope.launch {
            workout.resolveSetSuggestion(exerciseId, suggestionId, acceptMetrics).onSuccess {
                if (acceptMetrics != null) {
                    analytics.track(
                        AnalyticsEvents.SET_SUGGESTION_ACCEPTED,
                        mapOf("source" to "live", "kind" to acceptMetrics.kind.wire, "edited" to false),
                    )
                    analytics.track(
                        AnalyticsEvents.SET_LOGGED,
                        mapOf("kind" to acceptMetrics.kind.wire, "source" to "live_suggestion"),
                    )
                }
            }
        }
    }

    fun trackSuggestionAccepted(source: String, kind: MetricsKind, edited: Boolean) {
        analytics.track(
            AnalyticsEvents.SET_SUGGESTION_ACCEPTED,
            mapOf("source" to source, "kind" to kind.wire, "edited" to edited),
        )
    }

    fun addExerciseById(exerciseId: String): Exercise? {
        val exercise = catalogMap[exerciseId] ?: _catalog.value.firstOrNull { it.id == exerciseId } ?: return null
        addExercise(exercise)
        return exercise
    }

    fun addExercise(exercise: Exercise) {
        workout.addExercise(exercise)
        refreshNextExercises()
    }

    /** Logs a set with [metrics] and starts the break, as Fast Gym iOS does. Returns the new set's id. */
    fun logSet(exerciseId: String, metrics: SetMetrics): String {
        val id = workout.addSet(exerciseId, metrics)
        analytics.track(AnalyticsEvents.SET_LOGGED, mapOf("kind" to metrics.kind.wire))
        startBreak()
        refreshNextExercises()
        return id
    }

    fun startBreak() = workout.startRest(_breakSeconds.value)

    /** The exercise's next plan target was logged or dismissed. */
    fun consumePlannedTarget(exerciseId: String) = workout.consumePlannedTarget(exerciseId)

    fun setBreakSeconds(seconds: Int) {
        _breakSeconds.value = seconds
        viewModelScope.launch { settings.setBreakDurationSeconds(seconds) }
        workout.startRest(seconds)
    }

    fun copySet(exerciseId: String, setId: String) {
        val kind = uiState.value.draft?.exercises?.firstOrNull { it.exerciseId == exerciseId }?.type?.metricsKind?.wire
            ?: MetricsKind.STRENGTH.wire
        workout.copySet(exerciseId, setId)
        analytics.track(AnalyticsEvents.SET_LOGGED, mapOf("kind" to kind, "source" to "duplicate"))
        startBreak()
    }

    fun updateSet(exerciseId: String, setId: String, metrics: SetMetrics) {
        workout.updateSet(exerciseId, setId, metrics)
    }

    /**
     * iOS `resetRecords`: a new earlier-session benchmark. Sets already logged count as seen, so
     * opening a workout never celebrates an old record.
     */
    private fun resetRecords(exerciseId: String) {
        val exercise = workout.draft.value?.exercises?.firstOrNull { it.exerciseId == exerciseId } ?: return
        exercise.sets.forEach { recordValues.remove(it.clientSetId) }
        judge(exercise, celebrates = false)
    }

    /** iOS `checkRecords`: celebrates a logged, copied or edited set that beats earlier sessions. */
    private fun checkRecords(draft: WorkoutDraft?) {
        val exercises = draft?.exercises.orEmpty()
        val ids = exercises.flatMap { ex -> ex.sets.map { it.clientSetId } }.toSet()
        val gone = recordValues.keys - ids
        if (gone.isNotEmpty()) {
            gone.forEach { id -> recordValues.remove(id); prTrackers.values.forEach { it.forget(id) } }
            _recordResults.update { it - gone }
        }
        exercises.forEach { judge(it, celebrates = true) }
    }

    private fun judge(exercise: DraftExercise, celebrates: Boolean) {
        val records = prTrackers[exercise.exerciseId]?.takeIf { it.hasBenchmark } ?: return
        if (exercise.type.metricsKind != MetricsKind.STRENGTH) return
        var shown: PersonalRecords.Result? = null
        val results = _recordResults.value.toMutableMap()
        for (set in exercise.sets) {
            val values = (set.metrics.weightLb ?: 0.0) to (set.metrics.reps ?: 0)
            if (recordValues[set.clientSetId] == values) continue
            recordValues[set.clientSetId] = values
            val result = records.evaluate(set.clientSetId, values.first, values.second, uiState.value.unit)
            if (result == null || result.feedback == PersonalRecords.Feedback.NONE) {
                results.remove(set.clientSetId)
                continue
            }
            results[set.clientSetId] = result
            if (shown?.feedback != PersonalRecords.Feedback.CELEBRATE) shown = result
        }
        _recordResults.value = results
        if (!celebrates || shown == null) return
        if (shown.feedback == PersonalRecords.Feedback.CELEBRATE) {
            showRecordToast(shown)
            _events.trySend(WorkoutEvent.PrCelebrated(shown.title, shown.message))
        } else {
            // Edits within a record already celebrated refresh the open toast.
            _activePr.update { it?.copy(title = shown.title, message = shown.message) }
        }
    }

    private fun showRecordToast(result: PersonalRecords.Result) {
        _activePr.value = space.sgym.core.designsystem.RecordToast(++toastId, result.title, result.message)
    }

    /** The trophy on a record set shows its toast again. */
    fun replayRecord(setId: String) {
        _recordResults.value[setId]?.let(::showRecordToast)
    }

    fun dismissPr() {
        _activePr.value = null
    }

    fun updateSetNotes(exerciseId: String, setId: String, notes: String?) = workout.updateSetNotes(exerciseId, setId, notes)
    fun updateStartTime(startedAtMillis: Long) = workout.updateStartTime(startedAtMillis)
    fun removeSet(exerciseId: String, setId: String) = workout.removeSet(exerciseId, setId)

    fun removeExercise(exerciseId: String) {
        val current = uiState.value.draft ?: return
        val index = current.exercises.indexOfFirst { it.exerciseId == exerciseId }
        if (index >= 0) {
            val ex = current.exercises[index]
            lastRemovedExercise = ex to index
            workout.removeExercise(exerciseId)
            _events.trySend(WorkoutEvent.ExerciseRemoved(ex.name))
        }
    }

    fun undoRemoveExercise() {
        val removed = lastRemovedExercise ?: return
        lastRemovedExercise = null
        workout.restoreExercise(removed.first, removed.second)
    }

    fun moveExercise(exerciseId: String, offset: Int) = workout.moveExercise(exerciseId, offset)
    fun startRest(seconds: Int) = workout.startRest(seconds)
    fun stopRest() = workout.stopRest()

    fun finish() {
        val draft = uiState.value.draft
        if (draft != null) {
            val activeExercises = draft.exercises.filter { ex -> ex.sets.any { it.metrics.hasWork } }
            if (activeExercises.isNotEmpty()) {
                _summary.value = SessionSummaryBuilder.build(draft, catalogMap)
            }
            val setCount = activeExercises.sumOf { ex -> ex.sets.count { it.metrics.hasWork } }
            val durationSeconds = ((System.currentTimeMillis() - draft.startedAtMillis) / 1_000L).coerceAtLeast(0L)
            analytics.track(
                AnalyticsEvents.WORKOUT_FINISHED,
                mapOf(
                    "exercise_count" to activeExercises.size,
                    "set_count" to setCount,
                    "duration_seconds" to durationSeconds,
                ),
            )
        }
        workout.finish()
        // Badges are awarded when the finish lands on the server; congratulate once the summary is up.
        badges?.checkPending(initialDelayMillis = 1_500, attempts = 4)
    }

    fun clearSummary() {
        _summary.value = null
    }

    fun uploadPhoto(context: Context, uri: Uri) {
        if (_isUploadingPhoto.value) return
        viewModelScope.launch {
            _isUploadingPhoto.value = true
            try {
                val bytes = withContext(Dispatchers.IO) {
                    processPhotoBytes(context, uri)
                }
                val result = workout.uploadSessionPhoto(bytes)
                result.exceptionOrNull()?.let {
                    _events.trySend(WorkoutEvent.PhotoUploadFailed(it.message ?: "Couldn't upload photo."))
                }
            } catch (e: Exception) {
                _events.trySend(WorkoutEvent.PhotoUploadFailed(e.message ?: "Couldn't process photo."))
            } finally {
                _isUploadingPhoto.value = false
            }
        }
    }

    fun removePhoto() {
        viewModelScope.launch {
            workout.removeSessionPhoto()
        }
    }

    private fun processPhotoBytes(context: Context, uri: Uri): ByteArray {
        val stream = context.contentResolver.openInputStream(uri) ?: error("Cannot open image")
        val bitmap = stream.use { BitmapFactory.decodeStream(it) } ?: error("Cannot decode image")
        val maxDimension = 1280
        val width = bitmap.width
        val height = bitmap.height
        val scaled = if (width > maxDimension || height > maxDimension) {
            val ratio = width.toFloat() / height.toFloat()
            val targetWidth = if (ratio > 1f) maxDimension else (maxDimension * ratio).toInt()
            val targetHeight = if (ratio > 1f) (maxDimension / ratio).toInt() else maxDimension
            Bitmap.createScaledBitmap(bitmap, targetWidth, targetHeight, true)
        } else {
            bitmap
        }
        val output = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 85, output)
        return output.toByteArray()
    }

    fun discard() {
        _summary.value = null
        workout.discard()
    }

    fun importPlan(plan: WorkoutPlan, onComplete: (List<String>) -> Unit) {
        viewModelScope.launch {
            val catalog = exercises.observeExercises().first()
            val skipped = workout.importPlan(plan, catalog)
            onComplete(skipped)
        }
    }

    // MARK: AI plan

    /** Fetches the newest saved plan that hasn't been started or dismissed. Failures leave it off. */
    fun refreshPlan() {
        val repo = plans ?: return
        viewModelScope.launch {
            val current = _plan.value
            if (current.adding || current.phase != PlanPhase.IDLE || current.adjusting) return@launch
            var plan = repo.suggestedPlan().getOrNull()
            val now = _plan.value
            if (now.adding || now.phase != PlanPhase.IDLE || now.adjusting) return@launch
            // Added a moment ago and not archived yet: it's in the workout, not a suggestion.
            if (plan?.id == pendingPlanUndo?.first?.id) plan = null
            if (plan == null && now.plan != null && now.plan.id == restoredPlanId) {
                _plan.update { it.copy(loaded = true) }
                return@launch
            }
            _plan.update { it.copy(plan = plan, loaded = true) }
        }
    }

    /** "Plan this session": Coach plans from goals, weekly targets and recent workouts. */
    fun generatePlan(timeZone: String) {
        val repo = plans ?: return
        if (_plan.value.phase != PlanPhase.IDLE || _plan.value.adding) return
        _plan.update { it.copy(phase = PlanPhase.THINKING) }
        val startedAt = System.currentTimeMillis()
        viewModelScope.launch {
            repo.generateSessionPlan(timeZone)
                .onSuccess { plan ->
                    _events.trySend(WorkoutEvent.PlanGenerated((System.currentTimeMillis() - startedAt) / 1000.0))
                    // "Plan ready" with a full bar for a beat, then the card takes its place.
                    _plan.update { it.copy(phase = PlanPhase.READY) }
                    kotlinx.coroutines.delay(650)
                    _plan.update { it.copy(phase = PlanPhase.IDLE, plan = plan, loaded = true) }
                }
                .onFailure { error ->
                    _plan.update { it.copy(phase = PlanPhase.IDLE) }
                    _events.trySend(WorkoutEvent.PlanFailed(error.message ?: "Couldn't plan this session."))
                }
        }
    }

    /** Coach revises the plan in place from a short request. */
    fun adjustPlan(request: String, timeZone: String) {
        val repo = plans ?: return
        val plan = _plan.value.plan ?: return
        val text = request.trim()
        if (text.isEmpty() || _plan.value.adjusting || _plan.value.adding) return
        _plan.update { it.copy(adjusting = true) }
        viewModelScope.launch {
            repo.adjustPlan(plan.id, text, timeZone)
                .onSuccess { revised -> _plan.update { it.copy(adjusting = false, plan = revised) } }
                .onFailure { error ->
                    _plan.update { it.copy(adjusting = false) }
                    _events.trySend(WorkoutEvent.PlanFailed(error.message ?: "Couldn't adjust the plan."))
                }
        }
    }

    /** Starts the workout with the plan, or adds it to the live one. Undo takes it back out. */
    fun startPlan() {
        val plan = _plan.value.plan ?: return
        if (_plan.value.adding || _plan.value.adjusting) return
        commitPlanAdd()
        _plan.update { it.copy(adding = true) }
        viewModelScope.launch {
            val result = runCatching {
                val catalog = _catalog.value.ifEmpty { exercises.observeExercises().first() }
                workout.importPlanWithUndo(plan, catalog)
            }
            result.onSuccess { imported ->
                pendingPlanUndo = plan to imported
                restoredPlanId = null
                _plan.update { it.copy(adding = false, plan = null) }
                _events.trySend(WorkoutEvent.PlanAdded(plan.title, imported.skipped))
            }.onFailure { error ->
                if (error is kotlinx.coroutines.CancellationException) throw error
                _plan.update { it.copy(adding = false) }
                _events.trySend(WorkoutEvent.PlanFailed(error.message ?: "Couldn't add the plan."))
            }
        }
    }

    /** The Undo toast went away: stop suggesting the plan. */
    fun commitPlanAdd() {
        val (plan, _) = pendingPlanUndo ?: return
        pendingPlanUndo = null
        val repo = plans ?: return
        // Outlives the screen: leaving right after adding still archives the plan.
        archiveScope.launch { repo.archivePlan(plan.id) }
    }

    private val archiveScope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.IO)

    /** Takes the plan's exercises back out and puts the plan card back. */
    fun undoPlanAdd() {
        val (plan, imported) = pendingPlanUndo ?: return
        pendingPlanUndo = null
        workout.undoPlanImport(imported)
        _plan.update { it.copy(plan = plan) }
    }

    /** Archives the plan and hides AI planning for today; it stays in the plan library. */
    fun dismissPlan() {
        val plan = _plan.value.plan ?: return
        if (_plan.value.adding) return
        _plan.update { it.copy(plan = null, dismissedToday = plan) }
        val repo = plans ?: return
        viewModelScope.launch {
            repo.archivePlan(plan.id).onFailure { error ->
                // Bring it back so the dismiss can be retried.
                _plan.update { it.copy(plan = plan, dismissedToday = null) }
                _events.trySend(WorkoutEvent.PlanFailed(error.message ?: "Couldn't dismiss the plan."))
            }
        }
    }

    /** The grid menu turned "AI plan" back on: today's dismissed plan returns. */
    fun restoreDismissedPlan() {
        val state = _plan.value
        val plan = state.dismissedToday ?: return
        if (state.plan != null) return
        restoredPlanId = plan.id
        _plan.update { it.copy(plan = plan, dismissedToday = null) }
    }

    override fun onCleared() {
        commitPlanAdd()
        super.onCleared()
    }
}
