package space.sgym.feature.home

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Card
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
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
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.StateMessage
import space.sgym.core.designsystem.bodymap.BodyMapCard
import space.sgym.core.model.MemberRecentSession
import space.sgym.core.model.UserProfileOverview

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CommunityProfileScreen(
    userId: String,
    onBack: () -> Unit,
    onOpenSession: (String) -> Unit,
    viewModel: CommunityProfileViewModel = hiltViewModel<CommunityProfileViewModel, CommunityProfileViewModel.Factory>(
        key = userId,
    ) { it.create(userId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    var menuOpen by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) { viewModel.messages.collect { snackbar.showSnackbar(it) } }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = {
                    val title = (state as? CommunityProfileUiState.Loaded)?.profile?.name ?: "Member"
                    Text(title, maxLines = 1)
                },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
                actions = {
                    val loaded = (state as? CommunityProfileUiState.Loaded)?.profile
                    if (loaded != null && !loaded.isSelf) {
                        Box {
                            IconButton(onClick = { menuOpen = true }) {
                                Icon(FastIcons.Ellipsis, contentDescription = "Options")
                            }
                            DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                                DropdownMenuItem(
                                    text = { Text(if (loaded.isBlocked) "Unblock member" else "Block member") },
                                    onClick = {
                                        viewModel.toggleBlock(loaded)
                                        menuOpen = false
                                    },
                                )
                            }
                        }
                    }
                },
            )
        },
    ) { padding ->
        when (val s = state) {
            CommunityProfileUiState.Loading -> LoadingState(padding = padding)
            is CommunityProfileUiState.Error -> StateMessage(
                text = s.message,
                padding = padding,
                isError = true,
                actionLabel = "Back",
                onAction = onBack,
            )
            is CommunityProfileUiState.Loaded -> ProfileContent(
                profile = s.profile,
                onToggleFollow = { viewModel.toggleFollow(s.profile) },
                onOpenSession = onOpenSession,
                modifier = Modifier.padding(padding),
            )
        }
    }
}

@Composable
private fun ProfileContent(
    profile: UserProfileOverview,
    onToggleFollow: () -> Unit,
    onOpenSession: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    LazyColumn(
        modifier = modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        item {
            ProfileHeader(profile = profile, onToggleFollow = onToggleFollow)
        }

        if (profile.isBlocked) {
            item {
                Card(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text("Member Blocked", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                        Text(
                            "You have blocked this member. You will not see their activity.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        } else if (profile.isPrivate && !profile.isSelf) {
            item {
                Card(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp),
                ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Icon(FastIcons.Lock, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                        Text("This profile is private", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                        Text(
                            "Workouts, muscle stats, and activity are hidden by this member.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        } else {
            item {
                HighlightsCard(profile)
            }

            if (profile.weeklyMuscleUsage.isNotEmpty()) {
                item {
                    Text(
                        "Weekly Muscle Map",
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(horizontal = 16.dp),
                    )
                }
                item {
                    BodyMapCard(
                        rawItems = profile.weeklyMuscleUsage,
                        modifier = Modifier.padding(horizontal = 16.dp),
                        gender = space.sgym.core.model.BodyMapGender.fromProfile(profile.gender),
                    )
                }
            }

            if (profile.recentSessions.isNotEmpty()) {
                item {
                    Text(
                        "Recent Workouts",
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(horizontal = 16.dp),
                    )
                }
                items(profile.recentSessions, key = { it.id }) { session ->
                    MemberSessionCard(
                        session = session,
                        onClick = { onOpenSession(session.id) },
                        modifier = Modifier.padding(horizontal = 16.dp),
                    )
                }
            } else {
                item {
                    Text(
                        "No recent workouts shared.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 16.dp),
                    )
                }
            }
        }

        item { Spacer(Modifier.height(16.dp)) }
    }
}

@Composable
private fun ProfileHeader(
    profile: UserProfileOverview,
    onToggleFollow: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Avatar(name = profile.name, imageUrl = profile.imageUrl, size = 76.dp)

        Text(
            text = profile.name,
            style = MaterialTheme.typography.headlineSmall,
            fontWeight = FontWeight.Bold,
        )

        val relation = when {
            profile.isFriend -> "Friends"
            profile.isFollowedBy -> "Follows you"
            profile.isFollowing -> "Following"
            else -> null
        }
        if (relation != null) {
            Text(
                text = relation,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.primary,
                fontWeight = FontWeight.Medium,
            )
        }

        if (!profile.isSelf) {
            if (profile.isFollowing) {
                OutlinedButton(onClick = onToggleFollow) {
                    Text("Following")
                }
            } else {
                FilledTonalButton(onClick = onToggleFollow) {
                    Icon(FastIcons.PersonAdd, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(if (profile.isFollowedBy) "Follow back" else "Follow")
                }
            }
        }
    }
}

@Composable
private fun HighlightsCard(profile: UserProfileOverview) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        StatPill("Streak", "${profile.streak} d", Modifier.weight(1f))
        StatPill("Total", "${profile.totalSessions} workouts", Modifier.weight(1f))
        val activeMuscles = profile.weeklyMuscleUsage.count { it.sets > 0 }
        StatPill("Trained", "$activeMuscles muscles", Modifier.weight(1f))
    }
}

@Composable
private fun StatPill(label: String, value: String, modifier: Modifier = Modifier) {
    Card(modifier = modifier) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                text = value,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
            )
            Text(
                text = label,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun MemberSessionCard(
    session: MemberRecentSession,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val formatter = remember {
        DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault())
    }

    Card(
        modifier = modifier
            .fillMaxWidth()
            .clickable(onClick = onClick),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = session.title ?: formatter.format(session.startedAt),
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                )
                Text(
                    text = "${session.totalSets} sets",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.primary,
                    fontWeight = FontWeight.Medium,
                )
            }

            if (session.exerciseNames.isNotEmpty()) {
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    session.exerciseNames.take(4).forEach { name ->
                        AssistChip(
                            onClick = onClick,
                            label = { Text(name, maxLines = 1) },
                        )
                    }
                    if (session.exerciseNames.size > 4) {
                        AssistChip(
                            onClick = onClick,
                            label = { Text("+${session.exerciseNames.size - 4} more") },
                        )
                    }
                }
            }
        }
    }
}
