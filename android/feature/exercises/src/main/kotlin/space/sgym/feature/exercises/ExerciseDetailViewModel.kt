package space.sgym.feature.exercises

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.LeaderboardPerformer
import space.sgym.core.model.WeightUnit

data class ExerciseDetailUiState(
    val exercise: Exercise? = null,
    val progress: ExerciseProgress? = null,
    val progressLoading: Boolean = true,
    val progressError: String? = null,
    val unit: WeightUnit = WeightUnit.LB,
    /** Null while loading; empty when nobody has logged it yet. */
    val leaderboard: List<LeaderboardPerformer>? = null,
    val leaderboardError: Boolean = false,
)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel(assistedFactory = ExerciseDetailViewModel.Factory::class)
class ExerciseDetailViewModel @AssistedInject constructor(
    @Assisted exerciseId: String,
    repository: ExerciseRepository,
    settings: SettingsRepository,
    auth: AuthRepository,
    home: HomeRepository,
) : ViewModel() {

    private val historyLimit = MutableStateFlow(30)

    val uiState: StateFlow<ExerciseDetailUiState> = combine(
        repository.observeExercise(exerciseId),
        historyLimit.flatMapLatest { limit ->
            repository.observeProgress(exerciseId, limit).onStart { emit(Result.success(null)) }
        },
        settings.weightUnit,
        repository.observeLeaderboard(exerciseId)
            .map<Result<List<LeaderboardPerformer>>, Result<List<LeaderboardPerformer>>?> { it }
            .onStart { emit(null) },
    ) { exercise, progress, unit, board ->
        ExerciseDetailUiState(
            leaderboard = board?.getOrNull(),
            leaderboardError = board?.isFailure == true,
            exercise = exercise,
            progress = progress.getOrNull(),
            progressLoading = progress.isSuccess && progress.getOrNull() == null,
            progressError = progress.exceptionOrNull()?.let { "Couldn't load your history." },
            unit = unit,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), ExerciseDetailUiState())

    /** Sex category and body weight for Strength percentile; only collected while that sheet is open. */
    internal val percentileProfile: StateFlow<PercentileProfile> = combine(
        auth.observeMe().onStart { emit(null) },
        home.observeBodyWeight(limit = 1).onStart { emit(Result.success(emptyList())) },
    ) { me, weight -> PercentileProfile.from(me?.gender, weight.getOrNull().orEmpty()) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), PercentileProfile())

    fun loadMoreHistory() {
        historyLimit.value += 20
    }

    @AssistedFactory
    interface Factory {
        fun create(exerciseId: String): ExerciseDetailViewModel
    }
}
