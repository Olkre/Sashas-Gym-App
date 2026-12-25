package space.sgym.feature.home

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.UUID
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.designsystem.DashboardSurface
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.model.Exercise
import space.sgym.core.model.NextExercises
import space.sgym.core.model.WorkoutPlan
import space.sgym.core.model.WorkoutPlanSummary

enum class HomeSection(val key: String, val label: String) {
    HIGHLIGHTS("highlights", "Highlights"),
    CALENDAR("calendar", "Calendar"),
    START_WITH("startWith", "Start with"),
    BODY_MAP("bodyMap", "Weekly overview & muscles"),
    BODY_WEIGHT("bodyWeight", "Body weight"),
    TARGETS("targets", "Weekly targets"),
    RECENT_EXERCISES("recentExercises", "Recent exercises"),
    COMMUNITY("community", "Community activity"),
    PLANNED("planned", "Planned workouts"),
    SESSIONS("sessions", "Previous sessions"),
    ;

    companion object {
        val DEFAULT_ORDER: List<HomeSection> = entries
        fun resolve(stored: List<String>): List<HomeSection> {
            val map = entries.associateBy { it.key }
            val valid = stored.mapNotNull { map[it] }.distinct()
            val missing = entries.filter { it !in valid }
            return valid + missing
        }
    }
}

data class HomeExtrasUiState(
    val upcomingPlans: List<WorkoutPlanSummary> = emptyList(),
    val todayPlanDetail: WorkoutPlan? = null,
    val startWith: NextExercises? = null,
    val hiddenStartWithIds: Set<String> = emptySet(),
    val sectionOrder: List<HomeSection> = HomeSection.DEFAULT_ORDER,
    val aiEnabled: Boolean = true,
    val catalog: Map<String, Exercise> = emptyMap(),
    val startingPlanId: String? = null,
)

@HiltViewModel
class HomeExtrasViewModel @Inject constructor(
    private val home: HomeRepository,
    private val workouts: WorkoutRepository,
    private val exercises: ExerciseRepository,
    private val activeWorkout: ActiveWorkoutRepository,
    private val settings: SettingsRepository,
) : ViewModel() {

    private val _hiddenPlanTokens = MutableStateFlow<Map<String, String>>(emptyMap())
    private val _hiddenStartWith = MutableStateFlow<Set<String>>(emptySet())
    private val _startWith = MutableStateFlow<NextExercises?>(null)
    private val _todayDetail = MutableStateFlow<WorkoutPlan?>(null)
    private val _startingPlanId = MutableStateFlow<String?>(null)
    private var lastUndoPlan: Pair<String, String>? = null

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    val uiState: StateFlow<HomeExtrasUiState> = combine(
        workouts.observeUpcomingPlans(limit = 5).onStart { emit(Result.success(emptyList())) },
        exercises.observeExercises(),
        combine(_startWith, _hiddenStartWith, _todayDetail) { next, hidden, detail -> Triple(next, hidden, detail) },
        combine(settings.homeSectionOrder, settings.aiEnabled, _hiddenPlanTokens, _startingPlanId) { order, ai, deletedTokens, busyPlan ->
            Quad(order, ai, deletedTokens, busyPlan)
        },
    ) { plansResult, catalog, (next, hidden, detail), (order, ai, deletedTokens, busyPlan) ->
        val plans = plansResult.getOrDefault(emptyList()).filter { it.id !in deletedTokens.keys }
        HomeExtrasUiState(
            upcomingPlans = plans,
            todayPlanDetail = detail?.takeIf { plans.firstOrNull()?.id == it.id },
            startWith = next,
            hiddenStartWithIds = hidden,
            sectionOrder = HomeSection.resolve(order),
            aiEnabled = ai,
            catalog = catalog.associateBy { it.id },
            startingPlanId = busyPlan,
        )
    }.stateIn(viewModelScope, SharingStarted.Lazily, HomeExtrasUiState())

    init {
        refreshNextExercises()
        viewModelScope.launch {
            workouts.observeUpcomingPlans(limit = 1).collect { res ->
                val first = res.getOrNull()?.firstOrNull()
                if (first != null && first.exercises.isEmpty()) {
                    workouts.getPlan(first.id).onSuccess { _todayDetail.value = it }
                }
            }
        }
    }

    fun refreshNextExercises() {
        viewModelScope.launch {
            home.nextExercises(limit = 4).onSuccess { _startWith.value = it }
        }
    }

    fun hideStartWithItem(exerciseId: String) {
        _hiddenStartWith.update { it + exerciseId }
    }

    fun startOrAddPlan(planId: String, onOpened: () -> Unit) {
        if (_startingPlanId.value != null) return
        _startingPlanId.value = planId
        viewModelScope.launch {
            workouts.getPlan(planId)
                .onSuccess { plan ->
                    if (plan == null) {
                        _messages.send("Couldn't find this plan.")
                    } else {
                        if (activeWorkout.draft.value == null) {
                            val startRes = activeWorkout.start()
                            if (startRes.isFailure) {
                                _messages.send(startRes.exceptionOrNull()?.message ?: "Couldn't start workout.")
                                _startingPlanId.value = null
                                return@launch
                            }
                        }
                        val catalog = uiState.value.catalog.values.toList().ifEmpty { exercises.observeExercises().first() }
                        val imported = activeWorkout.importPlanWithUndo(plan, catalog)
                        if (imported.skipped.isNotEmpty()) {
                            _messages.send("Added plan; skipped: ${imported.skipped.joinToString()}")
                        }
                        onOpened()
                    }
                }
                .onFailure { _messages.send(it.message ?: "Couldn't load plan.") }
            _startingPlanId.value = null
        }
    }

    fun deletePlan(planId: String, onDeleted: (String) -> Unit) {
        val token = UUID.randomUUID().toString()
        _hiddenPlanTokens.update { it + (planId to token) }
        lastUndoPlan = planId to token
        viewModelScope.launch {
            workouts.deletePlan(planId, token)
                .onSuccess { onDeleted(planId) }
                .onFailure {
                    _hiddenPlanTokens.update { map -> map - planId }
                    _messages.send(it.message ?: "Couldn't delete plan.")
                }
        }
    }

    fun undoDeletePlan() {
        val (planId, token) = lastUndoPlan ?: return
        lastUndoPlan = null
        viewModelScope.launch {
            workouts.restorePlan(planId, token)
                .onSuccess { _hiddenPlanTokens.update { it - planId } }
                .onFailure { _messages.send(it.message ?: "Couldn't restore plan.") }
        }
    }

    fun saveSectionOrder(order: List<HomeSection>) {
        viewModelScope.launch { settings.setHomeSectionOrder(order.map { it.key }) }
    }

    private data class Quad<A, B, C, D>(val a: A, val b: B, val c: C, val d: D)
}

@Composable
internal fun HomeStartWithRow(
    next: NextExercises,
    catalog: Map<String, Exercise>,
    hiddenIds: Set<String>,
    onStartExercise: (Exercise) -> Unit,
    onHideItem: (String) -> Unit,
) {
    val visible = remember(next, catalog, hiddenIds) {
        next.items.filter { item ->
            item.source != "others" && item.exerciseId !in hiddenIds && item.exerciseId in catalog
        }
    }
    if (visible.isEmpty()) return

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            "Start with",
            style = MaterialTheme.typography.titleMedium,
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 2.dp),
        )
        LazyRow(
            contentPadding = PaddingValues(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(visible, key = { it.exerciseId }) { item ->
                val ex = catalog[item.exerciseId] ?: return@items
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = DashboardSurface,
                    modifier = Modifier.width(210.dp).clickable { onStartExercise(ex) },
                ) {
                    Row(
                        modifier = Modifier.padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        ExerciseBadge(ex.name, ex.icon, type = ex.type.wire, size = 28.dp, showsBackground = false)
                        Column(Modifier.weight(1f)) {
                            Text(ex.name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(
                                item.reason(),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        IconButton(onClick = { onHideItem(item.exerciseId) }, modifier = Modifier.size(28.dp)) {
                            Icon(FastIcons.Xmark, contentDescription = "Dismiss", modifier = Modifier.size(16.dp))
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun HomePlannedWorkoutsSection(
    plans: List<WorkoutPlanSummary>,
    todayDetail: WorkoutPlan?,
    hasLiveWorkout: Boolean,
    startingPlanId: String?,
    onStartPlan: (String) -> Unit,
    onDeletePlan: (WorkoutPlanSummary) -> Unit,
    onCreatePlan: () -> Unit,
    onViewAllPlans: () -> Unit,
) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Planned workouts", style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
            IconButton(onClick = onCreatePlan) {
                Icon(FastIcons.Plus, contentDescription = "Create workout plan")
            }
            TextButton(onClick = onViewAllPlans) {
                Text("View all")
            }
        }

        if (plans.isEmpty()) {
            Card(
                shape = RoundedCornerShape(20.dp),
                colors = CardDefaults.cardColors(containerColor = DashboardSurface),
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("No upcoming plans", style = MaterialTheme.typography.titleSmall)
                        Text(
                            "Build a template or ask Coach to schedule a session.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    OutlinedButton(onClick = onCreatePlan) {
                        Text("Plan")
                    }
                }
            }
        } else {
            val lead = plans.first()
            val showExpanded = plans.size == 1 || isToday(lead.scheduledFor)
            if (showExpanded) {
                ExpandedPlanCard(
                    plan = lead,
                    detail = todayDetail?.takeIf { it.id == lead.id },
                    hasLiveWorkout = hasLiveWorkout,
                    starting = startingPlanId == lead.id,
                    onStart = { onStartPlan(lead.id) },
                )
            }
            val compactList = if (showExpanded) plans.drop(1) else plans
            compactList.forEach { summary ->
                val dismissState = rememberSwipeToDismissBoxState()
                LaunchedEffect(dismissState.currentValue) {
                    if (dismissState.currentValue == SwipeToDismissBoxValue.EndToStart) {
                        onDeletePlan(summary)
                    }
                }
                SwipeToDismissBox(
                    state = dismissState,
                    enableDismissFromStartToEnd = false,
                    backgroundContent = {
                        Box(
                            Modifier
                                .fillMaxWidth()
                                .background(MaterialTheme.colorScheme.errorContainer, RoundedCornerShape(16.dp))
                                .padding(horizontal = 20.dp, vertical = 18.dp),
                            contentAlignment = Alignment.CenterEnd,
                        ) {
                            Icon(FastIcons.Trash, contentDescription = "Delete plan", tint = MaterialTheme.colorScheme.onErrorContainer)
                        }
                    },
                ) {
                    Card(
                        onClick = { onStartPlan(summary.id) },
                        shape = RoundedCornerShape(16.dp),
                        colors = CardDefaults.cardColors(containerColor = DashboardSurface),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(summary.title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                                val meta = buildList {
                                    dayLabel(summary.scheduledFor, summary.createdAt)?.let { add(it) }
                                    add("${summary.exerciseCount} exercises")
                                    if (summary.targetCount > 0) add("${summary.targetCount} sets")
                                }.joinToString(" · ")
                                Text(meta, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                val preview = summary.exerciseNames.take(3).joinToString(", ")
                                if (preview.isNotEmpty()) {
                                    Text(preview, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                            }
                            Icon(FastIcons.PlayFill, contentDescription = "Start plan", tint = MaterialTheme.colorScheme.primary)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ExpandedPlanCard(
    plan: WorkoutPlanSummary,
    detail: WorkoutPlan?,
    hasLiveWorkout: Boolean,
    starting: Boolean,
    onStart: () -> Unit,
) {
    Card(
        shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(containerColor = DashboardSurface),
    ) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    dayLabel(plan.scheduledFor, plan.createdAt)?.let {
                        Text(it.uppercase(), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold)
                    }
                    Text(plan.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                }
                Text(
                    "${plan.exerciseCount} exercises",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            val exercisesList = detail?.exercises?.takeIf { it.isNotEmpty() } ?: plan.exercises
            if (exercisesList.isNotEmpty()) {
                HorizontalDivider()
                exercisesList.take(5).forEach { ex ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text(ex.exerciseName, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                        if (ex.sets.isNotEmpty()) {
                            Text("${ex.sets.size} sets", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
                if (exercisesList.size > 5) {
                    Text("+${exercisesList.size - 5} more", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else if (plan.exerciseNames.isNotEmpty()) {
                Text(
                    plan.exerciseNames.take(5).joinToString(", "),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Button(onClick = onStart, enabled = !starting, modifier = Modifier.fillMaxWidth()) {
                Text(
                    when {
                        starting -> "Opening…"
                        hasLiveWorkout -> "Add to workout"
                        else -> "Start workout"
                    },
                )
            }
        }
    }
}

private fun isToday(scheduledFor: String?): Boolean {
    val prefix = scheduledFor?.trim()?.take(10) ?: return false
    return prefix == LocalDate.now().toString()
}

private fun dayLabel(scheduledFor: String?, createdAt: Long): String? {
    val prefix = scheduledFor?.trim()?.take(10)
    if (prefix != null && prefix.length == 10) {
        val parsed = runCatching { LocalDate.parse(prefix) }.getOrNull()
        if (parsed != null) {
            val today = LocalDate.now()
            val diff = ChronoUnit.DAYS.between(today, parsed).toInt()
            return when {
                diff == 0 -> "Today"
                diff == 1 -> "Tomorrow"
                diff in 2..6 -> parsed.format(DateTimeFormatter.ofPattern("EEEE"))
                else -> parsed.format(DateTimeFormatter.ofPattern("MMM d"))
            }
        }
    }
    if (!scheduledFor.isNullOrBlank()) return scheduledFor.trim()
    val saved = Instant.ofEpochMilli(createdAt).atZone(ZoneId.systemDefault()).toLocalDate()
    return "Saved ${saved.format(DateTimeFormatter.ofPattern("MMM d"))}"
}
