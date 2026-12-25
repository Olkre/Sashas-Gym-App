package space.sgym.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import space.sgym.core.data.BadgeRepository
import space.sgym.core.model.BadgeList
import space.sgym.core.model.EarnedBadge

data class BadgesUiState(
    val loading: Boolean = true,
    val list: BadgeList? = null,
    val error: String? = null,
)

@HiltViewModel
class BadgesViewModel @Inject constructor(
    private val badges: BadgeRepository,
) : ViewModel() {
    private val _state = MutableStateFlow(BadgesUiState())
    val state: StateFlow<BadgesUiState> = _state

    init { load() }

    fun load() {
        _state.update { it.copy(loading = true) }
        viewModelScope.launch {
            badges.load(java.util.TimeZone.getDefault().id)
                .onSuccess { list ->
                    _state.value = BadgesUiState(loading = false, list = list)
                    // Opening Badges can award milestones from past workouts; celebrate them here.
                    badges.checkPending(initialDelayMillis = 300)
                }
                .onFailure { error -> _state.update { it.copy(loading = false, error = error.message) } }
        }
    }
}

/** App-level host for the badge congratulation, shown over whatever screen is up. */
@HiltViewModel
class BadgeCelebrationViewModel @Inject constructor(
    private val badges: BadgeRepository,
) : ViewModel() {
    val celebrations: StateFlow<List<EarnedBadge>> = badges.celebrations
    fun dismiss() = badges.markCelebrated()
}
