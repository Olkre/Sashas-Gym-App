package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.ConnectionUser

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ConnectionsScreen(
    onBack: () -> Unit,
    onOpenMember: (String) -> Unit = {},
    viewModel: ConnectionsViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }

    LaunchedEffect(state.message) {
        state.message?.let {
            snackbar.showSnackbar(it)
            viewModel.clearMessage()
        }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text("Connections") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            val tabs = listOf(ConnectionsTab.FOLLOWERS to "Followers", ConnectionsTab.FOLLOWING to "Following")
            PrimaryTabRow(selectedTabIndex = state.tab.ordinal) {
                tabs.forEach { (tab, title) ->
                    Tab(
                        selected = state.tab == tab,
                        onClick = { viewModel.selectTab(tab) },
                        text = {
                            val count = if (tab == ConnectionsTab.FOLLOWERS) state.followers.size else state.following.size
                            Text(if (state.loading) title else "$title ($count)")
                        },
                    )
                }
            }

            if (state.loading) {
                LoadingState()
                return@Column
            }

            val currentList = if (state.tab == ConnectionsTab.FOLLOWERS) state.followers else state.following

            if (currentList.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(24.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        if (state.tab == ConnectionsTab.FOLLOWERS) "No followers yet." else "You aren't following anyone yet.",
                        style = MaterialTheme.typography.bodyLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            } else {
                LazyColumn(modifier = Modifier.fillMaxSize()) {
                    items(currentList, key = { it.userId }) { user ->
                        ConnectionUserRow(
                            user = user,
                            isFollowingTab = state.tab == ConnectionsTab.FOLLOWING,
                            onOpenMember = { onOpenMember(user.userId) },
                            onUnfollow = { viewModel.unfollow(user.userId) },
                            onRemoveFollower = { viewModel.removeFollower(user.userId) },
                        )
                        HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun ConnectionUserRow(
    user: ConnectionUser,
    isFollowingTab: Boolean,
    onOpenMember: () -> Unit,
    onUnfollow: () -> Unit,
    onRemoveFollower: () -> Unit,
) {
    ListItem(
        modifier = Modifier.clickable(onClick = onOpenMember),
        leadingContent = {
            Avatar(name = user.name, imageUrl = user.imageUrl, size = 44.dp)
        },
        headlineContent = { Text(user.name) },
        supportingContent = {
            if (user.isFollowedBy && !isFollowingTab) {
                Text("Follows you", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
            } else if (user.isFollowing && isFollowingTab) {
                Text("Following", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        trailingContent = {
            if (isFollowingTab) {
                OutlinedButton(onClick = onUnfollow) {
                    Text("Unfollow")
                }
            } else {
                OutlinedButton(onClick = onRemoveFollower) {
                    Text("Remove")
                }
            }
        },
    )
}
