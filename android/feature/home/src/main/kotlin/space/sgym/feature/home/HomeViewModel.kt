package space.sgym.feature.home

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.LocalDate
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SessionDeletionUndo
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.CommunityActivity
import space.sgym.core.model.Exercise
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.WeeklyTarget
import space.sgym.core.model.RecentExercise
import space.sgym.core.model.WorkoutDraft
import space.sgym.core.model.WorkoutSummary

data class HomeUiState(
    val draft: WorkoutDraft? = null,
    val calendar: CalendarSummary? = null,
    val recentExercises: List<RecentExercise> = emptyList(),
    val recentSessions: List<WorkoutSummary>? = null,
    val weeklyTargets: List<WeeklyTarget> = emptyList(),
    val muscleUsage: List<MuscleUsageItem> = emptyList(),
    val activity: List<CommunityActivity> = emptyList(),
    /** Top-5 leaderboard ranks by user, for the badges on activity cards (like iOS). */
    val ranks: Map<String, Int> = emptyMap(),
    val error: String? = null,
)

@HiltViewModel
class HomeViewModel @Inject constructor(
    private val home: HomeRepository,
    history: WorkoutRepository,
    private val workout: ActiveWorkoutRepository,
    private val deletion: SessionDeletionUndo,
) : ViewModel() {

    val uiState: StateFlow<HomeUiState> = combine(
        workout.draft,
        home.observeCalendar().map<Result<CalendarSummary>, Result<CalendarSummary>?> { it }.onStart { emit(null) },
        home.observeRecentExercises(RECENT_EXERCISES).onStart { emit(Result.success(emptyList())) },
        history.observeRecentHistory(RECENT_SESSIONS).map<Result<WorkoutRepository.Page>, Result<WorkoutRepository.Page>?> { it }.onStart { emit(null) },
    ) { draft, calendar, recent, sessions ->
        HomeUiState(
            draft = draft,
            calendar = calendar?.getOrNull(),
            recentExercises = recent.getOrDefault(emptyList()),
            recentSessions = sessions?.getOrNull()?.sessions,
            error = listOf(calendar, sessions).firstNotNullOfOrNull { it?.exceptionOrNull() }?.let { "Couldn't load your training history." },
        )
    }.combine(
        combine(
            home.observeWeeklyTargets().onStart { emit(Result.success(emptyList())) },
            home.observeMuscleUsageSummary().onStart { emit(Result.success(emptyList())) },
            home.observeActivityFeed().onStart { emit(Result.success(emptyList())) },
            home.observeLeaderboard().onStart { emit(Result.success(emptyList())) },
        ) { targets, muscles, activity, leaderboard ->
            data class Secondary(
                val targets: Result<List<WeeklyTarget>>,
                val muscles: Result<List<MuscleUsageItem>>,
                val activity: Result<List<CommunityActivity>>,
                val leaderboard: Result<List<space.sgym.core.model.LeaderboardEntry>>,
            )
            Secondary(targets, muscles, activity, leaderboard)
        },
    ) { state, secondary ->
        state.copy(
            weeklyTargets = secondary.targets.getOrDefault(emptyList()),
            muscleUsage = secondary.muscles.getOrDefault(emptyList()),
            activity = secondary.activity.getOrDefault(emptyList()),
            ranks = secondary.leaderboard.getOrDefault(emptyList())
                .mapNotNull { entry -> entry.rank?.takeIf { it in 1..5 }?.let { entry.userId to it } }
                .toMap(),
        )
    }.combine(deletion.hiddenIds) { state, hidden ->
        // Leave out workouts waiting on their Undo window.
        state.copy(recentSessions = state.recentSessions?.filterNot { it.id in hidden })
    }.stateIn(viewModelScope, SharingStarted.Lazily, HomeUiState())

    fun observeMuscleUsageForWeek(week: LocalDate) = home.observeMuscleUsageForWeek(week)

    var isStarting by mutableStateOf(false)
        private set

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()
    private val _openWorkout = Channel<Unit>(Channel.CONFLATED)
    val openWorkout = _openWorkout.receiveAsFlow()

    fun startOrResume(exercise: Exercise? = null) {
        if (isStarting) return
        if (workout.draft.value != null) {
            exercise?.let(workout::addExercise)
            _openWorkout.trySend(Unit)
            return
        }
        isStarting = true
        viewModelScope.launch {
            workout.start()
                .onSuccess {
                    exercise?.let(workout::addExercise)
                    _openWorkout.send(Unit)
                }
                .onFailure { _messages.send(it.message ?: "Couldn't start a workout.") }
            isStarting = false
        }
    }

    fun deleteSession(sessionId: String) = deletion.schedule(sessionId)

    fun undoDeleteSession() = deletion.undo()

    private companion object {
        const val RECENT_SESSIONS = 5
        const val RECENT_EXERCISES = 12
    }
}
