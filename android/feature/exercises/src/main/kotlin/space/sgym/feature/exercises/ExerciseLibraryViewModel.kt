package space.sgym.feature.exercises

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.model.CatalogMuscleGroup
import space.sgym.core.model.CatalogQuery
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.SessionCatalog

data class LibraryUiState(
    val isLoading: Boolean = true,
    val exercises: List<Exercise> = emptyList(),
    val types: List<ExerciseType> = emptyList(),
)

@HiltViewModel
class ExerciseLibraryViewModel @Inject constructor(
    repository: ExerciseRepository,
    home: HomeRepository,
) : ViewModel() {

    var query by mutableStateOf("")
    var type by mutableStateOf<ExerciseType?>(null)
    var muscle by mutableStateOf<CatalogMuscleGroup?>(null)

    fun clearFilter() {
        type = null
        muscle = null
    }

    @OptIn(FlowPreview::class)
    val uiState: StateFlow<LibraryUiState> = combine(
        repository.observeExercises(),
        snapshotFlow { query }.debounce(120),
        snapshotFlow { type to muscle },
        home.observeRecentExercisesWithin(days = 90)
            .map { result -> result.getOrDefault(emptyList()).associate { it.id to it.lastUsedAt.toEpochMilli() } }
            .onStart { emit(emptyMap()) },
    ) { all, query, (type, muscle), lastUsed ->
        LibraryUiState(
            isLoading = all.isEmpty(),
            exercises = SessionCatalog.rank(all, CatalogQuery(query, type, muscle), lastUsed),
            types = SessionCatalog.types(all, keeping = type),
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), LibraryUiState())
}
