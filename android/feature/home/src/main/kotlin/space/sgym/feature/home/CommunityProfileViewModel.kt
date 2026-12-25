package space.sgym.feature.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.HomeRepository
import space.sgym.core.model.UserProfileOverview

sealed interface CommunityProfileUiState {
    data object Loading : CommunityProfileUiState
    data class Error(val message: String) : CommunityProfileUiState
    data class Loaded(val profile: UserProfileOverview) : CommunityProfileUiState
}

@HiltViewModel(assistedFactory = CommunityProfileViewModel.Factory::class)
class CommunityProfileViewModel @AssistedInject constructor(
    @Assisted val userId: String,
    private val home: HomeRepository,
) : ViewModel() {

    val uiState: StateFlow<CommunityProfileUiState> = home.observeUserProfile(userId)
        .map { result ->
            result.fold(
                onSuccess = { CommunityProfileUiState.Loaded(it) },
                onFailure = { CommunityProfileUiState.Error("Couldn't load member profile.") },
            )
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), CommunityProfileUiState.Loading)

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    fun toggleFollow(current: UserProfileOverview) = viewModelScope.launch {
        home.setFollowing(current.userId, follow = !current.isFollowing)
            .onFailure { _messages.send(it.message ?: "Couldn't update follow status.") }
    }

    fun toggleBlock(current: UserProfileOverview) = viewModelScope.launch {
        val result = if (current.isBlocked) home.unblockUser(current.userId) else home.blockUser(current.userId)
        result.onFailure { _messages.send(it.message ?: "Couldn't update block status.") }
    }

    @AssistedFactory
    interface Factory {
        fun create(userId: String): CommunityProfileViewModel
    }
}
