package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.ThousandClubLiftStats
import space.sgym.core.model.WeightUnit

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ThousandClubScreen(
    onBack: () -> Unit,
    viewModel: ThousandClubViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val unit = state.unit

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("1000 Club") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        if (state.loading) {
            LoadingState(padding = padding)
            return@Scaffold
        }

        if (state.error != null) {
            Column(
                modifier = Modifier.fillMaxSize().padding(padding).padding(24.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(state.error ?: "Couldn't load 1000 club data.")
                Spacer(Modifier.height(16.dp))
                Button(onClick = viewModel::load) { Text("Retry") }
            }
            return@Scaffold
        }

        val totalLb = if (state.useEstimated) state.data.estimatedTotalLb else state.data.recordedTotalLb
        val progress = ((totalLb ?: 0.0) / state.data.goalLb).toFloat().coerceIn(0f, 1f)

        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            item {
                Spacer(Modifier.height(8.dp))
                // Progress Overview Card
                Card(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(20.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer),
                ) {
                    Column(
                        modifier = Modifier.padding(20.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                painter = painterResource(DesignR.drawable.ic_trophy),
                                contentDescription = null,
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(32.dp),
                            )
                            Column(Modifier.padding(start = 12.dp).weight(1f)) {
                                Text(
                                    "1000 lb Club Total",
                                    style = MaterialTheme.typography.titleMedium,
                                    fontWeight = FontWeight.Bold,
                                )
                                Text(
                                    if (state.useEstimated) "Estimated 1RM (Epley formula)" else "Recorded maximums",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.7f),
                                )
                            }
                        }

                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.Bottom,
                        ) {
                            Text(
                                if (totalLb != null) unit.format(totalLb) else "—",
                                style = MaterialTheme.typography.headlineLarge,
                                fontWeight = FontWeight.Bold,
                                color = MaterialTheme.colorScheme.onPrimaryContainer,
                            )
                            Text(
                                "Goal: ${unit.format(state.data.goalLb)}",
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.8f),
                            )
                        }

                        LinearProgressIndicator(
                            progress = { progress },
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(10.dp),
                            strokeCap = androidx.compose.ui.graphics.StrokeCap.Round,
                        )

                        Text(
                            if (totalLb == null) "Log all three lifts to see your total" else "${(progress * 100).toInt()}% achieved",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onPrimaryContainer.copy(alpha = 0.8f),
                            modifier = Modifier.align(Alignment.End),
                        )
                    }
                }
            }

            item {
                // Estimated 1RM Toggle
                ListItem(
                    headlineContent = { Text("Use Estimated 1RM") },
                    supportingContent = {
                        Text("Calculates one-rep max from working rep sets when higher than recorded")
                    },
                    trailingContent = {
                        Switch(
                            checked = state.useEstimated,
                            onCheckedChange = viewModel::toggleEstimate,
                        )
                    },
                )
            }

            item {
                Text("Leaderboard", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text("Rankings refresh hourly and include public profiles with all three lifts.", style = MaterialTheme.typography.bodySmall)
                when {
                    state.rankingLoading -> LinearProgressIndicator(modifier = Modifier.fillMaxWidth())
                    state.rankingError != null -> Column {
                        Text(state.rankingError ?: "Couldn't load the leaderboard.")
                        Button(onClick = viewModel::loadRankings) { Text("Retry") }
                    }
                    state.rankings.isEmpty() -> Text("No rankings yet.")
                    else -> state.rankings.forEachIndexed { index, entry ->
                        ListItem(headlineContent = { Text("${index + 1}. ${entry.name}${if (entry.isSelf) " (You)" else ""}") },
                            trailingContent = { Text(unit.format(entry.totalLb)) })
                    }
                }
            }

            // Big 3 Lifts
            items(state.data.lifts.size, key = { state.data.lifts[it].lift }) { index ->
                val lift = state.data.lifts[index]
                LiftCard(lift = lift, useEstimated = state.useEstimated, unit = unit)
            }
        }
    }
}

@Composable
private fun LiftCard(lift: ThousandClubLiftStats, useEstimated: Boolean, unit: WeightUnit) {
    val weightLb = if (useEstimated) lift.estimatedLb else lift.recordedLb
    val liftTitle = when (lift.lift.lowercase()) {
        "squat" -> "Squat"
        "bench" -> "Bench Press"
        "deadlift" -> "Deadlift"
        else -> lift.lift.replaceFirstChar { it.uppercase() }
    }

    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
    ) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(liftTitle, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Text(
                    if (weightLb != null) unit.format(weightLb) else "—",
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary,
                )
            }

            lift.exerciseName?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }

            val volWeight = lift.volumeWeightLb
            val volReps = lift.volumeReps
            val recLb = lift.recordedLb
            val recReps = lift.recordedReps
            if (useEstimated && volWeight != null && volReps != null) {
                Text(
                    "From $volReps reps @ ${unit.format(volWeight)}",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            } else if (!useEstimated && recReps != null && recLb != null) {
                Text(
                    "Recorded: $recReps reps @ ${unit.format(recLb)}",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}
