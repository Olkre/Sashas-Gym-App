package space.sgym.feature.home

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.HomeRepository
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.StateMessage
import space.sgym.core.model.LeaderboardEntry

sealed interface LeaderboardUiState {
    data object Loading : LeaderboardUiState
    data class Error(val message: String) : LeaderboardUiState
    data class Loaded(val entries: List<LeaderboardEntry>) : LeaderboardUiState
}

@HiltViewModel
class LeaderboardViewModel @Inject constructor(private val home: HomeRepository) : ViewModel() {
    val state: StateFlow<LeaderboardUiState> = home.observeLeaderboard()
        .map { result ->
            result.fold(
                onSuccess = { LeaderboardUiState.Loaded(it) },
                onFailure = { LeaderboardUiState.Error("Couldn't load the leaderboard.") },
            )
        }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), LeaderboardUiState.Loading)

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    var pending by mutableStateOf<Set<String>>(emptySet())
        private set

    /** The live query updates the row once the server has the change. */
    fun toggleFollow(entry: LeaderboardEntry) {
        if (entry.userId in pending) return
        pending = pending + entry.userId
        viewModelScope.launch {
            home.setFollowing(entry.userId, follow = !entry.isFollowing)
                .onFailure { _messages.send(it.message ?: "Couldn't update who you follow.") }
            pending = pending - entry.userId
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LeaderboardScreen(
    onBack: () -> Unit,
    onOpenMember: (String) -> Unit = {},
    viewModel: LeaderboardViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(Unit) { viewModel.messages.collect { snackbar.showSnackbar(it) } }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text("Leaderboard") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
            )
        },
    ) { padding ->
        when (val s = state) {
            LeaderboardUiState.Loading -> LoadingState(padding = padding)
            is LeaderboardUiState.Error -> StateMessage(s.message, padding = padding, isError = true)
            is LeaderboardUiState.Loaded ->
                if (s.entries.isEmpty()) {
                    StateMessage("Follow friends to compare your week with theirs.", padding = padding)
                } else {
                    LazyColumn(Modifier.fillMaxSize().testTag("leaderboard"), contentPadding = padding) {
                        item {
                            Text(
                                "This week, ranked by workouts and sets.",
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                            )
                        }
                        items(s.entries, key = { it.userId }) { entry ->
                            LeaderboardRow(
                                entry = entry,
                                isPending = entry.userId in viewModel.pending,
                                onClick = { onOpenMember(entry.userId) },
                                onToggleFollow = { viewModel.toggleFollow(entry) },
                            )
                        }
                    }
                }
        }
    }
}

@Composable
private fun LeaderboardRow(
    entry: LeaderboardEntry,
    isPending: Boolean,
    onClick: () -> Unit = {},
    onToggleFollow: () -> Unit,
) {
    ListItem(
        modifier = Modifier.clickable(onClick = onClick),
        colors = ListItemDefaults.colors(
            containerColor = if (entry.isSelf) MaterialTheme.colorScheme.primary.copy(alpha = 0.08f) else MaterialTheme.colorScheme.surface,
        ),
        leadingContent = {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    entry.rank?.toString() ?: "–",
                    modifier = Modifier.width(24.dp),
                    textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = rankColor(entry.rank),
                )
                Avatar(entry.userName)
            }
        },
        headlineContent = { Text(if (entry.isSelf) "${entry.userName} (you)" else entry.userName, maxLines = 1) },
        supportingContent = {
            val parts = listOfNotNull(
                "${entry.sessionsCount} workout${if (entry.sessionsCount == 1) "" else "s"}",
                "${entry.setsCount} sets",
                entry.streak?.takeIf { it > 0 }?.let { "🔥 $it" },
            )
            Column {
                Text(parts.joinToString(" · "))
                if (entry.isFriend) Text("Friends", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
                else if (entry.isFollowedBy) Text("Follows you", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
            }
        },
        trailingContent = {
            if (!entry.isSelf) {
                Box {
                    if (entry.isFollowing) {
                        OutlinedButton(onClick = onToggleFollow, enabled = !isPending) { Text("Following") }
                    } else {
                        FilledTonalButton(onClick = onToggleFollow, enabled = !isPending) {
                            Text(if (entry.isFollowedBy) "Follow back" else "Follow")
                        }
                    }
                }
            }
        },
    )
}

@Composable
internal fun rankColor(rank: Int?) = when (rank) {
    1 -> androidx.compose.ui.graphics.Color(0xFFE0A100)
    2 -> androidx.compose.ui.graphics.Color(0xFF9AA3AD)
    3 -> androidx.compose.ui.graphics.Color(0xFFC0773C)
    else -> MaterialTheme.colorScheme.onSurfaceVariant
}
