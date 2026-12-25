package space.sgym.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.MuscleCategory

data class TargetRow(
    val categoryId: String,
    val categoryName: String,
    val targetSets: Int,
)

data class WeeklyTargetsUiState(
    val loading: Boolean = true,
    val targets: List<TargetRow> = emptyList(),
    val isSaving: Boolean = false,
    val message: String? = null,
    val saved: Boolean = false,
)

@HiltViewModel
class WeeklyTargetsViewModel @Inject constructor(
    private val settings: SettingsRepository,
    private val home: HomeRepository,
) : ViewModel() {

    private val _targets = MutableStateFlow<List<TargetRow>>(emptyList())
    private val _isSaving = MutableStateFlow(false)
    private val _message = MutableStateFlow<String?>(null)
    private val _saved = MutableStateFlow(false)
    private val _loading = MutableStateFlow(true)

    val uiState: StateFlow<WeeklyTargetsUiState> = combine(
        _targets,
        _isSaving,
        _message,
        _saved,
        _loading,
    ) { targets, isSaving, message, saved, loading ->
        WeeklyTargetsUiState(
            loading = loading,
            targets = targets,
            isSaving = isSaving,
            message = message,
            saved = saved,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), WeeklyTargetsUiState())

    init {
        viewModelScope.launch {
            val categoriesResult = settings.listMuscleCategories()
            val categories = categoriesResult.getOrDefault(emptyList())

            home.observeWeeklyTargets().collect { result ->
                val currentTargets = result.getOrNull().orEmpty()
                val targetMap = currentTargets.associate { it.name to it.targetSets }

                val rows = categories.map { cat ->
                    TargetRow(
                        categoryId = cat.id,
                        categoryName = cat.name,
                        targetSets = targetMap[cat.name] ?: 0,
                    )
                }
                _targets.value = rows
                _loading.value = false
            }
        }
    }

    fun updateTarget(categoryId: String, delta: Int) {
        _targets.value = _targets.value.map { row ->
            if (row.categoryId == categoryId) {
                row.copy(targetSets = (row.targetSets + delta).coerceIn(0, 40))
            } else row
        }
    }

    fun save() {
        if (_isSaving.value) return
        _isSaving.value = true
        _message.value = null
        val payload = _targets.value.map { it.categoryId to it.targetSets }
        viewModelScope.launch {
            settings.setWeeklyTargets(payload)
                .onSuccess {
                    _isSaving.value = false
                    _saved.value = true
                }
                .onFailure {
                    _isSaving.value = false
                    _message.value = it.message ?: "Couldn't save targets."
                }
        }
    }

    fun clearMessage() {
        _message.value = null
    }
}
