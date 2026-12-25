package space.sgym.feature.workout

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.util.UUID
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.AnalyticsEvents
import space.sgym.core.data.AnalyticsTracker
import space.sgym.core.data.NoOpAnalyticsTracker
import space.sgym.core.data.PartnerWorkoutRepository
import space.sgym.core.data.PartnerWorkoutState
import space.sgym.core.data.QuickLinkPerson
import space.sgym.core.data.WorkoutPartner
import space.sgym.core.model.DraftSet
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.SetMetrics

data class PartnerUiState(
    val loading: Boolean = true,
    val link: PartnerWorkoutState? = null,
    val error: String? = null,
)

@HiltViewModel
class PartnerWorkoutViewModel @Inject constructor(
    private val repository: PartnerWorkoutRepository,
    private val workout: ActiveWorkoutRepository,
    private val analytics: AnalyticsTracker = NoOpAnalyticsTracker,
) : ViewModel() {
    private var observedLinkId: String? = null
    private var hadLinkState: Boolean? = null
    private val joinedInviteIds = mutableSetOf<String>()
    private val refresh = MutableStateFlow(0)

    @OptIn(ExperimentalCoroutinesApi::class)
    val state = combine(workout.draft.map { it?.sessionId }.distinctUntilChanged(), refresh) { id, _ -> id }
        .flatMapLatest { id ->
            if (id == null) flowOf(PartnerUiState(loading = false))
            else repository.state(id).map { result ->
                result.fold({ linked ->
                    val invitationId = linked.invitation?.id
                    if (hadLinkState == false && invitationId != null && joinedInviteIds.add(invitationId)) {
                        analytics.track(
                            AnalyticsEvents.SHARED_SESSION_JOINED,
                            mapOf(
                                "role" to if (linked.isHost) "initiator" else "participant",
                                "partner_count" to linked.allPartners.size,
                            ),
                        )
                    }
                    hadLinkState = invitationId != null
                    if (observedLinkId != invitationId) {
                        observedLinkId = invitationId
                        _clientKeys.value = emptyMap()
                        retryAction = null
                    }
                    PartnerUiState(false, linked)
                }, { PartnerUiState(false, error = "Couldn't refresh the workout link. Check your connection.") })
            }.onStart { emit(PartnerUiState()) }
        }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(0), PartnerUiState())

    private val _candidates = MutableStateFlow<List<WorkoutPartner>?>(null)
    val candidates = _candidates.asStateFlow()
    private val _quickLinks = MutableStateFlow<List<QuickLinkPerson>>(emptyList())
    val quickLinks = _quickLinks.asStateFlow()
    private val _busy = MutableStateFlow(false)
    val busy = _busy.asStateFlow()
    private val _error = MutableStateFlow<String?>(null)
    val error = _error.asStateFlow()
    // Keep a newly added row expanded when the live query returns its server ID.
    private val _clientKeys = MutableStateFlow<Map<String, String>>(emptyMap())
    val clientKeys = _clientKeys.asStateFlow()
    private var candidatesJob: Job? = null
    private var retryAction: (suspend () -> Unit)? = null

    fun pingPresence() {
        viewModelScope.launch { repository.ping() }
    }

    fun loadQuickLinks() {
        viewModelScope.launch {
            val minute = (System.currentTimeMillis() / 60_000).toDouble()
            val list = repository.quickLinks(minute)
            _quickLinks.value = list
        }
    }

    fun manage(open: Boolean) {
        candidatesJob?.cancel()
        candidatesJob = null
        _candidates.value = null
        if (open) {
            candidatesJob = viewModelScope.launch {
                repository.candidates().collect { result ->
                    result.onSuccess { _candidates.value = it }.onFailure { _error.value = "Couldn't load mutual followers. Refresh to retry." }
                }
            }
        }
    }

    private suspend fun syncedSession(): String {
        workout.sync()
        return withTimeout(15_000) { workout.draft.first { it?.isSynced == true }?.sessionId ?: kotlin.error("Start a workout first.") }
    }

    fun invite(user: WorkoutPartner) = perform {
        val invitationId = repository.invite(syncedSession(), user.id)
        if (joinedInviteIds.add(invitationId)) {
            analytics.track(AnalyticsEvents.SHARED_SESSION_JOINED, mapOf("role" to "initiator"))
        }
        refresh.value++
    }

    fun unlink(partnerUserId: String? = null) {
        val id = state.value.link?.invitation?.id ?: return
        perform {
            repository.unlink(id, partnerUserId)
            _clientKeys.value = emptyMap()
            refresh.value++
        }
    }

    suspend fun prepare(exerciseId: String, partnerUserId: String): Result<ExerciseProgress?> = try {
        val link = checkNotNull(state.value.link)
        val participant = checkNotNull(link.partner(partnerUserId))
        check(participant.isActive)
        val sessionId = checkNotNull(link.sessionId)
        if (participant.exercises.none { it.exerciseId == exerciseId }) {
            check(syncedSession() == sessionId)
            repository.ensureExercise(sessionId, exerciseId)
        }
        Result.success(repository.progress(sessionId, exerciseId, partnerUserId))
    } catch (e: Exception) {
        if (e is CancellationException && e !is kotlinx.coroutines.TimeoutCancellationException) throw e
        Result.failure(e)
    }

    fun add(exerciseId: String, metrics: SetMetrics, partnerUserId: String): String {
        val key = "android-partner-${UUID.randomUUID()}"
        change(exerciseId, partnerUserId, key, metrics, null, null)
        return key
    }

    fun update(exerciseId: String, set: DraftSet, metrics: SetMetrics, notes: String? = set.notes, partnerUserId: String) =
        change(exerciseId, partnerUserId, set.clientSetId, metrics, set, notes)

    fun copy(exerciseId: String, set: DraftSet, partnerUserId: String) {
        change(exerciseId, partnerUserId, "android-partner-${UUID.randomUUID()}", set.metrics, null, set.notes)
    }

    private fun change(
        exerciseId: String,
        partnerUserId: String,
        key: String,
        metrics: SetMetrics,
        base: DraftSet?,
        notes: String?,
    ) {
        val target = state.value.link?.writeTarget(partnerUserId, exerciseId) ?: return
        perform {
            val setId = repository.save(target.ownSessionId, target.partnerRowId, key, metrics, base, notes)
            if (base == null) _clientKeys.update { it + (setId to key) }
        }
    }

    fun remove(exerciseId: String, set: DraftSet, partnerUserId: String) {
        val target = state.value.link?.writeTarget(partnerUserId, exerciseId) ?: return
        val setId = set.serverSetId ?: return
        perform { repository.remove(target.ownSessionId, target.partnerRowId, setId) }
    }

    fun refreshLink() {
        if (_busy.value) return
        if (candidatesJob != null) manage(true)
        retryAction = null
        _error.value = null
        refresh.value++
    }

    fun retry() {
        retryAction?.let { perform(it) } ?: refreshLink()
    }

    private fun perform(action: suspend () -> Unit) {
        if (_busy.value) return
        _busy.value = true; _error.value = null
        viewModelScope.launch {
            try {
                withTimeout(20_000) { action() }; retryAction = null
            } catch (e: kotlinx.coroutines.TimeoutCancellationException) {
                retryAction = action; _error.value = "Couldn't reach the server. Retry to check and save this change."
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                retryAction = action; _error.value = "Couldn't save the partner change. Refresh the link or retry."
            } finally {
                _busy.value = false
            }
        }
    }
}
