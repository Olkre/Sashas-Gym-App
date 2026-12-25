package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.BlockedUser

private val BlockedDateFormatter = DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.getDefault())

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BlockedUsersScreen(
    onBack: () -> Unit,
    viewModel: BlockedUsersViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    var pendingUnblockUser by remember { mutableStateOf<BlockedUser?>(null) }

    LaunchedEffect(Unit) {
        viewModel.messages.collect { snackbar.showSnackbar(it) }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text("Blocked people") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            when {
                state.isLoading -> {
                    LoadingState()
                }
                state.users.isEmpty() -> {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = androidx.compose.foundation.layout.Arrangement.Center,
                    ) {
                        Icon(
                            imageVector = FastIcons.Person,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(64.dp),
                        )
                        Spacer(Modifier.height(16.dp))
                        Text(
                            text = "No blocked people",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            text = "People you block will appear here.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                else -> {
                    LazyColumn(modifier = Modifier.fillMaxSize()) {
                        items(state.users, key = { it.userId }) { user ->
                            val blockedDateStr = if (user.blockedAtMillis > 0) {
                                try {
                                    val date = Instant.ofEpochMilli(user.blockedAtMillis)
                                        .atZone(ZoneId.systemDefault())
                                        .toLocalDate()
                                    "Blocked ${date.format(BlockedDateFormatter)}"
                                } catch (_: Exception) {
                                    null
                                }
                            } else null

                            val isUnblocking = state.unblockingUserId == user.userId

                            ListItem(
                                leadingContent = {
                                    Avatar(name = user.name, imageUrl = user.imageUrl, size = 44.dp)
                                },
                                headlineContent = {
                                    Text(user.name, fontWeight = FontWeight.SemiBold)
                                },
                                supportingContent = blockedDateStr?.let {
                                    { Text(it, style = MaterialTheme.typography.bodySmall) }
                                },
                                trailingContent = {
                                    if (isUnblocking) {
                                        CircularProgressIndicator(modifier = Modifier.size(24.dp), strokeWidth = 2.dp)
                                    } else {
                                        OutlinedButton(onClick = { pendingUnblockUser = user }) {
                                            Text("Unblock")
                                        }
                                    }
                                },
                            )
                            HorizontalDivider(modifier = Modifier.padding(horizontal = 16.dp))
                        }
                    }
                }
            }
        }
    }

    val userToUnblock = pendingUnblockUser
    if (userToUnblock != null) {
        AlertDialog(
            onDismissRequest = { pendingUnblockUser = null },
            title = { Text("Unblock ${userToUnblock.name}?") },
            text = { Text("You may see each other in community activity again.") },
            confirmButton = {
                TextButton(
                    onClick = {
                        viewModel.unblockUser(userToUnblock)
                        pendingUnblockUser = null
                    },
                ) {
                    Text("Unblock")
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingUnblockUser = null }) {
                    Text("Cancel")
                }
            },
        )
    }
}
