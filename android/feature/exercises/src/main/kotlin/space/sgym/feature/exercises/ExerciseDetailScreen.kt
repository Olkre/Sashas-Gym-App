package space.sgym.feature.exercises

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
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
import java.time.format.FormatStyle
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.bodymap.BodyMapCard
import space.sgym.core.designsystem.chart.ExerciseHistoryChart
import space.sgym.core.designsystem.isUkrainianLocale
import space.sgym.core.designsystem.subtitle
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.WeightUnit

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ExerciseDetailScreen(
    exerciseId: String,
    onBack: () -> Unit,
    onEdit: () -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenMember: (String) -> Unit = {},
    viewModel: ExerciseDetailViewModel =
        hiltViewModel<ExerciseDetailViewModel, ExerciseDetailViewModel.Factory>(key = exerciseId) { it.create(exerciseId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    var showsPercentile by remember(exerciseId) { mutableStateOf(false) }
    val dates = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault()) }
    val uk = isUkrainianLocale()
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(state.exercise?.displayName(uk).orEmpty(), maxLines = 1) },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
                actions = {
                    IconButton(onClick = onEdit) { Icon(FastIcons.Pencil, contentDescription = "Edit exercise") }
                },
            )
        },
    ) { padding ->
        val exercise = state.exercise ?: return@Scaffold LoadingState(padding = padding)
        val lift = remember(exercise) { LiftPercentile.forExercise(exercise.name, exercise.type.wire) }
        if (lift != null && showsPercentile) {
            val recentSets = remember(state.progress) { state.progress?.history.orEmpty().take(24).flatMap { it.sets } }
            val profile by viewModel.percentileProfile.collectAsStateWithLifecycle()
            LiftPercentileDialog(lift, exercise.name, state.unit, recentSets, profile, onDismiss = { showsPercentile = false })
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = padding) {
            item {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    ExerciseBadge(
                        name = exercise.name,
                        icon = exercise.icon,
                        type = exercise.type.wire,
                        size = 64.dp,
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Text(exercise.subtitle(), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        exercise.displayDescription(uk)?.takeIf { it.isNotBlank() }?.let {
                            Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
            if (lift != null) {
                item {
                    TextButton(onClick = { showsPercentile = true }, modifier = Modifier.padding(horizontal = 12.dp)) {
                        Text("Strength percentile")
                    }
                }
            }
            if (exercise.muscles.isNotEmpty()) {
                item { SectionTitle("Muscles") }
                item {
                    val mapItems = remember(exercise.muscles) {
                        exercise.muscles.map {
                            val weight = (it.percent / 10.0).coerceAtLeast(0.5)
                            MuscleUsageItem(name = it.name, sets = weight.toInt().coerceAtLeast(1), activationWeightedSets = weight)
                        }
                    }
                    BodyMapCard(
                        rawItems = mapItems,
                        periodLabel = "Muscle activation",
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp),
                    )
                }
                items(exercise.muscles.sortedByDescending { it.percent }, key = { it.muscleGroupId }) { muscle ->
                    Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
                        Text(muscle.name, style = MaterialTheme.typography.bodyMedium)
                        LinearProgressIndicator(
                            progress = { (muscle.percent / 100.0).toFloat().coerceIn(0f, 1f) },
                            modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
                        )
                    }
                }
            }
            item { SectionTitle("Your progress") }
            val progress = state.progress
            when {
                state.progressError != null -> item { Text(state.progressError!!, Modifier.padding(16.dp), color = MaterialTheme.colorScheme.error) }
                progress == null -> item { Text("Loading…", Modifier.padding(16.dp)) }
                progress.totalSessions == 0 -> item {
                    Text("You haven't logged this exercise yet.", Modifier.padding(16.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                else -> {
                    item {
                        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            StatCard("Sessions", progress.totalSessions.toString(), Modifier.weight(1f))
                            StatCard("Sets", progress.totalSets.toString(), Modifier.weight(1f))
                            StatCard("Best", progress.best?.metrics?.format(state.unit) ?: "—", Modifier.weight(1.4f))
                        }
                    }
                    if (progress.history.isNotEmpty()) {
                        item {
                            SectionTitle("Previously")
                        }
                        item {
                            ExerciseHistoryChart(
                                exerciseType = exercise.type,
                                progress = progress,
                                unit = state.unit,
                                modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                            )
                        }
                        item { SectionTitle("History") }
                        items(progress.history, key = { it.sessionId }) { entry ->
                            Card(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp, vertical = 4.dp)
                                    .clickable { onOpenSession(entry.sessionId) },
                                colors = CardDefaults.cardColors(
                                    containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f),
                                ),
                            ) {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(14.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Column(
                                        modifier = Modifier.weight(1f),
                                        verticalArrangement = Arrangement.spacedBy(4.dp),
                                    ) {
                                        Text(
                                            text = dates.format(entry.date),
                                            style = MaterialTheme.typography.labelMedium,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                        Text(
                                            text = entry.sets.joinToString("  •  ") { it.format(state.unit) },
                                            style = MaterialTheme.typography.bodyMedium,
                                            fontWeight = FontWeight.Medium,
                                        )
                                    }
                                    Icon(
                                        imageVector = FastIcons.ChevronRight,
                                        contentDescription = "Open session",
                                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }
                        }
                        if (progress.hasMoreHistory) {
                            item {
                                TextButton(
                                    onClick = viewModel::loadMoreHistory,
                                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
                                ) { Text("Load more") }
                            }
                        }
                    }
                }
            }
            item { SectionTitle("Exercise Leaderboard") }
            item {
                ExerciseLeaderboard(
                    performers = state.leaderboard,
                    failed = state.leaderboardError,
                    unit = state.unit,
                    onOpenMember = onOpenMember,
                    modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp),
                )
            }
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(text, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(start = 16.dp, top = 20.dp, bottom = 8.dp))
}

@Composable
private fun StatCard(label: String, value: String, modifier: Modifier = Modifier) {
    Card(modifier) {
        Column(Modifier.padding(12.dp)) {
            Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(value, style = MaterialTheme.typography.titleMedium, maxLines = 1)
        }
    }
}
