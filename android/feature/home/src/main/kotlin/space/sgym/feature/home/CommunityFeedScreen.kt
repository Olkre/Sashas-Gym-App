package space.sgym.feature.home

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.text.DateFormat
import java.util.Date
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import space.sgym.core.data.CommunityFeedPost
import space.sgym.core.data.CommunityFeedRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.WorkoutReaction
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.FastIcons
import space.sgym.core.model.WeightUnit

@HiltViewModel
class CommunityFeedViewModel @Inject constructor(
    private val feed: CommunityFeedRepository,
    settings: SettingsRepository,
) : ViewModel() {
    val weightUnit = settings.weightUnit
    var posts by mutableStateOf<List<CommunityFeedPost>>(emptyList())
        private set
    var finished by mutableStateOf(false)
        private set
    var loading by mutableStateOf(false)
        private set
    var loadFailed by mutableStateOf(false)
        private set
    var pending by mutableStateOf(emptySet<String>())
        private set
    var failedReaction by mutableStateOf<String?>(null)
        private set
    private var cursor: String? = null

    fun load(refresh: Boolean = false) {
        if (loading) return
        if (refresh) cursor = null
        val requestedCursor = cursor
        loading = true
        loadFailed = false
        viewModelScope.launch {
            try {
                val page = feed.load(requestedCursor)
                posts = ((if (requestedCursor == null) emptyList() else posts) + page.page).distinctBy { it.id }
                cursor = page.continueCursor
                finished = page.isDone
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                loadFailed = true
            } finally {
                loading = false
            }
        }
    }

    fun react(post: CommunityFeedPost, reaction: WorkoutReaction) {
        if (post.id in pending) return
        pending = pending + post.id
        failedReaction = null
        viewModelScope.launch {
            try {
                val updated = feed.react(post.id, reaction.takeUnless { it == post.myReaction })
                posts = posts.map { if (it.id == post.id) it.copy(counts = updated.counts, myReaction = updated.myReaction) else it }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                failedReaction = post.id
            } finally {
                pending = pending - post.id
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CommunityFeedScreen(
    onBack: () -> Unit,
    onOpenMember: (String) -> Unit,
    onOpenLeaderboard: () -> Unit,
    viewModel: CommunityFeedViewModel = hiltViewModel(),
) {
    val unit by viewModel.weightUnit.collectAsStateWithLifecycle(initialValue = WeightUnit.LB)
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { viewModel.load(refresh = true) }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Community feed") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
                actions = { TextButton(onClick = onOpenLeaderboard) { Text("Leaderboard") } },
            )
        },
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            items(viewModel.posts, key = { it.id }) { post ->
                FeedCard(
                    post, unit, post.id in viewModel.pending, post.id == viewModel.failedReaction,
                    onOpenMember = { onOpenMember(post.userId) },
                    onReact = { viewModel.react(post, it) },
                )
            }
            item {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    when {
                        viewModel.loading -> CircularProgressIndicator(Modifier.padding(12.dp))
                        viewModel.loadFailed -> {
                            Text("Couldn’t load community workouts.")
                            TextButton(onClick = { viewModel.load() }) { Text("Retry") }
                        }
                        !viewModel.finished -> TextButton(onClick = { viewModel.load() }) { Text("Load more workouts") }
                        viewModel.posts.isEmpty() -> Text("No community workouts yet")
                    }
                    if (!viewModel.loading) TextButton(onClick = { viewModel.load(refresh = true) }) { Text("Refresh feed") }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FeedCard(
    post: CommunityFeedPost,
    unit: WeightUnit,
    pending: Boolean,
    failed: Boolean,
    onOpenMember: () -> Unit,
    onReact: (WorkoutReaction) -> Unit,
) {
    val secondary = MaterialTheme.colorScheme.onSurfaceVariant
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                Modifier.clickable(onClick = onOpenMember),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Avatar(post.userName, post.userImageUrl, size = 42.dp)
                Column {
                    Text(post.userName, fontWeight = FontWeight.SemiBold)
                    Text(DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(post.startedAt.toLong())),
                        style = MaterialTheme.typography.bodySmall, color = secondary)
                }
            }
            Text(post.title ?: "Workout", style = MaterialTheme.typography.titleLarge)
            val exerciseCount = post.exercisesCount.toInt()
            val setCount = post.setsCount.toInt()
            val exercises = if (exerciseCount == 1) "exercise" else "exercises"
            val sets = if (setCount == 1) "set" else "sets"
            val duration = post.durationMinutes?.let { " · ${it.toInt()} min" }.orEmpty()
            Text("$exerciseCount $exercises · $setCount $sets$duration", color = secondary)
            if (post.exerciseNames.isNotEmpty()) Text(post.exerciseNames.joinToString(" · "))
            if (post.records.isNotEmpty()) {
                Text(if (post.recentRecords) "Recent bests" else "Personal records", fontWeight = FontWeight.SemiBold)
                for (record in post.records) {
                    val kind = if (record.kind == "weight") "Weight" else "Reps"
                    Text("${record.exerciseName} · ${unit.format(record.weightLb)} × ${record.reps.toInt()} · $kind",
                        style = MaterialTheme.typography.bodyMedium, color = secondary)
                }
            }
            if (post.canReact || post.counts.values.any { it > 0 }) {
                HorizontalDivider()
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for (reaction in WorkoutReaction.entries) {
                        val label = when (reaction) {
                            WorkoutReaction.LIKE -> "Like"
                            WorkoutReaction.STRONG -> "💪 Strong"
                            WorkoutReaction.FIRE -> "Fire"
                        }
                        val icon = when (reaction) {
                            WorkoutReaction.LIKE -> FastIcons.Heart
                            WorkoutReaction.STRONG -> null
                            WorkoutReaction.FIRE -> FastIcons.Flame
                        }
                        val count = post.counts[reaction.name.lowercase()]?.toInt() ?: 0
                        if (post.canReact) {
                            FilterChip(
                                selected = post.myReaction == reaction,
                                enabled = !pending,
                                onClick = { onReact(reaction) },
                                label = { Text(if (count > 0) "$label $count" else label) },
                                leadingIcon = if (icon != null) {
                                    { Icon(icon, contentDescription = null, modifier = Modifier.size(16.dp)) }
                                } else null,
                            )
                        } else if (count > 0) {
                            Row(
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                icon?.let { Icon(it, contentDescription = null, tint = secondary, modifier = Modifier.size(16.dp)) }
                                Text("$label $count", color = secondary)
                            }
                        }
                    }
                }
            }
            if (failed) Text("Couldn’t update your reaction. Try again.", color = MaterialTheme.colorScheme.error)
        }
    }
}
