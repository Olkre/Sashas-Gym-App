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
import space.sgym.core.model.ConnectionUser

enum class ConnectionsTab { FOLLOWERS, FOLLOWING }

data class ConnectionsUiState(
    val tab: ConnectionsTab = ConnectionsTab.FOLLOWERS,
    val followers: List<ConnectionUser> = emptyList(),
    val following: List<ConnectionUser> = emptyList(),
    val loading: Boolean = true,
    val message: String? = null,
)

@HiltViewModel
class ConnectionsViewModel @Inject constructor(
    private val settings: SettingsRepository,
) : ViewModel() {

    private val _tab = MutableStateFlow(ConnectionsTab.FOLLOWERS)
    private val _followers = MutableStateFlow<List<ConnectionUser>>(emptyList())
    private val _following = MutableStateFlow<List<ConnectionUser>>(emptyList())
    private val _loading = MutableStateFlow(true)
    private val _message = MutableStateFlow<String?>(null)

    val uiState: StateFlow<ConnectionsUiState> = combine(
        _tab,
        _followers,
        _following,
        _loading,
        _message,
    ) { tab, followers, following, loading, message ->
        ConnectionsUiState(
            tab = tab,
            followers = followers,
            following = following,
            loading = loading,
            message = message,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), ConnectionsUiState())

    init {
        load()
    }

    fun selectTab(tab: ConnectionsTab) {
        _tab.value = tab
    }

    fun load() {
        _loading.value = true
        _message.value = null
        viewModelScope.launch {
            val f = settings.listConnections("followers")
            val ing = settings.listConnections("following")
            _followers.value = f.getOrDefault(emptyList())
            _following.value = ing.getOrDefault(emptyList())
            _loading.value = false
        }
    }

    fun unfollow(userId: String) {
        viewModelScope.launch {
            settings.unfollow(userId)
                .onSuccess {
                    _following.value = _following.value.filterNot { it.userId == userId }
                    _followers.value = _followers.value.map {
                        if (it.userId == userId) it.copy(isFollowing = false) else it
                    }
                }
                .onFailure { _message.value = it.message ?: "Couldn't unfollow." }
        }
    }

    fun removeFollower(userId: String) {
        viewModelScope.launch {
            settings.removeFollower(userId)
                .onSuccess {
                    _followers.value = _followers.value.filterNot { it.userId == userId }
                }
                .onFailure { _message.value = it.message ?: "Couldn't remove follower." }
        }
    }

    fun clearMessage() {
        _message.value = null
    }
}
