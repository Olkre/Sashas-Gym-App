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
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.ThousandClubData
import space.sgym.core.model.WeightUnit

data class ThousandClubUiState(
    val loading: Boolean = true,
    val data: ThousandClubData = ThousandClubData(),
    val useEstimated: Boolean = true,
    val unit: WeightUnit = WeightUnit.LB,
    val error: String? = null,
    val rankings: List<space.sgym.core.model.ThousandClubRanking> = emptyList(),
    val rankingLoading: Boolean = true,
    val rankingError: String? = null,
)

@HiltViewModel
class ThousandClubViewModel @Inject constructor(
    private val settings: SettingsRepository,
) : ViewModel() {

    private val _data = MutableStateFlow(ThousandClubData())
    private val _loading = MutableStateFlow(true)
    private val _useEstimated = MutableStateFlow(true)
    private val _error = MutableStateFlow<String?>(null)
    private val _rankings = MutableStateFlow<List<space.sgym.core.model.ThousandClubRanking>>(emptyList())
    private val _rankingLoading = MutableStateFlow(true)
    private val _rankingError = MutableStateFlow<String?>(null)
    private var rankingJob: kotlinx.coroutines.Job? = null
    private var rankingRequest = 0

    private val baseState = combine(
        _data,
        _loading,
        _useEstimated,
        settings.weightUnit,
        _error,
    ) { data, loading, useEstimated, unit, error ->
        ThousandClubUiState(
            loading = loading,
            data = data,
            useEstimated = useEstimated,
            unit = unit,
            error = error,
        )
    }
    val uiState: StateFlow<ThousandClubUiState> = combine(baseState, _rankings, _rankingLoading, _rankingError) { base, rankings, loading, error ->
        base.copy(rankings = rankings, rankingLoading = loading, rankingError = error)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), ThousandClubUiState())

    init {
        load()
        loadRankings()
    }

    fun toggleEstimate(value: Boolean) {
        _useEstimated.value = value
        loadRankings()
    }

    fun loadRankings() {
        rankingJob?.cancel()
        val request = ++rankingRequest
        val estimated = _useEstimated.value
        _rankingLoading.value = true
        _rankingError.value = null
        rankingJob = viewModelScope.launch {
            val result = settings.getThousandClubLeaderboard(estimated)
            if (request != rankingRequest) return@launch
            result.onSuccess { _rankings.value = it }
                .onFailure { _rankingError.value = it.message ?: "Couldn't load the leaderboard." }
            _rankingLoading.value = false
        }
    }

    fun load() {
        _loading.value = true
        _error.value = null
        viewModelScope.launch {
            settings.getThousandClub()
                .onSuccess {
                    _data.value = it
                    _loading.value = false
                }
                .onFailure {
                    _error.value = it.message ?: "Couldn't load 1000 club data."
                    _loading.value = false
                }
        }
    }
}
