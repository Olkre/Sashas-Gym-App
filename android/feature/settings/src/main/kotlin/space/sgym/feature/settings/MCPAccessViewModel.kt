package space.sgym.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.CreatedMCPAccessToken
import space.sgym.core.model.MCPAccessToken

data class MCPAccessUiState(
    val tokens: List<MCPAccessToken> = emptyList(),
    val newlyCreatedToken: CreatedMCPAccessToken? = null,
    val isLoading: Boolean = false,
    val isCreating: Boolean = false,
)

@HiltViewModel
class MCPAccessViewModel @Inject constructor(
    private val settings: SettingsRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(MCPAccessUiState(isLoading = true))
    val uiState: StateFlow<MCPAccessUiState> = _uiState.asStateFlow()

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    init {
        loadTokens()
    }

    fun loadTokens() = viewModelScope.launch {
        _uiState.update { it.copy(isLoading = true) }
        settings.listMCPAccessTokens()
            .onSuccess { tokens ->
                _uiState.update { it.copy(tokens = tokens, isLoading = false) }
            }
            .onFailure { err ->
                _uiState.update { it.copy(isLoading = false) }
                _messages.send(err.message ?: "Couldn't load MCP tokens.")
            }
    }

    fun createToken(label: String? = null) = viewModelScope.launch {
        _uiState.update { it.copy(isCreating = true) }
        settings.createMCPAccessToken(label)
            .onSuccess { created ->
                _uiState.update {
                    it.copy(
                        newlyCreatedToken = created,
                        isCreating = false,
                    )
                }
                loadTokens()
            }
            .onFailure { err ->
                _uiState.update { it.copy(isCreating = false) }
                _messages.send(err.message ?: "Couldn't create MCP token.")
            }
    }

    fun revokeToken(tokenId: String) = viewModelScope.launch {
        settings.revokeMCPAccessToken(tokenId)
            .onSuccess {
                loadTokens()
            }
            .onFailure { err ->
                _messages.send(err.message ?: "Couldn't revoke token.")
            }
    }

    fun dismissNewToken() {
        _uiState.update { it.copy(newlyCreatedToken = null) }
    }
}
