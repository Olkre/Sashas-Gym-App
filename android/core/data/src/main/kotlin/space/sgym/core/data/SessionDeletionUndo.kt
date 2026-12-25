package space.sgym.core.data

import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import space.sgym.core.convex.di.ApplicationScope

/**
 * Deleting a finished workout, with an Undo window (same as iOS `SessionDeletionUndo`).
 *
 * The workout is hidden from lists right away, but the server delete only runs
 * once [UNDO_WINDOW_MS] has passed without [undo]. It lives app-wide so the
 * window survives leaving the workout's screen.
 */
@Singleton
class SessionDeletionUndo internal constructor(
    private val repository: WorkoutRepository,
    private val scope: CoroutineScope,
    private val windowMs: Long,
) {
    @Inject constructor(
        repository: WorkoutRepository,
        @ApplicationScope scope: CoroutineScope,
    ) : this(repository, scope, UNDO_WINDOW_MS)

    private val _hiddenIds = MutableStateFlow<Set<String>>(emptySet())

    /** Workouts that lists should leave out: waiting for Undo or being deleted. */
    val hiddenIds: StateFlow<Set<String>> = _hiddenIds.asStateFlow()

    private val _pendingIds = MutableStateFlow<List<String>>(emptyList())

    /** Workouts that can still be restored, oldest first. Undo restores the last. */
    val pendingIds: StateFlow<List<String>> = _pendingIds.asStateFlow()

    private val _errors = Channel<String>(Channel.BUFFERED)
    val errors: Flow<String> = _errors.receiveAsFlow()

    private val jobs = mutableMapOf<String, Job>()

    fun schedule(sessionId: String) = synchronized(jobs) {
        if (sessionId in _hiddenIds.value) return
        _hiddenIds.update { it + sessionId }
        _pendingIds.update { it + sessionId }
        jobs[sessionId] = scope.launch {
            delay(windowMs)
            // Take away Undo before the permanent delete starts.
            synchronized(jobs) {
                jobs.remove(sessionId)
                _pendingIds.update { it - sessionId }
            }
            repository.deleteSession(sessionId).onFailure { error ->
                _hiddenIds.update { it - sessionId }
                _errors.send(error.message ?: "Couldn't delete the workout.")
            }
        }
    }

    fun undo() = synchronized(jobs) {
        val sessionId = _pendingIds.value.lastOrNull() ?: return
        jobs.remove(sessionId)?.cancel()
        _pendingIds.update { it - sessionId }
        _hiddenIds.update { it - sessionId }
    }

    companion object {
        const val UNDO_WINDOW_MS = 5_000L
    }
}
