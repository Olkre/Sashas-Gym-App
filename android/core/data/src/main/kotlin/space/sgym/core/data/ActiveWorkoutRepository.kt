package space.sgym.core.data

import dev.convex.android.ConvexClientWithAuth
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import space.sgym.core.convex.AuthSession
import space.sgym.core.convex.di.ApplicationScope
import space.sgym.core.data.sync.WorkoutSyncScheduler
import space.sgym.core.data.wire.CommitResultDto
import space.sgym.core.data.wire.SessionDto
import space.sgym.core.data.wire.StorageUploadResponseDto
import space.sgym.core.data.wire.UnfinishedDto
import space.sgym.core.database.WorkoutDraftDao
import space.sgym.core.database.WorkoutDraftEntity
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.DraftSet
import space.sgym.core.model.DraftState
import space.sgym.core.model.Exercise
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.PlanExerciseMatcher
import space.sgym.core.model.PlannedTargets
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WorkoutDraft
import space.sgym.core.model.WorkoutPlan

/**
 * The workout being logged. Every edit is saved on the device first, then a
 * background sync sends the whole workout with `sessions:commitWorkoutSnapshot`
 * (the same call iOS uses). Sets carry stable client ids, so a retried sync
 * updates rows instead of duplicating them.
 */
interface ActiveWorkoutRepository {
    /** The workout in progress, or null. Workouts being finished or discarded are hidden. */
    val draft: StateFlow<WorkoutDraft?>
    /** Read a durable active or finishing draft, including immediately after process startup. */
    suspend fun currentLocalDraft(): WorkoutDraft? = draft.value

    /** Starts a workout, or resumes the one already active on the server (e.g. from iOS). */
    suspend fun start(): Result<Unit>

    /** Opens a matching active workout without starting or reopening a session. */
    suspend fun resumeExisting(sessionId: String? = null): Boolean =
        draft.value?.let { sessionId == null || it.sessionId == sessionId } == true

    /** Reopens or repeats a finished session server-side, then loads it here. */
    suspend fun reopen(sessionId: String, asNewWorkout: Boolean): Result<Unit>

    fun addExercise(exercise: Exercise)
    fun removeExercise(exerciseId: String)
    fun restoreExercise(exercise: DraftExercise, atIndex: Int = -1)
    fun moveExercise(exerciseId: String, offset: Int)
    /** Logs a set ([metrics], else the usual suggestion) and returns its client set id. */
    fun addSet(exerciseId: String, metrics: SetMetrics? = null): String
    fun copySet(exerciseId: String, clientSetId: String)
    fun updateSet(exerciseId: String, clientSetId: String, metrics: SetMetrics)
    fun updateSetNotes(exerciseId: String, clientSetId: String, notes: String?)
    fun updateStartTime(startedAtMillis: Long)
    fun removeSet(exerciseId: String, clientSetId: String)
    fun reorderSets(exerciseId: String, orderedClientSetIds: List<String>) {}
    suspend fun resolveSetSuggestion(exerciseId: String, suggestionId: String, acceptMetrics: SetMetrics?): Result<Unit> =
        Result.success(Unit)
    fun startRest(seconds: Int)
    fun stopRest()
    fun finish()
    fun discard()

    /** Uploads a JPEG as the workout's photo, replacing any earlier one. */
    suspend fun uploadSessionPhoto(jpegBytes: ByteArray): Result<String>

    /** Removes the workout's photo, if one is attached. */
    suspend fun removeSessionPhoto(): Result<Unit>

    /**
     * Imports planned exercises into the active workout, starting a session if none is active.
     * Returns names of planned exercises that couldn't be matched against [catalog].
     */
    suspend fun importPlan(plan: WorkoutPlan, catalog: List<Exercise>): List<String>

    suspend fun importPlanWithUndo(plan: WorkoutPlan, catalog: List<Exercise>): ImportedPlan
    fun undoPlanImport(imported: ImportedPlan)

    /** Moves an exercise's plan queue on to its next target (logged or dismissed). */
    fun consumePlannedTarget(exerciseId: String) {}

    /** Sends pending changes. Called by the sync worker. */
    suspend fun sync(): SyncOutcome
}

enum class SyncOutcome { DONE, RETRY, FAILED }

data class ImportedPlan(
    val skipped: List<String>,
    internal val startedAtMillis: Long,
    internal val addedExerciseIds: Set<String>,
    internal val previousTargets: Map<String, List<SetMetrics>>,
    internal val importedTargets: Map<String, List<SetMetrics>>,
)

@Singleton
internal class DefaultActiveWorkoutRepository @Inject constructor(
    private val dao: WorkoutDraftDao,
    private val client: ConvexClientWithAuth<AuthSession>,
    private val exercises: ExerciseRepository,
    private val scheduler: WorkoutSyncScheduler,
    private val json: Json,
    @ApplicationScope private val scope: CoroutineScope,
    private val analytics: AnalyticsTracker = NoOpAnalyticsTracker,
) : ActiveWorkoutRepository {

    private val mutex = Mutex()
    private val syncMutex = Mutex()
    private var restExpiryJob: Job? = null

    /** Edits are applied one at a time in the order they were made (fast typing must not reorder). */
    private val edits = Channel<Edit>(Channel.UNLIMITED)

    private class Edit(val sync: Boolean, val transform: (WorkoutDraft) -> WorkoutDraft)

    init {
        scope.launch {
            for (edit in edits) {
                val changed = mutex.withLock {
                    val current = dao.get()?.decode()?.takeIf { it.state == DraftState.ACTIVE } ?: return@withLock false
                    val next = edit.transform(current)
                    if (next == current) return@withLock false
                    save(next, bump = edit.sync)
                    true
                }
                if (changed && edit.sync) scheduler.schedule()
            }
        }
    }

    override suspend fun currentLocalDraft(): WorkoutDraft? = mutex.withLock {
        dao.get()?.decode()?.takeIf { it.state != DraftState.DISCARDING }
    }

    private val stored: Flow<WorkoutDraft?> = dao.observe().map { it?.decode() }

    override val draft: StateFlow<WorkoutDraft?> = stored
        .map { it?.takeIf { draft -> draft.state == DraftState.ACTIVE } }
        .stateIn(scope, SharingStarted.Eagerly, null)

    @OptIn(ExperimentalCoroutinesApi::class)
    private fun observeServerWorkout() {
        scope.launch {
            draft.map { it?.sessionId }.distinctUntilChanged().flatMapLatest { id ->
                if (id == null) flowOf(null)
                else client.subscribe<SessionDto?>("sessions:getMineByIdWithSets", mapOf("sessionId" to id)).map { it.getOrNull() }
            }.collect { dto ->
                if (dto != null) reconcileServerWorkout(dto.toModel())
            }
        }
    }
    init { observeServerWorkout() }

    private fun space.sgym.core.model.WorkoutSession.draftExercises(previous: List<DraftExercise>): List<DraftExercise> = exercises.map { log ->
        val old = previous.firstOrNull { it.exerciseId == log.exerciseId }
        DraftExercise(
            exerciseId = log.exerciseId,
            name = log.name,
            type = log.type,
            sets = log.sets.map { set -> DraftSet(set.clientSetId ?: old?.sets?.firstOrNull { it.serverSetId == set.id }?.clientSetId ?: "server:${set.id}", set.metrics, set.id, set.notes) },
            icon = old?.icon,
            previous = old?.previous.orEmpty(),
            liveSetSuggestions = log.liveSetSuggestions,
        )
    }

    private suspend fun reconcileServerWorkout(session: space.sgym.core.model.WorkoutSession) {
        mutex.withLock {
            val current = dao.get()?.decode() ?: return@withLock
            // Pending edits keep their baseline and merge transactionally on the next sync.
            if (current.sessionId != session.id || !current.isSynced || current.state != DraftState.ACTIVE) return@withLock
            if (session.status != "active") return@withLock
            val rows = session.draftExercises(current.exercises)
            save(current.copy(exercises = rows, syncedExercises = rows, startedAtMillis = session.startedAt.toEpochMilli(), imageUrl = session.imageUrl), bump = false)
        }
    }

    override suspend fun start(): Result<Unit> = runCatching {
        val current = mutex.withLock { dao.get()?.decode() }
        if (current?.state == DraftState.ACTIVE) return@runCatching
        if (current != null) {
            // A finished or discarded workout hasn't reached the server yet.
            sync()
            check(dao.get() == null) { "Still saving your last workout. Try again in a moment." }
        }
        // Never start a second active session: the server would merge into it.
        val unfinished = withTimeoutOrNull(5_000) {
            runCatching { client.queryOnce<UnfinishedDto>("home:unfinishedSession") }.getOrNull()
        }
        val activeId = unfinished?.session?.id?.takeIf { unfinished.hasUnfinished }
        if (activeId != null) {
            check(loadFromServer(activeId)) { "The active workout changed. Try again." }
        } else {
            val created = mutex.withLock {
                val latest = dao.get()?.decode()
                if (latest?.state == DraftState.ACTIVE) return@withLock false
                check(latest == null) { "Still saving your last workout. Try again in a moment." }
                save(WorkoutDraft(startedAtMillis = System.currentTimeMillis()))
                true
            }
            if (created) {
                analytics.track(AnalyticsEvents.WORKOUT_STARTED, mapOf("source" to "manual"))
                scheduler.schedule()
            }
        }
    }.recoverCatching { throw IllegalStateException(it.userMessage(it.message ?: "Couldn't start a workout."), it) }

    override suspend fun resumeExisting(sessionId: String?): Boolean {
        val local = mutex.withLock { dao.get()?.decode() }
        if (local != null) return local.state == DraftState.ACTIVE && (sessionId == null || local.sessionId == sessionId)
        return withTimeoutOrNull(2_000) {
            try {
                val unfinished = client.queryOnce<UnfinishedDto>("home:unfinishedSession")
                val activeId = unfinished.session?.id?.takeIf { unfinished.hasUnfinished }
                activeId != null && (sessionId == null || activeId == sessionId) && loadFromServer(activeId)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                false
            }
        } ?: false
    }

    override suspend fun reopen(sessionId: String, asNewWorkout: Boolean): Result<Unit> = runCatching {
        check(mutex.withLock { dao.get() } == null) { "Finish or discard your current workout first." }
        val path = if (asNewWorkout) "sessions:restartCompletedSession" else "sessions:reopenSession"
        client.mutation<JsonElement?>(path, mapOf("sessionId" to sessionId))
        val unfinished = client.queryOnce<UnfinishedDto>("home:unfinishedSession")
        val activeId = checkNotNull(unfinished.session?.id) { "The workout didn't open." }
        check(loadFromServer(activeId)) { "The active workout changed. Try again." }
        if (asNewWorkout) {
            analytics.track(AnalyticsEvents.WORKOUT_STARTED, mapOf("source" to "repeat"))
        }
    }.recoverCatching { throw IllegalStateException(it.userMessage(it.message ?: "Couldn't open the workout."), it) }

    private suspend fun loadFromServer(sessionId: String): Boolean {
        val session = checkNotNull(client.queryOnce<SessionDto?>("sessions:getMineByIdWithSets", mapOf("sessionId" to sessionId))) {
            "That workout no longer exists."
        }.toModel()
        if (session.status != "active") return false
        val draft = WorkoutDraft(
            sessionId = session.id,
            startedAtMillis = session.startedAt.toEpochMilli(),
            imageUrl = session.imageUrl,
            exercises = session.exercises.map { log ->
                DraftExercise(
                    exerciseId = log.exerciseId,
                    name = log.name,
                    type = log.type,
                    sets = log.sets.map { DraftSet(it.clientSetId ?: newSetId(), it.metrics, serverSetId = it.id, notes = it.notes) },
                    liveSetSuggestions = log.liveSetSuggestions,
                )
            },
        )
        return mutex.withLock {
            val current = dao.get()?.decode()
            if (current != null) return@withLock current.state == DraftState.ACTIVE && current.sessionId == sessionId
            save(draft.copy(syncedRevision = draft.revision, syncedExercises = draft.exercises), bump = false)
            true
        }
    }

    override fun addExercise(exercise: Exercise) = edit { draft ->
        if (draft.exercises.any { it.exerciseId == exercise.id }) return@edit draft
        val added = DraftExercise(
            exerciseId = exercise.id,
            name = exercise.name,
            type = exercise.type,
            // Like Fast Gym iOS: no sets until one is added from the exercise sheet,
            // where last time's sets are offered as suggestions.
            sets = emptyList(),
            icon = exercise.icon,
        )
        scope.launch { loadPrevious(exercise.id) }
        draft.copy(exercises = draft.exercises + added)
    }

    /** Fetches last time's sets for the exercise sheet's suggestions. */
    private suspend fun loadPrevious(exerciseId: String) {
        val previous = exercises.lastSession(exerciseId)
        if (previous.isEmpty()) return
        edit { draft -> draft.mapExercise(exerciseId) { it.copy(previous = previous) } }
    }

    override fun removeExercise(exerciseId: String) = edit { draft ->
        draft.copy(
            exercises = draft.exercises.filterNot { it.exerciseId == exerciseId },
            plannedTargets = draft.plannedTargets - exerciseId,
        )
    }

    override fun restoreExercise(exercise: DraftExercise, atIndex: Int) = edit { draft ->
        if (draft.exercises.any { it.exerciseId == exercise.exerciseId }) return@edit draft
        val list = draft.exercises.toMutableList()
        if (atIndex in 0..list.size) {
            list.add(atIndex, exercise)
        } else {
            list.add(exercise)
        }
        draft.copy(exercises = list)
    }

    override fun moveExercise(exerciseId: String, offset: Int) = edit { draft ->
        val list = draft.exercises.toMutableList()
        val from = list.indexOfFirst { it.exerciseId == exerciseId }
        val to = (from + offset).coerceIn(0, list.lastIndex)
        if (from < 0 || from == to) return@edit draft
        list.add(to, list.removeAt(from))
        draft.copy(exercises = list)
    }

    override fun addSet(exerciseId: String, metrics: SetMetrics?): String {
        val id = newSetId()
        edit { draft ->
            draft.mapExercise(exerciseId) { exercise ->
                // Same idea as iOS set suggestions: last time's matching set, else repeat the last set.
                val values = metrics
                    ?: exercise.previous.getOrNull(exercise.sets.size)?.takeIf { it.kind == exercise.type.metricsKind }
                    ?: exercise.sets.lastOrNull()?.metrics
                    ?: SetMetrics.empty(exercise.type.metricsKind)
                exercise.copy(sets = exercise.sets + DraftSet(id, values))
            }
        }
        return id
    }

    override fun copySet(exerciseId: String, clientSetId: String) = edit { draft ->
        draft.mapExercise(exerciseId) { exercise ->
            val targetIndex = exercise.sets.indexOfFirst { it.clientSetId == clientSetId }
            if (targetIndex < 0) return@mapExercise exercise
            val target = exercise.sets[targetIndex]
            val duplicate = DraftSet(
                clientSetId = newSetId(),
                metrics = target.metrics,
                notes = target.notes,
            )
            exercise.copy(sets = exercise.sets + duplicate)
        }
    }

    override fun updateSet(exerciseId: String, clientSetId: String, metrics: SetMetrics) = edit { draft ->
        draft.mapExercise(exerciseId) { exercise ->
            exercise.copy(sets = exercise.sets.map { if (it.clientSetId == clientSetId) it.copy(metrics = metrics) else it })
        }
    }

    override fun updateSetNotes(exerciseId: String, clientSetId: String, notes: String?) = edit { draft ->
        val clean = notes?.trim()?.takeIf { it.isNotEmpty() }
        draft.mapExercise(exerciseId) { exercise ->
            exercise.copy(sets = exercise.sets.map { if (it.clientSetId == clientSetId) it.copy(notes = clean) else it })
        }
    }

    override fun updateStartTime(startedAtMillis: Long) = edit { draft ->
        draft.copy(startedAtMillis = startedAtMillis)
    }

    override fun removeSet(exerciseId: String, clientSetId: String) = edit { draft ->
        draft.mapExercise(exerciseId) { exercise ->
            exercise.copy(sets = exercise.sets.filterNot { it.clientSetId == clientSetId })
        }
    }

    override fun reorderSets(exerciseId: String, orderedClientSetIds: List<String>) = edit { draft ->
        draft.mapExercise(exerciseId) { exercise ->
            val byId = exercise.sets.associateBy { it.clientSetId }
            val ordered = orderedClientSetIds.mapNotNull { byId[it] }
            val remaining = exercise.sets.filterNot { it.clientSetId in orderedClientSetIds.toSet() }
            exercise.copy(sets = ordered + remaining)
        }
    }

    override suspend fun resolveSetSuggestion(exerciseId: String, suggestionId: String, acceptMetrics: SetMetrics?): Result<Unit> = runCatching {
        sync()
        val current = mutex.withLock { dao.get()?.decode() } ?: error("No active workout")
        val sessionId = current.sessionId ?: error("Workout not synced yet")
        val session = client.queryOnce<SessionDto?>("sessions:getMineByIdWithSets", mapOf("sessionId" to sessionId))?.toModel()
            ?: error("Workout not found")
        val row = session.exercises.firstOrNull { it.exerciseId == exerciseId } ?: error("Exercise not found")
        val args = buildMap<String, Any> {
            put("sessionExerciseId", row.sessionExerciseId)
            put("suggestionId", suggestionId)
            if (acceptMetrics != null) {
                val clientSetId = newSetId()
                put("accept", mapOf("clientSetId" to clientSetId, "metrics" to acceptMetrics.toConvexArgs()))
            }
        }
        client.mutation<JsonElement?>("sessions:resolveSetSuggestion", args)
        val updated = client.queryOnce<SessionDto?>("sessions:getMineByIdWithSets", mapOf("sessionId" to sessionId))?.toModel()
        if (updated != null) reconcileServerWorkout(updated)
        Unit
    }

    override fun startRest(seconds: Int) {
        val endsAt = System.currentTimeMillis() + seconds * 1_000L
        edit(sync = false) { it.copy(restEndsAtMillis = endsAt) }
        restExpiryJob?.cancel()
        if (seconds > 0) {
            analytics.track(
                AnalyticsEvents.REST_TIMER_STARTED,
                mapOf("duration_seconds" to seconds, "expires_at_ms" to endsAt),
            )
            restExpiryJob = scope.launch {
                delay(seconds * 1_000L)
                if (draft.value?.restEndsAtMillis == endsAt) {
                    analytics.track(
                        AnalyticsEvents.REST_TIMER_EXPIRED,
                        mapOf("duration_seconds" to seconds),
                    )
                }
            }
        }
    }

    override fun stopRest() {
        restExpiryJob?.cancel()
        restExpiryJob = null
        edit(sync = false) { it.copy(restEndsAtMillis = null) }
    }

    override fun finish() {
        restExpiryJob?.cancel()
        restExpiryJob = null
        edit {
            it.copy(state = DraftState.FINISHING, endedAtMillis = System.currentTimeMillis(), restEndsAtMillis = null)
        }
    }

    override fun discard() {
        restExpiryJob?.cancel()
        restExpiryJob = null
        edit { it.copy(state = DraftState.DISCARDING, restEndsAtMillis = null) }
    }

    override suspend fun uploadSessionPhoto(jpegBytes: ByteArray): Result<String> = runCatching {
        val current = mutex.withLock { dao.get()?.decode() } ?: error("No active workout")
        val sessionId = current.sessionId ?: run {
            sync()
            mutex.withLock { dao.get()?.decode()?.sessionId } ?: error("Couldn't start the workout session on the server.")
        }

        val uploadUrl = client.mutation<String>(
            "sessions:generateSessionImageUploadUrl",
            mapOf("sessionId" to sessionId),
        )

        val connection = (URL(uploadUrl).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            setRequestProperty("Content-Type", "image/jpeg")
            setFixedLengthStreamingMode(jpegBytes.size)
            connectTimeout = 15_000
            readTimeout = 30_000
        }
        try {
            connection.outputStream.use { it.write(jpegBytes) }
            val code = connection.responseCode
            if (code !in 200..299) {
                error("Upload failed with HTTP $code")
            }
            val responseBody = connection.inputStream.bufferedReader().use { it.readText() }
            val storage = json.decodeFromString<StorageUploadResponseDto>(responseBody)
            val imageUrl = client.mutation<String>(
                "sessions:saveSessionImage",
                mapOf("sessionId" to sessionId, "storageId" to storage.storageId),
            )
            edit(sync = false) { it.copy(imageUrl = imageUrl) }
            imageUrl
        } finally {
            connection.disconnect()
        }
    }

    override suspend fun removeSessionPhoto(): Result<Unit> = runCatching {
        val current = mutex.withLock { dao.get()?.decode() } ?: return@runCatching
        val sessionId = current.sessionId ?: return@runCatching
        client.mutation<JsonElement?>("sessions:removeSessionImage", mapOf("sessionId" to sessionId))
        edit(sync = false) { it.copy(imageUrl = null) }
        Unit
    }

    override suspend fun importPlan(plan: WorkoutPlan, catalog: List<Exercise>): List<String> =
        importPlanWithUndo(plan, catalog).skipped

    override suspend fun importPlanWithUndo(plan: WorkoutPlan, catalog: List<Exercise>): ImportedPlan {
        start().getOrThrow()
        val missing = mutableListOf<String>()
        val matches = plan.exercises.mapNotNull { planned ->
            val matched = planned.exerciseId?.let { id -> catalog.firstOrNull { it.id == id && !it.isArchived } }
                ?: PlanExerciseMatcher.resolve(planned.exerciseName, catalog)
            if (matched == null) {
                missing.add(planned.exerciseName)
                null
            } else {
                matched to planned.sets.map { PlannedTargets.metrics(it, matched.type.metricsKind) }
            }
        }
        val imported = mutex.withLock {
            val current = dao.get()?.decode()?.takeIf { it.state == DraftState.ACTIVE }
                ?: error("The active workout changed. Try again.")
            val exercises = current.exercises.associateBy { it.exerciseId }.toMutableMap()
            val queues = current.plannedTargets.toMutableMap()
            val added = mutableSetOf<String>()
            for ((exercise, targets) in matches) {
                val row = exercises.getOrPut(exercise.id) {
                    added += exercise.id
                    DraftExercise(exercise.id, exercise.name, exercise.type, icon = exercise.icon)
                }
                queues[exercise.id] = PlannedTargets.merge(row.sets.map { it.metrics }, queues[exercise.id].orEmpty(), targets)
            }
            val next = current.copy(exercises = exercises.values.toList(), plannedTargets = queues)
            if (next != current) save(next)
            val changed = queues.filter { (id, queue) -> queue != current.plannedTargets[id] }
            ImportedPlan(missing, current.startedAtMillis, added, current.plannedTargets.filterKeys { it in changed }, changed)
        }
        if (imported.addedExerciseIds.isNotEmpty() || imported.importedTargets.isNotEmpty()) scheduler.schedule()
        for (id in imported.addedExerciseIds) scope.launch { loadPrevious(id) }
        return imported
    }

    override fun undoPlanImport(imported: ImportedPlan) = edit { current ->
        if (current.startedAtMillis != imported.startedAtMillis) return@edit current
        val queues = current.plannedTargets.toMutableMap()
        val removed = current.exercises.filter { row ->
            row.exerciseId in imported.addedExerciseIds && row.sets.isEmpty() &&
                queues[row.exerciseId] == imported.importedTargets[row.exerciseId]
        }.map { it.exerciseId }.toSet()
        for ((id, queue) in imported.importedTargets) {
            if (queues[id] != queue) continue
            val previous = imported.previousTargets[id]
            if (previous == null) queues.remove(id) else queues[id] = previous
        }
        current.copy(exercises = current.exercises.filterNot { it.exerciseId in removed }, plannedTargets = queues)
    }

    override fun consumePlannedTarget(exerciseId: String) = edit(sync = false) { current ->
        val queue = current.plannedTargets[exerciseId]
        if (queue.isNullOrEmpty()) current
        else current.copy(plannedTargets = current.plannedTargets + (exerciseId to queue.drop(1)))
    }

    override suspend fun sync(): SyncOutcome = syncMutex.withLock { syncPending() }

    private suspend fun syncPending(): SyncOutcome {
        val sent = mutex.withLock {
            val current = dao.get()?.decode() ?: return@withLock null
            if (current.sessionId == null && current.clientWorkoutId == null && current.state != DraftState.DISCARDING) {
                val keyed = current.copy(clientWorkoutId = "android-" + UUID.randomUUID())
                save(keyed, bump = false)
                keyed
            } else current
        } ?: return SyncOutcome.DONE
        if (sent.state == DraftState.ACTIVE && sent.isSynced) return SyncOutcome.DONE
        return try {
            if (sent.state == DraftState.DISCARDING) {
                sent.sessionId?.let { client.mutation<JsonElement?>("sessions:deleteSession", mapOf("sessionId" to it)) }
                mutex.withLock { if (dao.get()?.decode()?.revision == sent.revision) dao.clear() }
                return SyncOutcome.DONE
            }
            val result = client.mutation<CommitResultDto>("sessions:commitWorkoutSnapshot", sent.toCommitArgs())
            mutex.withLock {
                val latest = dao.get()?.decode() ?: return@withLock
                if (latest.state == DraftState.FINISHING && latest.revision == sent.revision) {
                    dao.clear()
                } else {
                    save(latest.copy(sessionId = result.sessionId, syncedRevision = sent.revision, syncedExercises = sent.exercises), bump = false)
                }
            }
            if (sent.state == DraftState.ACTIVE) {
                // The subscription can deliver before the acknowledgement is persisted.
                runCatching { client.queryOnce<SessionDto?>("sessions:getMineByIdWithSets", mapOf("sessionId" to result.sessionId)) }
                    .getOrNull()?.let { reconcileServerWorkout(it.toModel()) }
            }
            if (mutex.withLock { dao.get()?.decode()?.let { !it.isSynced } } == true) scheduler.schedule()
            SyncOutcome.DONE
        } catch (e: Exception) {
            // Production redacts server errors, so an expired session and bad data look
            // alike. Retry with backoff; the worker gives up after a bounded number of tries.
            if (e is kotlinx.coroutines.CancellationException && e !is kotlinx.coroutines.TimeoutCancellationException) throw e
            SyncOutcome.RETRY
        }
    }

    private fun WorkoutDraft.toCommitArgs(): Map<String, Any?> = buildMap {
        sessionId?.let { put("sessionId", it) }
        if (sessionId == null) clientWorkoutId?.let { put("clientWorkoutId", it) }
        put("startedAt", startedAtMillis.toDouble())
        val finishing = state == DraftState.FINISHING
        if (finishing) endedAtMillis?.let { put("endedAt", it.toDouble()) }
        put("complete", finishing)
        put("pruneMissingExercises", true)
        put("removedSessionExerciseIds", emptyList<String>())
        put("baseExercises", (syncedExercises ?: if (isSynced) exercises else emptyList()).map { exercise ->
            mapOf("exerciseId" to exercise.exerciseId, "sets" to exercise.sets.map { set ->
                buildMap<String, Any> {
                    put("clientSetId", set.clientSetId)
                    set.serverSetId?.let { put("setId", it) }
                    put("metrics", set.metrics.toConvexArgs())
                    set.notes?.let { put("notes", it) }
                }
            })
        })
        val committedExercises = if (finishing) {
            exercises.mapNotNull { exercise ->
                val logged = exercise.sets.filter { it.metrics.hasWork }
                if (logged.isEmpty()) null else exercise.copy(sets = logged)
            }
        } else {
            exercises
        }
        put(
            "exercises",
            committedExercises.map { exercise ->
                mapOf(
                    "exerciseId" to exercise.exerciseId,
                    "sets" to exercise.sets.map { set ->
                        buildMap {
                            put("clientSetId", set.clientSetId)
                            set.serverSetId?.let { put("setId", it) }
                            put("metrics", set.metrics.toConvexArgs())
                            set.notes?.trim()?.takeIf { it.isNotEmpty() }?.let { put("notes", it) }
                        }
                    },
                )
            },
        )
    }

    private fun edit(sync: Boolean = true, transform: (WorkoutDraft) -> WorkoutDraft) {
        edits.trySend(Edit(sync, transform))
    }

    private suspend fun save(draft: WorkoutDraft, bump: Boolean = true) {
        val next = if (bump) draft.copy(revision = draft.revision + 1) else draft
        dao.save(WorkoutDraftEntity(json = json.encodeToString(WorkoutDraft.serializer(), next)))
    }

    private fun WorkoutDraftEntity.decode(): WorkoutDraft? =
        runCatching { this@DefaultActiveWorkoutRepository.json.decodeFromString(WorkoutDraft.serializer(), json) }.getOrNull()

    private inline fun WorkoutDraft.mapExercise(id: String, block: (DraftExercise) -> DraftExercise) =
        copy(exercises = exercises.map { if (it.exerciseId == id) block(it) else it })

    private fun newSetId() = "android-" + UUID.randomUUID().toString()
}
