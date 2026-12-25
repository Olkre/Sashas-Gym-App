package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.SessionTitle
import space.sgym.core.model.WeeklyCategoryActivity
import space.sgym.core.model.WeightUnit

data class WeeklyTargetDetailUiState(
    val loading: Boolean = true,
    val activity: WeeklyCategoryActivity? = null,
    val unit: WeightUnit = WeightUnit.LB,
    val error: String? = null,
)

@HiltViewModel
class WeeklyTargetDetailViewModel @Inject constructor(
    private val home: HomeRepository,
    settings: SettingsRepository,
) : ViewModel() {

    private val _activity = MutableStateFlow<WeeklyCategoryActivity?>(null)
    private val _loading = MutableStateFlow(true)
    private val _error = MutableStateFlow<String?>(null)

    val uiState: StateFlow<WeeklyTargetDetailUiState> = combine(
        _loading,
        _activity,
        settings.weightUnit,
        _error,
    ) { loading, activity, unit, error ->
        WeeklyTargetDetailUiState(loading = loading, activity = activity, unit = unit, error = error)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), WeeklyTargetDetailUiState())

    fun load(categoryName: String) {
        _loading.value = true
        _error.value = null
        viewModelScope.launch {
            home.weeklyCategoryActivity(categoryName)
                .onSuccess { data ->
                    _activity.value = data
                    _loading.value = false
                }
                .onFailure { e ->
                    _error.value = e.message ?: "Couldn't load weekly activity."
                    _loading.value = false
                }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WeeklyTargetDetailScreen(
    categoryName: String,
    onBack: () -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenWorkout: () -> Unit,
    viewModel: WeeklyTargetDetailViewModel = hiltViewModel(),
) {
    LaunchedEffect(categoryName) { viewModel.load(categoryName) }
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val formatter = remember { DateTimeFormatter.ofPattern("EEEE, MMM d").withZone(ZoneId.systemDefault()) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(categoryName) },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
            )
        },
    ) { padding ->
        when {
            state.loading -> LoadingState(padding = padding)
            state.error != null -> Column(Modifier.fillMaxSize().padding(padding).padding(16.dp)) {
                Text(state.error!!, color = MaterialTheme.colorScheme.error)
            }
            else -> {
                val activity = state.activity
                val sessions = activity?.sessions.orEmpty()
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(
                        start = 16.dp,
                        end = 16.dp,
                        top = padding.calculateTopPadding() + 8.dp,
                        bottom = padding.calculateBottomPadding() + 24.dp,
                    ),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    if (sessions.isEmpty()) {
                        item {
                            Card(
                                shape = RoundedCornerShape(18.dp),
                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
                            ) {
                                Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    Text("No sets logged this week", style = MaterialTheme.typography.titleMedium)
                                    val last = activity?.lastExercise
                                    if (last != null) {
                                        Text(
                                            "Last trained: ${last.exerciseName} (${last.setCount} sets) on ${formatter.format(last.trainedAt)}",
                                            style = MaterialTheme.typography.bodyMedium,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                            }
                        }
                    } else {
                        items(sessions, key = { it.sessionId }) { session ->
                            val isLive = session.sessionId == "live"
                            Card(
                                shape = RoundedCornerShape(18.dp),
                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable {
                                        if (isLive) onOpenWorkout() else onOpenSession(session.sessionId)
                                    },
                            ) {
                                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    val heading = if (isLive) {
                                        "Live workout"
                                    } else {
                                        session.title?.trim()?.takeIf { it.isNotEmpty() }
                                            ?: SessionTitle.list(session.exercises.map { it.exerciseName })
                                            ?: "Workout"
                                    }
                                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                        Text(heading, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                                        Text(
                                            formatter.format(session.startedAt),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                    HorizontalDivider()
                                    session.exercises.forEach { ex ->
                                        Row(
                                            Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Column(Modifier.weight(1f)) {
                                                Text(ex.exerciseName, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
                                                if (ex.sets.isNotEmpty()) {
                                                    val preview = ex.sets.take(4).joinToString(" · ") { it.format(state.unit) }
                                                    Text(preview, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                                }
                                            }
                                            Text(
                                                "${ex.setCount} sets",
                                                style = MaterialTheme.typography.labelLarge,
                                                color = MaterialTheme.colorScheme.primary,
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
