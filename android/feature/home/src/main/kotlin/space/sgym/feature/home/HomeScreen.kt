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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FabPosition
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.zIndex
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import java.time.temporal.WeekFields
import java.util.Locale
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.DashboardSurface
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.WorkoutSummaryRow
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.designsystem.bodymap.BodyMapCard
import space.sgym.core.designsystem.isUkrainianLocale
import space.sgym.core.model.Exercise
import space.sgym.core.model.MuscleUsageExercise
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.RecentExercise
import space.sgym.core.model.WorkoutDraft
import space.sgym.core.model.SessionCatalog
import space.sgym.core.model.WorkoutSummary
import space.sgym.core.model.WeeklyTarget

private data class HomeBodyMapWeek(
    val week: LocalDate,
    val items: List<MuscleUsageItem>,
    val targets: List<WeeklyTarget>? = null,
)

data class HomeWorkoutStart(val originY: Float, val streak: Pair<Int, Int>?)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    onOpenWorkout: () -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenExercise: (String) -> Unit,
    onOpenHistory: () -> Unit,
    onOpenFeed: () -> Unit,
    onOpenMember: (String) -> Unit = {},
    onViewAllExercises: () -> Unit = {},
    onCreateExercise: () -> Unit = {},
    onOpenBodyWeight: () -> Unit = {},
    onOpenPlans: () -> Unit = {},
    onCreatePlan: () -> Unit = {},
    onOpenWeeklyTarget: (String) -> Unit = {},
    prepareWorkoutStart: (HomeWorkoutStart, () -> Unit) -> Unit = { _, start -> start() },
    onWorkoutStartFailed: () -> Unit = {},
    viewModel: HomeViewModel = hiltViewModel(),
) {
    val extras: HomeExtrasViewModel = hiltViewModel()
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val extrasState by extras.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        viewModel.messages.collect {
            onWorkoutStartFailed()
            snackbar.showSnackbar(it)
        }
    }
    LaunchedEffect(Unit) { extras.messages.collect { snackbar.showSnackbar(it) } }
    LaunchedEffect(Unit) { viewModel.openWorkout.collect { onOpenWorkout() } }
    val dates = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault()) }
    var multiSessionIds by remember { mutableStateOf<List<String>?>(null) }
    val today = LocalDate.now()
    val firstDay = WeekFields.of(Locale.getDefault()).firstDayOfWeek
    val thisWeek = today.with(TemporalAdjusters.previousOrSame(firstDay))
    var weeksBack by rememberSaveable { mutableLongStateOf(0L) }
    val selectedWeek = thisWeek.plusWeeks(weeksBack)
    val listState = rememberLazyListState()
    val liveCounts = remember(state.draft, extrasState.catalog) {
        SessionCatalog.sessionSetCounts(state.draft, extrasState.catalog)
    }
    val liveUsage = remember(state.draft, extrasState.catalog) {
        liveMuscleUsage(state.draft, extrasState.catalog)
    }
    val visible = remember(state.weeklyTargets.isNotEmpty(), state.draft == null, extrasState.startWith != null) {
        HomeSection.entries.filterTo(mutableSetOf()) { section ->
            when (section) {
                HomeSection.TARGETS -> state.weeklyTargets.isNotEmpty()
                HomeSection.START_WITH -> state.draft == null && extrasState.startWith != null
                else -> true
            }
        }
    }
    val reordering = rememberHomeSectionReordering(listState, extrasState.sectionOrder, visible, extras::saveSectionOrder)
    val uk = isUkrainianLocale()
    var startBarY by remember { mutableStateOf(0f) }
    fun startWorkout(exercise: Exercise? = null) {
        if (viewModel.isStarting) return
        if (state.draft != null) {
            viewModel.startOrResume(exercise)
            return
        }
        val streak = state.calendar?.let { calendar ->
            val trainedToday = (calendar.workoutDays[LocalDate.now()] ?: 0) > 0
            calendar.streak to (calendar.streak + if (trainedToday) 0 else 1)
        }
        prepareWorkoutStart(HomeWorkoutStart(startBarY, streak)) { viewModel.startOrResume(exercise) }
    }

    Scaffold(
        containerColor = lerp(MaterialTheme.colorScheme.background, MaterialTheme.colorScheme.onBackground, 0.025f),
        snackbarHost = { SnackbarHost(snackbar) },
        floatingActionButtonPosition = FabPosition.Center,
        floatingActionButton = {
            if (state.draft == null) {
                FloatingStartButton(
                    isStarting = viewModel.isStarting,
                    onClick = { startWorkout() },
                    onPositioned = { startBarY = it },
                )
            }
        },
    ) { padding ->
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize().padding(top = padding.calculateTopPadding())
                .testTag("home").then(reordering.gestureModifier),
            contentPadding = PaddingValues(
                top = 8.dp,
                bottom = padding.calculateBottomPadding() + if (state.draft == null) 150.dp else 140.dp,
            ),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            items(reordering.order.filter { it in visible }, key = { it.key }) { section ->
                val dragged = reordering.dragged == section
                val before = reordering.neighbor(section, down = false)
                val after = reordering.neighbor(section, down = true)
                Column(
                    Modifier.fillMaxWidth()
                        .then(if (dragged) Modifier else Modifier.animateItem(fadeInSpec = null, fadeOutSpec = null))
                        .zIndex(if (dragged) 1f else 0f)
                        .graphicsLayer {
                            translationY = reordering.translation(section)
                            alpha = if (dragged) 0.92f else 1f
                        }
                        .semantics {
                            customActions = buildList {
                                if (before != null) add(CustomAccessibilityAction("Move ${section.label} up") {
                                    extras.saveSectionOrder(reordering.move(section, before))
                                    true
                                })
                                if (after != null) add(CustomAccessibilityAction("Move ${section.label} down") {
                                    extras.saveSectionOrder(reordering.move(section, after))
                                    true
                                })
                            }
                        },
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    when (section) {
                        HomeSection.HIGHLIGHTS -> HighlightsStrip(state.calendar, today, thisWeek)
                        HomeSection.CALENDAR -> MonthCalendarCard(
                            calendar = state.calendar,
                            weekStart = selectedWeek,
                            onWeekChange = { weeksBack = ChronoUnit.WEEKS.between(thisWeek, it) },
                            onOpenHistory = onOpenHistory,
                            onOpenSession = onOpenSession,
                            onPickDaySessions = { multiSessionIds = it },
                        )
                        HomeSection.START_WITH -> extrasState.startWith?.let { next ->
                            HomeStartWithRow(
                                next = next,
                                catalog = extrasState.catalog,
                                hiddenIds = extrasState.hiddenStartWithIds,
                                onStartExercise = { startWorkout(it) },
                                onHideItem = extras::hideStartWithItem,
                            )
                        }
                        HomeSection.BODY_MAP -> {
                            val isThisWeek = weeksBack == 0L
                            val historicalUsage = if (isThisWeek) null else key(selectedWeek) {
                                val historical = remember {
                                    // Use a date inside the visible week when the system week starts on Monday.
                                    viewModel.observeMuscleUsageForWeek(selectedWeek.plusDays(3))
                                }
                                historical.collectAsStateWithLifecycle(initialValue = null).value
                            }
                            val loadedMap = if (isThisWeek) {
                                val targets = remember(state.weeklyTargets, liveCounts) {
                                    state.weeklyTargets.map {
                                        it.copy(currentSets = it.currentSets + (liveCounts[it.name.lowercase()] ?: 0))
                                    }.takeIf { it.isNotEmpty() }
                                }
                                HomeBodyMapWeek(selectedWeek, state.muscleUsage + liveUsage, targets)
                            } else {
                                historicalUsage?.getOrNull()?.let { HomeBodyMapWeek(selectedWeek, it) }
                            }
                            var lastLoadedMap by remember { mutableStateOf<HomeBodyMapWeek?>(null) }
                            if (loadedMap != null) SideEffect { lastLoadedMap = loadedMap }
                            val map = loadedMap ?: lastLoadedMap
                            val shownWeek = map?.week ?: selectedWeek
                            BodyMapCard(
                                rawItems = map?.items.orEmpty(),
                                weeklyTargets = map?.targets,
                                periodLabel = if (shownWeek == thisWeek) "This week"
                                    else "Week of ${shownWeek.format(DateTimeFormatter.ofPattern("MMM d"))}",
                                modifier = Modifier.padding(horizontal = 16.dp),
                                containerColor = DashboardSurface,
                                zoomable = true,
                                showSummary = false,
                                revealKey = map?.week?.toString(),
                                headerAction = if (isThisWeek) null else {
                                    { TextButton(onClick = { weeksBack = 0L }) { Text("This week") } }
                                },
                            )
                            if (historicalUsage?.isFailure == true) {
                                Text("Couldn't load this week", Modifier.padding(horizontal = 16.dp),
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    style = MaterialTheme.typography.bodySmall)
                            }
                        }
                        HomeSection.BODY_WEIGHT -> BodyWeightCard(
                            onClick = onOpenBodyWeight, modifier = Modifier.padding(horizontal = 16.dp),
                        )
                        HomeSection.TARGETS -> WeeklyTargetsCard(
                            targets = state.weeklyTargets, liveSets = liveCounts, onSelectTarget = onOpenWeeklyTarget,
                        )
                        HomeSection.RECENT_EXERCISES -> {
                            HomeSectionHeader("Recent exercises") {
                                TextButton(onClick = onViewAllExercises, modifier = Modifier.testTag("home_recent_view_all")) {
                                    Text("View all")
                                }
                                IconButton(onClick = onCreateExercise, modifier = Modifier.testTag("home_recent_create")) {
                                    Icon(FastIcons.Plus, contentDescription = "Create exercise")
                                }
                            }
                            if (state.recentExercises.isNotEmpty()) {
                                LazyRow(contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    items(state.recentExercises, key = { it.id }) { exercise ->
                                        RecentExerciseCard(exercise) { onOpenExercise(exercise.id) }
                                    }
                                }
                            }
                        }
                        HomeSection.COMMUNITY -> {
                            HomeSectionHeader("Community") {
                                TextButton(onClick = onOpenFeed) { Text("View feed") }
                            }
                            if (state.activity.isNotEmpty()) ActivityRow(state.activity, state.ranks, onOpenMember)
                        }
                        HomeSection.PLANNED -> HomePlannedWorkoutsSection(
                            plans = extrasState.upcomingPlans,
                            todayDetail = extrasState.todayPlanDetail,
                            hasLiveWorkout = state.draft != null,
                            startingPlanId = extrasState.startingPlanId,
                            onStartPlan = { id -> extras.startOrAddPlan(id, onOpenWorkout) },
                            onDeletePlan = { summary ->
                                extras.deletePlan(summary.id) {
                                    scope.launch {
                                        val result = snackbar.showSnackbar(
                                            message = "Plan \"${summary.title}\" deleted",
                                            actionLabel = "Undo",
                                            duration = SnackbarDuration.Short,
                                        )
                                        if (result == SnackbarResult.ActionPerformed) extras.undoDeletePlan()
                                    }
                                }
                            },
                            onCreatePlan = onCreatePlan,
                            onViewAllPlans = onOpenPlans,
                        )
                        HomeSection.SESSIONS -> {
                            HomeSectionHeader("Previous sessions") {
                                TextButton(onClick = onOpenHistory) { Text("See all") }
                            }
                            val sessions = state.recentSessions
                            when {
                                sessions == null -> SessionMessage(state.error ?: "Loading sessions…")
                                sessions.isEmpty() -> SessionMessage("Your finished workouts will show up here.")
                                else -> sessions.forEach { session ->
                                    key(session.id) {
                                        SessionRow(
                                            session = session,
                                            onClick = { onOpenSession(session.id) },
                                            onDelete = {
                                                viewModel.deleteSession(session.id)
                                                scope.launch {
                                                    val result = snackbar.showSnackbar(
                                                        message = "Workout deleted",
                                                        actionLabel = "Undo",
                                                        duration = SnackbarDuration.Long,
                                                    )
                                                    if (result == SnackbarResult.ActionPerformed) viewModel.undoDeleteSession()
                                                }
                                            },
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

    multiSessionIds?.let { ids ->
        val matching = state.recentSessions.orEmpty().filter { it.id in ids }.associateBy { it.id }
        AlertDialog(
            onDismissRequest = { multiSessionIds = null },
            title = { Text("Choose workout") },
            text = {
                Column {
                    ids.forEach { id ->
                        val summary = matching[id]
                        val title = summary?.let { it.displayTitle(uk) } ?: "Workout"
                        val subtitle = summary?.let { "${it.setCount} sets · ${dates.format(it.startedAt)}" }
                        ListItem(
                            modifier = Modifier.clickable {
                                multiSessionIds = null
                                onOpenSession(id)
                            },
                            headlineContent = { Text(title) },
                            supportingContent = subtitle?.let { { Text(it) } },
                        )
                        HorizontalDivider()
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = { multiSessionIds = null }) { Text("Close") }
            },
        )
    }

}

@Composable
private fun SessionRow(
    session: WorkoutSummary,
    onClick: () -> Unit,
    onDelete: () -> Unit,
) {
    val dismissState = rememberSwipeToDismissBoxState()
    LaunchedEffect(dismissState.currentValue) {
        if (dismissState.currentValue == SwipeToDismissBoxValue.EndToStart) {
            onDelete()
        }
    }
    SwipeToDismissBox(
        state = dismissState,
        modifier = Modifier.padding(horizontal = 16.dp).clip(RoundedCornerShape(18.dp)),
        enableDismissFromStartToEnd = false,
        backgroundContent = {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(MaterialTheme.colorScheme.errorContainer)
                    .padding(horizontal = 20.dp),
                contentAlignment = Alignment.CenterEnd,
            ) {
                Icon(FastIcons.Trash, contentDescription = "Delete workout", tint = MaterialTheme.colorScheme.onErrorContainer)
            }
        },
    ) {
        WorkoutSummaryRow(session, onClick = onClick)
    }
}

private fun liveMuscleUsage(draft: WorkoutDraft?, catalog: Map<String, Exercise>): List<MuscleUsageItem> =
    draft?.exercises.orEmpty().flatMap { exercise ->
        val entry = catalog[exercise.exerciseId] ?: return@flatMap emptyList()
        val sets = exercise.sets.count { it.metrics.hasWork }
        if (sets == 0) return@flatMap emptyList()
        if (entry.muscles.isEmpty()) {
            entry.categories.map { MuscleUsageItem(it, sets, exercises = listOf(MuscleUsageExercise(entry.name, sets.toDouble()))) }
        } else {
            entry.muscles.map {
                val weighted = sets * it.percent.coerceIn(0.0, 100.0) / 100.0
                MuscleUsageItem(it.name, sets, weighted, listOf(MuscleUsageExercise(entry.name, weighted)))
            }
        }
    }

@Composable
private fun SessionMessage(message: String) {
    Text(
        message, Modifier.padding(horizontal = 16.dp),
        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

/** iOS `HomeRecentExercisesView` card: icon and recency on top, the name at the bottom. */
@Composable
private fun RecentExerciseCard(exercise: RecentExercise, onClick: () -> Unit) {
    val recency = SessionCatalog.recencyLabel(exercise.lastUsedAt.toEpochMilli())
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(16.dp),
        color = DashboardSurface,
        modifier = Modifier
            .width(124.dp)
            .height(90.dp)
            .semantics { contentDescription = "${exercise.name}, last done $recency" },
    ) {
        Column(Modifier.padding(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ExerciseBadge(exercise.name, exercise.icon, type = exercise.type.wire, size = 24.dp, showsBackground = false)
                Spacer(Modifier.weight(1f))
                Text(
                    recency,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(start = 4.dp),
                )
            }
            Spacer(Modifier.weight(1f))
            Text(
                exercise.name,
                fontSize = 14.sp,
                lineHeight = 16.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun HomeSectionHeader(text: String, actions: @Composable () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(start = 16.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text, style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f).semantics { heading() })
        actions()
    }
}

@Composable
private fun FloatingStartButton(
    isStarting: Boolean,
    onClick: () -> Unit,
    onPositioned: (Float) -> Unit,
) {
    // iOS SessionActionBar in its Start state.
    space.sgym.core.designsystem.SessionActionBar(
        startedAtMillis = null,
        exerciseCount = 0,
        starting = isStarting,
        onClick = onClick,
        modifier = Modifier.padding(start = 20.dp, end = 20.dp, bottom = 64.dp)
            .onGloballyPositioned { onPositioned(it.boundsInRoot().center.y) }
            .testTag("floating_start_button"),
    )
}
