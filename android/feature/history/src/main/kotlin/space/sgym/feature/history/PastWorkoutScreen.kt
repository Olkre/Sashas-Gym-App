package space.sgym.feature.history

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import space.sgym.core.designsystem.NetworkImage
import androidx.compose.material.icons.Icons
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.SessionDeletionUndo
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.designsystem.bodymap.BodyMapCard
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.StateMessage
import space.sgym.core.model.SessionSummaryBuilder
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.WorkoutSession

data class SessionDetailUiState(
    val loading: Boolean = true,
    val session: WorkoutSession? = null,
    val unit: WeightUnit = WeightUnit.LB,
)

sealed interface SessionEvent {
    data object Deleted : SessionEvent
    data object OpenedWorkout : SessionEvent
    data class Failed(val message: String) : SessionEvent
}

@HiltViewModel(assistedFactory = SessionDetailViewModel.Factory::class)
class SessionDetailViewModel @AssistedInject constructor(
    @Assisted private val sessionId: String,
    private val repository: WorkoutRepository,
    private val workout: ActiveWorkoutRepository,
    private val deletion: SessionDeletionUndo,
    settings: SettingsRepository,
) : ViewModel() {

    val uiState = combine(repository.observeSession(sessionId), settings.weightUnit) { result, unit ->
        SessionDetailUiState(loading = false, session = result.getOrNull(), unit = unit)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), SessionDetailUiState())

    private val _events = Channel<SessionEvent>(Channel.BUFFERED)
    val events = _events.receiveAsFlow()

    /** Hides the workout and leaves; the app-wide snackbar offers Undo before it's deleted. */
    fun delete() {
        deletion.schedule(sessionId)
        _events.trySend(SessionEvent.Deleted)
    }

    /** Reopen continues this session; repeat starts a new one with the same exercises. */
    fun reopen(asNew: Boolean) = viewModelScope.launch {
        workout.reopen(sessionId, asNewWorkout = asNew)
            .onSuccess { _events.send(SessionEvent.OpenedWorkout) }
            .onFailure { _events.send(SessionEvent.Failed(it.message ?: "Couldn't open the workout.")) }
    }

    @AssistedFactory
    interface Factory {
        fun create(sessionId: String): SessionDetailViewModel
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SessionDetailScreen(
    sessionId: String,
    onBack: () -> Unit,
    onOpenExercise: (String) -> Unit,
    onOpenWorkout: () -> Unit,
    viewModel: SessionDetailViewModel =
        hiltViewModel<SessionDetailViewModel, SessionDetailViewModel.Factory>(key = sessionId) { it.create(sessionId) },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    var menu by remember { mutableStateOf(false) }
    val dates = remember { DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT).withZone(ZoneId.systemDefault()) }

    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                SessionEvent.Deleted -> onBack()
                SessionEvent.OpenedWorkout -> onOpenWorkout()
                is SessionEvent.Failed -> snackbar.showSnackbar(event.message)
            }
        }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text(state.session?.title ?: "Workout") },
                navigationIcon = { IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") } },
                actions = {
                    IconButton(onClick = { menu = true }, enabled = state.session != null) {
                        Icon(FastIcons.Ellipsis, contentDescription = "Workout options")
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        DropdownMenuItem(text = { Text("Continue this workout") }, onClick = { menu = false; viewModel.reopen(asNew = false) })
                        DropdownMenuItem(text = { Text("Repeat as new workout") }, onClick = { menu = false; viewModel.reopen(asNew = true) })
                        DropdownMenuItem(text = { Text("Delete") }, onClick = { menu = false; viewModel.delete() })
                    }
                },
            )
        },
    ) { padding ->
        val session = state.session
        when {
            state.loading -> LoadingState(padding = padding)
            session == null -> StateMessage("This workout was deleted or can't be loaded.", padding = padding)
            else -> {
                val summary = remember(session) { SessionSummaryBuilder.buildFromSession(session) }
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = padding,
                ) {
                    item {
                        Text(
                            text = dates.format(session.startedAt) + " · ${summary.formattedDuration()} · ${session.setCount} sets" +
                                (session.totalVolumeLb.takeIf { it > 0 }?.let { " · ${summary.formattedVolume(state.unit)} volume" } ?: ""),
                            modifier = Modifier.padding(16.dp),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }

                    session.imageUrl?.let { url ->
                        item {
                            NetworkImage(
                                url = url,
                                contentDescription = "Workout photo",
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp, vertical = 6.dp)
                                    .height(240.dp),
                                shape = RoundedCornerShape(16.dp),
                            )
                        }
                    }

                    if (summary.muscleUsage.isNotEmpty()) {
                        item {
                            BodyMapCard(
                                rawItems = summary.muscleUsage,
                                periodLabel = "This workout",
                                modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                            )
                        }
                    }

                    item {
                        Text(
                            text = "Exercises",
                            style = MaterialTheme.typography.titleMedium,
                            modifier = Modifier.padding(start = 16.dp, top = 16.dp, bottom = 8.dp),
                        )
                    }

                    items(session.historyExercises, key = { it.sessionExerciseId }) { log ->
                        ListItem(
                            modifier = Modifier.clickable { onOpenExercise(log.exerciseId) },
                            leadingContent = { ExerciseBadge(log.name, null, type = log.type.wire) },
                            headlineContent = { Text(log.name) },
                            supportingContent = {
                                Column {
                                    Text(log.sets.joinToString { it.metrics.format(state.unit) }.ifEmpty { "No sets" })
                                    log.sets.forEachIndexed { setIdx, loggedSet ->
                                        if (!loggedSet.notes.isNullOrBlank()) {
                                            Row(
                                                modifier = Modifier.padding(top = 2.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                                            ) {
                                                Icon(
                                                    painter = painterResource(DesignR.drawable.ic_chat_bubble_filled),
                                                    contentDescription = null,
                                                    tint = MaterialTheme.colorScheme.primary,
                                                    modifier = Modifier.size(11.dp),
                                                )
                                                Text(
                                                    "Set ${setIdx + 1}: ${loggedSet.notes}",
                                                    style = MaterialTheme.typography.bodySmall,
                                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                )
                                            }
                                        }
                                    }
                                }
                            },
                        )
                    }
                }
            }
        }
    }
}
