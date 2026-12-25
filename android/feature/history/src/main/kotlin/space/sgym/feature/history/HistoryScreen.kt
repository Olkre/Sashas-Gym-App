package space.sgym.feature.history

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.StateMessage
import space.sgym.core.model.WorkoutPlan
import space.sgym.core.model.WorkoutPlanSummary
import space.sgym.core.designsystem.WorkoutSummaryRow
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HistoryScreen(
    onOpenSession: (String) -> Unit,
    onOpenWorkout: () -> Unit = {},
    onCreatePlan: () -> Unit = {},
    onEditPlan: (String) -> Unit = {},
    onBack: (() -> Unit)? = null,
    initialTab: HistoryTab = HistoryTab.WORKOUTS,
    viewModel: HistoryViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val currentTab by viewModel.selectedTab.collectAsStateWithLifecycle()
    LaunchedEffect(viewModel) { viewModel.initializeTab(initialTab) }
    val plans by viewModel.plans.collectAsStateWithLifecycle()
    val selectedPlan by viewModel.selectedPlan.collectAsStateWithLifecycle()
    val isLoadingPlan by viewModel.isLoadingPlan.collectAsStateWithLifecycle()
    val isDeletingPlan by viewModel.isDeletingPlan.collectAsStateWithLifecycle()
    val activeWorkout by viewModel.activeWorkout.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            Column {
                TopAppBar(
                    title = { Text("History & Plans") },
                    navigationIcon = {
                        if (onBack != null) {
                            IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                        }
                    },
                    actions = {
                        if (currentTab == HistoryTab.PLANS) {
                            IconButton(onClick = onCreatePlan) {
                                Icon(FastIcons.Plus, contentDescription = "Create plan")
                            }
                        }
                    },
                )
                PrimaryTabRow(selectedTabIndex = currentTab.ordinal) {
                    Tab(
                        selected = currentTab == HistoryTab.WORKOUTS,
                        onClick = { viewModel.selectTab(HistoryTab.WORKOUTS) },
                        text = { Text("Workouts") },
                    )
                    Tab(
                        selected = currentTab == HistoryTab.PLANS,
                        onClick = { viewModel.selectTab(HistoryTab.PLANS) },
                        text = { Text("Plans (${plans.size})") },
                    )
                }
            }
        },
    ) { padding ->
        when (currentTab) {
            HistoryTab.WORKOUTS -> {
                when (val s = state) {
                    HistoryUiState.Loading -> LoadingState(padding = padding)
                    is HistoryUiState.Error -> StateMessage(s.message, padding = padding, isError = true)
                    is HistoryUiState.Ready -> if (s.sessions.isEmpty()) {
                        StateMessage("No finished workouts yet.", padding = padding)
                    } else {
                        LazyColumn(Modifier.fillMaxSize().testTag("history_list"), contentPadding = padding) {
                            items(s.sessions, key = { it.id }) { session ->
                                WorkoutSummaryRow(session) { onOpenSession(session.id) }
                                HorizontalDivider()
                            }
                            if (s.canLoadMore) {
                                item { TextButton(onClick = viewModel::loadMore, modifier = Modifier.fillMaxWidth()) { Text("Load more") } }
                            }
                        }
                    }
                }
            }
            HistoryTab.PLANS -> {
                val planDeletedMessage = stringResource(R.string.plan_deleted)
                val planUndoLabel = stringResource(R.string.plan_delete_undo)
                val planRestoreError = stringResource(R.string.plan_restore_error)
                if (plans.isEmpty()) {
                    Column(
                        Modifier.fillMaxSize().padding(padding).padding(24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        Text(
                            "No saved workout plans yet.\nCreate a template or ask Coach to design a plan!",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(12.dp))
                        Button(onClick = onCreatePlan) {
                            Icon(FastIcons.Plus, contentDescription = null)
                            Text("Create plan", modifier = Modifier.padding(start = 6.dp))
                        }
                    }
                } else {
                    LazyColumn(Modifier.fillMaxSize().testTag("plans_list"), contentPadding = padding) {
                        items(plans, key = { it.id }) { plan ->
                            val dismissState = rememberSwipeToDismissBoxState()
                            LaunchedEffect(dismissState.currentValue) {
                                if (dismissState.currentValue == SwipeToDismissBoxValue.EndToStart) {
                                    viewModel.deletePlanSummary(plan.id) { res ->
                                        res.getOrNull()?.let { token ->
                                            scope.launch {
                                                val undo = snackbar.showSnackbar(planDeletedMessage, actionLabel = planUndoLabel)
                                                if (undo == SnackbarResult.ActionPerformed && viewModel.restorePlan(plan.id, token).isFailure) {
                                                    snackbar.showSnackbar(planRestoreError)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            SwipeToDismissBox(
                                state = dismissState,
                                enableDismissFromStartToEnd = false,
                                modifier = Modifier.animateItem(),
                                backgroundContent = {
                                    Box(
                                        Modifier
                                            .fillMaxSize()
                                            .background(MaterialTheme.colorScheme.errorContainer)
                                            .padding(horizontal = 20.dp),
                                        contentAlignment = Alignment.CenterEnd,
                                    ) {
                                        Icon(FastIcons.Trash, contentDescription = "Delete plan", tint = MaterialTheme.colorScheme.onErrorContainer)
                                    }
                                },
                            ) {
                                Column {
                                    PlanSummaryRow(plan) { viewModel.openPlan(plan.id) }
                                    HorizontalDivider()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if (isLoadingPlan) {
        AlertDialog(
            onDismissRequest = {},
            confirmButton = {},
            text = {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    CircularProgressIndicator()
                    Text("Loading plan details…")
                }
            },
        )
    }

    selectedPlan?.let { plan ->
        var confirmDelete by rememberSaveable(plan.id) { mutableStateOf(false) }
        var deleteFailed by rememberSaveable(plan.id) { mutableStateOf(false) }
        val deletedMessage = stringResource(R.string.plan_deleted)
        val undoLabel = stringResource(R.string.plan_delete_undo)
        val deleteError = stringResource(R.string.plan_delete_error)
        val restoreError = stringResource(R.string.plan_restore_error)
        if (confirmDelete) {
            AlertDialog(
                onDismissRequest = { if (!isDeletingPlan) confirmDelete = false },
                title = { Text(stringResource(R.string.plan_delete_title)) },
                text = {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(stringResource(R.string.plan_delete_message, plan.title))
                        if (deleteFailed) Text(deleteError, color = MaterialTheme.colorScheme.error)
                    }
                },
                confirmButton = {
                    TextButton(
                        enabled = !isDeletingPlan,
                        onClick = {
                            deleteFailed = false
                            viewModel.deletePlan(plan) { result ->
                                val token = result.getOrNull()
                                if (token == null) {
                                    deleteFailed = true
                                } else {
                                    scope.launch {
                                        val undo = snackbar.showSnackbar(deletedMessage, actionLabel = undoLabel)
                                        if (undo == SnackbarResult.ActionPerformed && viewModel.restorePlan(plan.id, token).isFailure) {
                                            snackbar.showSnackbar(restoreError)
                                        }
                                    }
                                }
                            }
                        },
                    ) {
                        Text(stringResource(R.string.plan_delete), color = MaterialTheme.colorScheme.error)
                    }
                },
                dismissButton = {
                    TextButton(enabled = !isDeletingPlan, onClick = { confirmDelete = false }) {
                        Text(stringResource(R.string.plan_delete_cancel))
                    }
                },
            )
        } else {
            PlanDetailDialog(
                plan = plan,
                isWorkoutActive = activeWorkout != null,
                onDismiss = viewModel::dismissPlan,
                onEdit = {
                    viewModel.dismissPlan()
                    onEditPlan(plan.id)
                },
                onDelete = {
                    deleteFailed = false
                    confirmDelete = true
                },
                onImport = {
                    viewModel.importPlan(plan) { skipped ->
                        onOpenWorkout()
                        if (skipped.isNotEmpty()) {
                            scope.launch {
                                snackbar.showSnackbar("Skipped unmatched exercises: ${skipped.joinToString()}")
                            }
                        }
                    }
                },
            )
        }
    }
}

@Composable
fun PlanSummaryRow(plan: WorkoutPlanSummary, onClick: () -> Unit) {
    val dates = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault()) }
    val formattedDate = remember(plan.createdAt) {
        dates.format(Instant.ofEpochMilli(plan.createdAt))
    }
    ListItem(
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
        headlineContent = { Text(plan.title, fontWeight = FontWeight.SemiBold) },
        overlineContent = {
            Text(plan.scheduledFor?.let { "Scheduled for $it" } ?: formattedDate)
        },
        supportingContent = {
            val preview = plan.exerciseNames.take(3).joinToString(", ")
            Text(
                buildList {
                    add("${plan.exerciseCount} exercises")
                    if (plan.targetCount > 0) add("${plan.targetCount} sets")
                    if (preview.isNotEmpty()) add(preview)
                }.joinToString(" · "),
                maxLines = 1,
            )
        },
    )
}

@Composable
fun PlanDetailDialog(
    plan: WorkoutPlan,
    isWorkoutActive: Boolean,
    onDismiss: () -> Unit,
    onEdit: () -> Unit = {},
    onDelete: () -> Unit,
    onImport: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(plan.title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    plan.scheduledFor?.let {
                        Text("Scheduled for $it", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.secondary)
                    }
                }
                IconButton(onClick = onEdit) {
                    Icon(FastIcons.Pencil, contentDescription = "Edit plan")
                }
            }
        },
        text = {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                plan.comments?.takeIf { it.isNotBlank() }?.let { comments ->
                    Text(comments, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }

                Text(
                    "Exercises (${plan.exercises.size})",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.Bold,
                    color = MaterialTheme.colorScheme.primary,
                )

                LazyColumn(
                    modifier = Modifier.weight(1f, fill = false),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    items(plan.exercises) { ex ->
                        Card(
                            modifier = Modifier.fillMaxWidth(),
                            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f)),
                            shape = RoundedCornerShape(8.dp),
                        ) {
                            Column(Modifier.padding(10.dp)) {
                                Text(ex.exerciseName, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyMedium)
                                ex.notes?.takeIf { it.isNotBlank() }?.let {
                                    Text(it, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                if (ex.sets.isNotEmpty()) {
                                    Spacer(Modifier.height(4.dp))
                                    ex.sets.forEachIndexed { idx, set ->
                                        Text(
                                            "Set ${idx + 1}: ${set.formattedTarget()}" + (set.notes?.let { " · $it" } ?: ""),
                                            style = MaterialTheme.typography.labelSmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            Button(onClick = onImport) {
                Text(if (isWorkoutActive) "Add to current workout" else "Start with this plan")
            }
        },
        dismissButton = {
            Row {
                TextButton(onClick = onDelete) {
                    Text(stringResource(R.string.plan_delete), color = MaterialTheme.colorScheme.error)
                }
                TextButton(onClick = onDismiss) {
                    Text(stringResource(R.string.plan_delete_cancel))
                }
            }
        },
    )
}
