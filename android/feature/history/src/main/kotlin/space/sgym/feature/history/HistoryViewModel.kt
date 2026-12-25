package space.sgym.feature.history

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.util.UUID
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.SessionDeletionUndo
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.model.WorkoutDraft
import space.sgym.core.model.WorkoutPlan
import space.sgym.core.model.WorkoutPlanSummary
import space.sgym.core.model.WorkoutSummary

enum class HistoryTab { WORKOUTS, PLANS }

sealed interface HistoryUiState {
    data object Loading : HistoryUiState
    data class Ready(val sessions: List<WorkoutSummary>, val canLoadMore: Boolean) : HistoryUiState
    data class Error(val message: String) : HistoryUiState
}

@HiltViewModel
class HistoryViewModel @Inject constructor(
    private val repository: WorkoutRepository,
    private val workout: ActiveWorkoutRepository,
    private val exercises: ExerciseRepository,
    deletion: SessionDeletionUndo,
) : ViewModel() {
    private val limit = MutableStateFlow(PAGE)
    val selectedTab = MutableStateFlow(HistoryTab.WORKOUTS)

    private val _selectedPlan = MutableStateFlow<WorkoutPlan?>(null)
    val selectedPlan: StateFlow<WorkoutPlan?> = _selectedPlan.asStateFlow()

    private val _isLoadingPlan = MutableStateFlow(false)
    val isLoadingPlan: StateFlow<Boolean> = _isLoadingPlan.asStateFlow()

    private val _isDeletingPlan = MutableStateFlow(false)
    val isDeletingPlan: StateFlow<Boolean> = _isDeletingPlan.asStateFlow()

    val activeWorkout: StateFlow<WorkoutDraft?> = workout.draft

    val plans: StateFlow<List<WorkoutPlanSummary>> = repository.observePlans(50)
        .combine(MutableStateFlow(Unit)) { result, _ ->
            result.getOrDefault(emptyList())
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    @OptIn(ExperimentalCoroutinesApi::class)
    val uiState: StateFlow<HistoryUiState> = limit.flatMapLatest { repository.observeHistory(it) }
        .combine(deletion.hiddenIds) { result, hidden ->
            result.fold(
                onSuccess = { page -> HistoryUiState.Ready(page.sessions.filterNot { it.id in hidden }, !page.isDone) },
                onFailure = { HistoryUiState.Error("Couldn't load your workouts.") },
            )
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), HistoryUiState.Loading)

    private var didInitializeTab = false

    fun initializeTab(tab: HistoryTab) {
        if (didInitializeTab) return
        didInitializeTab = true
        selectTab(tab)
    }

    fun selectTab(tab: HistoryTab) {
        selectedTab.value = tab
    }

    fun loadMore() {
        limit.value += PAGE
    }

    fun openPlan(planId: String) {
        viewModelScope.launch {
            _isLoadingPlan.value = true
            try {
                val plan = repository.getPlan(planId).getOrNull()
                _selectedPlan.value = plan
            } finally {
                _isLoadingPlan.value = false
            }
        }
    }

    fun dismissPlan() {
        _selectedPlan.value = null
    }

    fun deletePlan(plan: WorkoutPlan, onComplete: (Result<String>) -> Unit) =
        deletePlanSummary(plan.id, onComplete)

    fun deletePlanSummary(planId: String, onComplete: (Result<String>) -> Unit) {
        if (_isDeletingPlan.value) return
        _isDeletingPlan.value = true
        viewModelScope.launch {
            val token = UUID.randomUUID().toString()
            try {
                val result = repository.deletePlan(planId, token)
                if (result.isSuccess) dismissPlan()
                onComplete(result.map { token })
            } finally {
                _isDeletingPlan.value = false
            }
        }
    }

    suspend fun restorePlan(planId: String, token: String): Result<Unit> =
        repository.restorePlan(planId, token)

    fun importPlan(plan: WorkoutPlan, onComplete: (List<String>) -> Unit) {
        viewModelScope.launch {
            val catalog = exercises.observeExercises().first()
            val skipped = workout.importPlan(plan, catalog)
            _selectedPlan.value = null
            onComplete(skipped)
        }
    }

    private companion object {
        const val PAGE = 30
    }
}
