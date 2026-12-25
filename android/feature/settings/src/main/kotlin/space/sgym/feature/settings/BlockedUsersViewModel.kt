package space.sgym.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.BlockedUser

data class BlockedUsersUiState(
    val users: List<BlockedUser> = emptyList(),
    val isLoading: Boolean = true,
    val unblockingUserId: String? = null,
)

@HiltViewModel
class BlockedUsersViewModel @Inject constructor(
    private val settings: SettingsRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(BlockedUsersUiState())
    val uiState = _uiState.asStateFlow()

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    init {
        refresh()
    }

    fun refresh() = viewModelScope.launch {
        _uiState.value = _uiState.value.copy(isLoading = true)
        settings.listBlockedUsers()
            .onSuccess { users ->
                _uiState.value = _uiState.value.copy(users = users, isLoading = false)
            }
            .onFailure { error ->
                _uiState.value = _uiState.value.copy(isLoading = false)
                _messages.send(error.message ?: "Couldn't load blocked people.")
            }
    }

    fun unblockUser(user: BlockedUser) = viewModelScope.launch {
        _uiState.value = _uiState.value.copy(unblockingUserId = user.userId)
        settings.unblockUser(user.userId)
            .onSuccess {
                _uiState.value = _uiState.value.copy(
                    users = _uiState.value.users.filterNot { it.userId == user.userId },
                    unblockingUserId = null,
                )
                _messages.send("${user.name} unblocked.")
            }
            .onFailure { error ->
                _uiState.value = _uiState.value.copy(unblockingUserId = null)
                _messages.send(error.message ?: "Couldn't unblock user.")
            }
    }
}
