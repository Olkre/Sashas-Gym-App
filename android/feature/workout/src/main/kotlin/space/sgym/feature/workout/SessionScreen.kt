package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.core.content.ContextCompat
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.WeeklyTargetTile
import space.sgym.core.designsystem.PersonalRecordToastHost
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.NetworkImage
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.designsystem.StateMessage
import space.sgym.core.designsystem.bodymap.BodyMapCard
import space.sgym.core.model.CatalogFilterMode
import space.sgym.core.model.CatalogMuscleGroup
import space.sgym.core.model.CatalogQuery
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.PlanningTraces
import space.sgym.core.model.SessionCatalog
import space.sgym.core.model.othersDoing
import java.time.Instant

private const val FILTER_MODE_KEY = "workout.filterMode"

/**
 * The live workout, matching Fast Gym iOS `SessionViewController`: the break / elapsed / end
 * strip, the week's body map, the workout's exercises, then every exercise by muscle group.
 * Tapping a catalog card adds it (if needed) and opens its sheet, where sets are logged.
 * Filter pills, search and Create exercise sit at the bottom; searching hides the workout's
 * own cards so results start at the top.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WorkoutScreen(
    onClose: () -> Unit,
    onCreateExercise: (name: String?) -> Unit,
    onEditExercise: (String) -> Unit,
    onOpenMember: (String) -> Unit,
    onOpenCommunity: () -> Unit,
    onOpenHistory: () -> Unit = {},
    onOpenPlans: () -> Unit = {},
    onOpenOneRepMax: () -> Unit = {},
    onOpenCoach: () -> Unit = {},
    onOpenWeeklyTarget: (String) -> Unit = {},
    pendingCreatedExerciseId: String? = null,
    onConsumeCreatedExercise: () -> Unit = {},
    viewModel: WorkoutViewModel = hiltViewModel(),
    partnerViewModel: PartnerWorkoutViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbarHostState = remember { SnackbarHostState() }
    val context = LocalContext.current
    val focus = LocalFocusManager.current
    val haptics = LocalHapticFeedback.current
    var confirm by rememberSaveable { mutableStateOf<String?>(null) }
    var showStartTimePicker by rememberSaveable { mutableStateOf(false) }
    var showPhotoDialog by rememberSaveable { mutableStateOf(false) }
    var showScrubLesson by rememberSaveable { mutableStateOf(false) }
    val partnerState by partnerViewModel.state.collectAsStateWithLifecycle()
    val quickLinks by partnerViewModel.quickLinks.collectAsStateWithLifecycle()
    var showPartnerDialog by rememberSaveable { mutableStateOf(false) }
    val link = partnerState.link
    var quickInvite by remember(link?.invitation?.id) { mutableStateOf<space.sgym.core.data.WorkoutPartner?>(null) }
    quickInvite?.let { person ->
        ConfirmWorkoutLink(person, link?.invitation != null, onConfirm = {
            quickInvite = null
            showPartnerDialog = true
            partnerViewModel.invite(person)
        }, onDismiss = { quickInvite = null })
    }
    var showGridMenu by remember { mutableStateOf(false) }

    LaunchedEffect(showGridMenu) {
        if (showGridMenu) partnerViewModel.loadQuickLinks()
    }
    LaunchedEffect(state.draft?.sessionId) {
        if (state.draft != null) partnerViewModel.pingPresence()
    }
    LaunchedEffect(state.isLoaded, state.draft?.sessionId, state.inputScrubFamiliar) {
        if (state.isLoaded && state.draft != null && !state.inputScrubFamiliar) {
            showScrubLesson = true
        }
    }
    if (showScrubLesson) {
        InputScrubLessonSheet(
            unit = state.unit,
            onDismiss = { showScrubLesson = false },
            onMarkFamiliar = viewModel::markInputScrubFamiliar,
        )
    }

    // Catalog filters. The pill mode is remembered across launches, like iOS.
    val prefs = remember { context.getSharedPreferences("workout", Context.MODE_PRIVATE) }
    // AI plan under the body map (iOS): "Plan this session", the plan card, and "Hide for today".
    val planPrefs = remember { PlanPrefs(prefs) }
    val planState by viewModel.planState.collectAsStateWithLifecycle()
    var aiPlanHidden by remember { mutableStateOf(planPrefs.hiddenToday) }
    var adjustingPlan by remember { mutableStateOf(false) }
    val timeZone = remember { java.util.TimeZone.getDefault().id }
    LaunchedEffect(Unit) { viewModel.refreshPlan() }
    var filterMode by remember {
        mutableStateOf(runCatching { CatalogFilterMode.valueOf(prefs.getString(FILTER_MODE_KEY, null) ?: "") }.getOrDefault(CatalogFilterMode.TYPES))
    }
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var searchFocused by remember { mutableStateOf(false) }
    var selectedTypeWire by rememberSaveable { mutableStateOf<String?>(null) }
    var selectedMuscleName by rememberSaveable { mutableStateOf<String?>(null) }
    val selectedType = selectedTypeWire?.let(ExerciseType::fromWire)
    val selectedMuscle = selectedMuscleName?.let { name -> CatalogMuscleGroup.entries.firstOrNull { it.name == name } }
    var openExerciseId by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(pendingCreatedExerciseId, state.catalog) {
        val createdId = pendingCreatedExerciseId ?: return@LaunchedEffect
        if (viewModel.addExerciseById(createdId) != null) {
            searchQuery = ""
            focus.clearFocus()
            openExerciseId = createdId
            onConsumeCreatedExercise()
        }
    }
    var revealedCardId by remember { mutableStateOf<String?>(null) }
    val rowStates = remember { mutableMapOf<CatalogMuscleGroup, LazyListState>() }
    val listState = rememberLazyListState()

    val draft = state.draft
    val summary = state.summary

    val photoPicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia(),
        onResult = { uri -> if (uri != null) viewModel.uploadPhoto(context, uri) },
    )
    var notificationPermissionGranted by remember {
        mutableStateOf(
            Build.VERSION.SDK_INT < 33 ||
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED,
        )
    }
    val notificationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        notificationPermissionGranted = granted
        if (granted && draft != null) WorkoutNotificationNotifier.update(context, draft, state.restNotificationEnabled)
    }

    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                is WorkoutEvent.ExerciseRemoved -> {
                    // iOS UndoToast: five seconds to take it back.
                    val result = kotlinx.coroutines.withTimeoutOrNull(5_000) {
                        snackbarHostState.showSnackbar(
                            message = "Removed ${event.exerciseName}",
                            actionLabel = "Undo",
                            duration = SnackbarDuration.Indefinite,
                        )
                    }
                    if (result == SnackbarResult.ActionPerformed) viewModel.undoRemoveExercise()
                }
                is WorkoutEvent.PrCelebrated -> Unit
                is WorkoutEvent.PhotoUploadFailed -> snackbarHostState.showSnackbar(event.message, duration = SnackbarDuration.Short)
                is WorkoutEvent.PlanGenerated -> planPrefs.record(event.seconds)
                is WorkoutEvent.PlanFailed -> snackbarHostState.showSnackbar(event.message, duration = SnackbarDuration.Short)
                is WorkoutEvent.PlanAdded -> {
                    val skipped = if (event.skipped.isEmpty()) "" else " · Skipped: ${event.skipped.joinToString(", ")}"
                    try {
                        val result = snackbarHostState.showSnackbar(
                            message = "Added ${event.title}$skipped",
                            actionLabel = "Undo",
                            duration = SnackbarDuration.Short,
                        )
                        if (result == SnackbarResult.ActionPerformed) viewModel.undoPlanAdd()
                    } finally {
                        viewModel.commitPlanAdd()
                    }
                }
            }
        }
    }

    if (summary != null) {
        SessionSummaryScreen(
            summary = summary,
            unit = state.unit,
            onDone = {
                viewModel.clearSummary()
                onClose()
            },
        )
        return
    }

    // Leave once the workout is finished or discarded (or was never started).
    var hadDraft by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(state.isLoaded, draft == null) {
        if (draft != null) hadDraft = true
        else if (state.isLoaded && hadDraft) onClose()
    }

    val restEndsAt = draft?.restEndsAtMillis
    val restRemaining = produceRestRemaining(restEndsAt)
    val isRestActive = restEndsAt != null
    val searching = searchFocused || searchQuery.isNotBlank()

    // Starting a search shows results from the top.
    LaunchedEffect(searching) { if (searching) listState.scrollToItem(0) }
    BackHandler(enabled = searching) {
        searchQuery = ""
        focus.clearFocus()
    }

    val catalogById = remember(state.catalog) { state.catalog.associateBy { it.id } }
    // Body map: muscles worked this week (server) or in this workout (from the local draft).
    var bodyMapSession by rememberSaveable { mutableStateOf(false) }
    val sessionMuscleUsage = remember(state.draft, catalogById) {
        state.draft?.let { space.sgym.core.model.SessionSummaryBuilder.build(it, catalogById).muscleUsage }.orEmpty()
    }
    val liveCounts = remember(draft, catalogById) { SessionCatalog.sessionSetCounts(draft, catalogById) }
    val mapTargets = remember(state.weeklyTargets, liveCounts) {
        state.weeklyTargets.filter { it.id != "all" }.map {
            it.copy(currentSets = it.currentSets + (liveCounts[it.name.lowercase()] ?: 0))
        }
    }
    val addedIds = remember(draft?.exercises) { draft?.exercises?.map { it.exerciseId }?.toSet().orEmpty() }
    val query = CatalogQuery(text = searchQuery, type = selectedType, muscleGroup = selectedMuscle)
    val sections = remember(state.catalog, query, state.lastUsed, addedIds, state.weeklyTargets, draft?.exercises) {
        val ranked = SessionCatalog.rank(state.catalog, query, state.lastUsed)
        val ranks = SessionCatalog.weeklyRanks(state.weeklyTargets, SessionCatalog.sessionSetCounts(draft, catalogById))
        SessionCatalog.sections(ranked, addedIds, ranks, query)
    }
    val othersDoing by viewModel.othersDoing.collectAsStateWithLifecycle()
    val othersById = remember(othersDoing) { othersDoing.associateBy { it.id } }
    val othersRow = remember(othersDoing, catalogById, addedIds, query) {
        SessionCatalog.othersDoing(othersDoing, catalogById, addedIds, query)
    }
    val othersRowState = remember { LazyListState() }
    val showsGrid = sections.isNotEmpty() && (selectedMuscle != null || sections.size <= 2)
    val types = remember(state.catalog, selectedType) { SessionCatalog.types(state.catalog, selectedType) }
    val scopes = remember(filterMode, types) { filterScopes(filterMode, types) }
    val selectedScope = when {
        filterMode == CatalogFilterMode.TYPES && selectedType != null -> types.indexOf(selectedType) + 1
        filterMode == CatalogFilterMode.MUSCLES && selectedMuscle != null -> selectedMuscle.ordinal + 1
        else -> 0
    }
    val createMatchName = searchQuery.trim().takeIf { it.isNotEmpty() && state.catalog.isNotEmpty() }

    fun setMode(mode: CatalogFilterMode) {
        filterMode = mode
        prefs.edit().putString(FILTER_MODE_KEY, mode.name).apply()
    }
    fun clearFilters() {
        selectedTypeWire = null
        selectedMuscleName = null
    }
    // Selecting or clearing a category keeps the reader's place in the list.
    fun selectMuscle(group: CatalogMuscleGroup) {
        setMode(CatalogFilterMode.MUSCLES)
        selectedTypeWire = null
        selectedMuscleName = group.name
    }
    fun addAndOpen(exercise: Exercise) {
        if (exercise.id !in addedIds) viewModel.addExercise(exercise)
        // An open search closes before the sheet opens.
        if (searching) {
            searchQuery = ""
            focus.clearFocus()
        }
        openExerciseId = exercise.id
    }

    if (showPartnerDialog && draft != null && openExerciseId == null) {
        PartnerWorkoutDialog(
            viewModel = partnerViewModel,
            exercises = draft.exercises,
            onOpenExercise = { openExerciseId = it },
            onOpenMember = onOpenMember,
            onOpenCommunity = onOpenCommunity,
            onDismiss = { showPartnerDialog = false },
        )
    }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbarHostState, Modifier.padding(bottom = 140.dp)) { data -> UndoToast(data) } },
        containerColor = MaterialTheme.colorScheme.surfaceContainer,
        topBar = {
            TopAppBar(
                title = { },
                navigationIcon = {
                    Surface(
                        shape = CircleShape,
                        color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.7f),
                        modifier = Modifier.padding(start = 12.dp).size(44.dp),
                    ) {
                        IconButton(onClick = onClose) {
                            Icon(FastIcons.Back, contentDescription = "Back", modifier = Modifier.size(20.dp))
                        }
                    }
                },
                actions = {
                    Box(modifier = Modifier.padding(end = 12.dp)) {
                        Surface(
                            shape = CircleShape,
                            color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.7f),
                            modifier = Modifier.size(44.dp),
                        ) {
                            IconButton(onClick = { showGridMenu = true }) {
                                Icon(
                                    painter = painterResource(DesignR.drawable.ic_grid),
                                    contentDescription = "Training features",
                                    modifier = Modifier.size(20.dp),
                                )
                            }
                        }
                        DropdownMenu(
                            expanded = showGridMenu,
                            onDismissRequest = { showGridMenu = false },
                            shape = RoundedCornerShape(18.dp),
                        ) {
                            Text(
                                "Workout photo",
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                            )
                            DropdownMenuItem(
                                text = { Text(if (draft?.imageUrl != null) "View Photo" else "Add Photo") },
                                leadingIcon = { Icon(imageVector = FastIcons.Photo, contentDescription = null) },
                                onClick = {
                                    showGridMenu = false
                                    if (draft?.imageUrl != null) showPhotoDialog = true
                                    else photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                                },
                            )
                            HorizontalDivider()
                            // iOS grid menu: the AI plan toggle brings back today's dismissed plan or hides it until tomorrow.
                            DropdownMenuItem(
                                text = { Text("AI plan") },
                                leadingIcon = { Icon(FastIcons.Sparkles, contentDescription = null) },
                                trailingIcon = { if (!aiPlanHidden) Icon(FastIcons.Checkmark, contentDescription = "On") },
                                onClick = {
                                    showGridMenu = false
                                    aiPlanHidden = !aiPlanHidden
                                    planPrefs.hiddenToday = aiPlanHidden
                                    if (!aiPlanHidden) {
                                        viewModel.restoreDismissedPlan()
                                        viewModel.refreshPlan()
                                    }
                                },
                            )
                            HorizontalDivider()
                            DropdownMenuItem(
                                text = { Text("Workout history") },
                                leadingIcon = { Icon(FastIcons.History, contentDescription = null) },
                                onClick = { showGridMenu = false; onOpenHistory() },
                            )
                            DropdownMenuItem(
                                text = { Text("Workout plans") },
                                leadingIcon = { Icon(FastIcons.Clipboard, contentDescription = null) },
                                onClick = { showGridMenu = false; onOpenPlans() },
                            )
                            DropdownMenuItem(
                                text = { Text("1RM calculator") },
                                leadingIcon = { Icon(painterResource(DesignR.drawable.ic_function), contentDescription = null) },
                                onClick = { showGridMenu = false; onOpenOneRepMax() },
                            )
                            if (state.aiEnabled) {
                                DropdownMenuItem(
                                    text = { Text("Coach") },
                                    leadingIcon = { Icon(FastIcons.Sparkles, contentDescription = null) },
                                    onClick = { showGridMenu = false; onOpenCoach() },
                                )
                            }
                            DropdownMenuItem(
                                text = { Text("Input scrubbing") },
                                leadingIcon = { Icon(painterResource(DesignR.drawable.ic_bolt), contentDescription = null) },
                                onClick = { showGridMenu = false; showScrubLesson = true },
                            )
                            if (partnerState.link?.roomForMore != false && quickLinks.isNotEmpty()) {
                                quickLinks.filter { link?.partner(it.userId) == null }.take(4).forEach { person ->
                                    DropdownMenuItem(
                                        text = {
                                            Column {
                                                val name = person.asPartner().firstName
                                                Text(if (link?.invitation == null) "Link with $name" else "Add $name")
                                                val minutes = ((System.currentTimeMillis() - person.since.toLong()) / 60_000).coerceAtLeast(0)
                                                val elapsed = if (minutes < 60) "$minutes min" else "${minutes / 60} h ${minutes % 60} min"
                                                Text(
                                                    if (person.status == "live") "Training · $elapsed" else "Online",
                                                    style = MaterialTheme.typography.bodySmall,
                                                )
                                            }
                                        },
                                        leadingIcon = { PartnerPhoto(person.asPartner(), 32.dp) },
                                        onClick = {
                                            showGridMenu = false
                                            quickInvite = person.asPartner()
                                        },
                                    )
                                }
                            }
                            DropdownMenuItem(
                                text = { Text(if (partnerState.link?.allPartners?.isNotEmpty() == true) "Manage workout partners" else "Workout together") },
                                leadingIcon = { Icon(FastIcons.Person, contentDescription = null) },
                                onClick = { showGridMenu = false; showPartnerDialog = true },
                            )
                            HorizontalDivider()
                            DropdownMenuItem(
                                text = { Text("Change start time") },
                                leadingIcon = { Icon(FastIcons.Calendar, contentDescription = null) },
                                onClick = { showGridMenu = false; showStartTimePicker = true },
                            )
                            DropdownMenuItem(
                                text = { Text("Create exercise") },
                                leadingIcon = { Icon(FastIcons.Plus, contentDescription = null) },
                                onClick = { showGridMenu = false; onCreateExercise(null) },
                            )
                            HorizontalDivider()
                            DropdownMenuItem(
                                text = { Text("Discard workout", color = MaterialTheme.colorScheme.error) },
                                leadingIcon = { Icon(FastIcons.Trash, contentDescription = null, tint = MaterialTheme.colorScheme.error) },
                                onClick = { showGridMenu = false; confirm = "discard" },
                            )
                        }
                    }
                },
                windowInsets = TopAppBarDefaults.windowInsets,
                colors = TopAppBarDefaults.topAppBarColors(containerColor = Color.Transparent),
            )
        },
    ) { padding ->
        when {
            !state.isLoaded -> LoadingState(padding = padding)
            draft == null -> StateMessage("No workout in progress.", padding = padding)
            else -> Box(Modifier.fillMaxSize().imePadding()) {
                var bottomBarHeightPx by remember { mutableIntStateOf(0) }
                val bottomBarHeight = if (bottomBarHeightPx == 0) 170.dp else with(LocalDensity.current) { bottomBarHeightPx.toDp() }
                LazyColumn(
                    state = listState,
                    modifier = Modifier
                        .fillMaxSize()
                        .testTag("workout_list"),
                    contentPadding = PaddingValues(
                        top = padding.calculateTopPadding(),
                        bottom = bottomBarHeight,
                    ),
                ) {
                    item(key = "controls") {
                        SessionControlStrip(
                            draft = draft,
                            isRestActive = isRestActive,
                            restRemaining = restRemaining,
                            selectedBreakDuration = state.breakSeconds,
                            onSelectBreakDuration = viewModel::setBreakSeconds,
                            onToggleBreak = { if (isRestActive) viewModel.stopRest() else viewModel.startBreak() },
                            onEnableBreakNotifications = if (state.restNotificationEnabled && !notificationPermissionGranted) {
                                { notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS) }
                            } else null,
                            onEditStartTime = { showStartTimePicker = true },
                            // iOS: the tile asks "Confirm" for three seconds; the second tap ends or cancels.
                            onEndConfirmed = { if (draft.exercises.isEmpty()) viewModel.discard() else viewModel.finish() },
                        )
                        Spacer(Modifier.height(12.dp))
                    }

                    if (!searching) {
                        item(key = "overview") {
                            val overviewPages = if (state.weeklyTargets.isNotEmpty()) 2 else 1
                            val overviewPager = rememberPagerState(pageCount = { overviewPages })
                            val overviewScope = rememberCoroutineScope()
                            Box {
                                HorizontalPager(
                                    state = overviewPager,
                                    modifier = Modifier.fillMaxWidth(),
                                ) { page ->
                                    if (page == 0) {
                                        val period = if (bodyMapSession) "This session" else "This week"
                                        BodyMapCard(
                                            rawItems = if (bodyMapSession) sessionMuscleUsage else state.weeklyMuscleUsage + sessionMuscleUsage,
                                            weeklyTargets = if (bodyMapSession) null else mapTargets,
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .padding(horizontal = PAGE_GUTTER),
                                            periodLabel = period,
                                            containerColor = MaterialTheme.colorScheme.surface,
                                            compactWorkout = true,
                                            revealKey = period,
                                            headerAction = {
                                                BodyMapPeriodToggle(session = bodyMapSession, onChange = { bodyMapSession = it })
                                            },
                                        )
                                    } else {
                                        val liveTotal = state.weeklyTargets.filter { it.id != "all" }
                                            .sumOf { liveCounts[it.name.lowercase()] ?: 0 }
                                        fun pending(target: space.sgym.core.model.WeeklyTarget) =
                                            if (target.id == "all") liveTotal else liveCounts[target.name.lowercase()] ?: 0
                                        val targets = state.weeklyTargets.sortedWith(
                                            compareBy<space.sgym.core.model.WeeklyTarget> { it.id == "all" }
                                                .thenBy { if (it.targetSets > 0) (it.currentSets + pending(it)).toDouble() / it.targetSets else 1.0 }
                                                .thenBy { it.lastTrainedAt ?: Instant.EPOCH },
                                        )
                                        val columns = if (LocalDensity.current.fontScale >= 1.4f) 1 else 2
                                        Column(
                                            Modifier.fillMaxWidth().padding(horizontal = PAGE_GUTTER),
                                            verticalArrangement = Arrangement.spacedBy(6.dp),
                                        ) {
                                            Text(
                                                "This week's target",
                                                modifier = Modifier.padding(top = 14.dp, bottom = 12.dp, end = 58.dp),
                                                style = MaterialTheme.typography.titleMedium,
                                            )
                                            targets.chunked(columns).forEach { row ->
                                                Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                    row.forEach { target ->
                                                        val live = pending(target)
                                                        val recency = space.sgym.core.model.weeklyTargetRecency(target.lastTrainedAt, live)
                                                        WeeklyTargetTile(target, live, recency, Modifier.weight(1f).fillMaxHeight()) {
                                                            onOpenWeeklyTarget(target.name)
                                                        }
                                                    }
                                                    if (row.size < columns) Spacer(Modifier.weight(1f))
                                                }
                                            }
                                        }
                                    }
                                }
                                if (overviewPages > 1) {
                                    Row(
                                        modifier = Modifier.align(Alignment.TopEnd).padding(end = 28.dp, top = 10.dp)
                                            .clip(CircleShape).background(MaterialTheme.colorScheme.surfaceContainerLow)
                                            .clickable(onClickLabel = if (overviewPager.currentPage == 0) "Show weekly targets" else "Show body map") {
                                                overviewScope.launch { overviewPager.animateScrollToPage(1 - overviewPager.currentPage) }
                                            }
                                            .padding(horizontal = 11.dp, vertical = 12.dp),
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    ) {
                                        repeat(overviewPages) { idx ->
                                            Box(Modifier.size(6.dp).clip(CircleShape).background(
                                                if (overviewPager.currentPage == idx) MaterialTheme.colorScheme.onSurface
                                                else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.3f),
                                            ))
                                        }
                                    }
                                }
                            }
                            Spacer(Modifier.height(12.dp))
                        }
                        val plan = planState.plan
                        // Offered only before the first exercise: once the workout has content, a plan isn't the next step.
                        val showsPlanPrompt = !aiPlanHidden && plan == null && planState.loaded &&
                            (planState.phase != PlanPhase.IDLE || draft.exercises.isEmpty())
                        if (!aiPlanHidden && plan != null) {
                            item(key = "plan-card") {
                                PlanSuggestionCard(
                                    plan = plan,
                                    catalog = state.catalog,
                                    unit = state.unit,
                                    workoutHasExercises = draft.exercises.isNotEmpty(),
                                    adding = planState.adding,
                                    adjusting = planState.adjusting,
                                    onStart = viewModel::startPlan,
                                    onAdjust = { adjustingPlan = true },
                                    onDismiss = {
                                        // Hides AI planning for the rest of the day; the grid menu's "AI plan" brings it back.
                                        aiPlanHidden = true
                                        planPrefs.hiddenToday = true
                                        viewModel.dismissPlan()
                                    },
                                    modifier = Modifier
                                        .padding(horizontal = PAGE_GUTTER)
                                        .padding(bottom = 12.dp)
                                        .animateItem()
                                        .blurIn(plan.id, 50),
                                )
                            }
                        } else if (showsPlanPrompt) {
                            item(key = "plan-prompt") {
                                val traces = remember(planState.phase == PlanPhase.IDLE) { PlanningTraces.lines(state.weeklyTargets) }
                                PlanSessionPrompt(
                                    phase = planState.phase,
                                    traces = traces,
                                    expectedSeconds = remember(planState.phase == PlanPhase.IDLE) { planPrefs.expectedSeconds },
                                    onClick = {
                                        haptics.performHapticFeedback(HapticFeedbackType.ContextClick)
                                        viewModel.generatePlan(timeZone)
                                    },
                                    modifier = Modifier
                                        .padding(horizontal = PAGE_GUTTER)
                                        .padding(bottom = 12.dp)
                                        .animateItem()
                                        .blurIn(Unit, 50),
                                )
                            }
                        }
                        items(draft.exercises, key = { "session-${it.exerciseId}" }) { exercise ->
                            SessionExerciseCard(
                                exercise = exercise,
                                unit = state.unit,
                                revealed = revealedCardId == exercise.exerciseId,
                                onRevealChange = { revealedCardId = if (it) exercise.exerciseId else null },
                                onOpen = { revealedCardId = null; openExerciseId = exercise.exerciseId },
                                onRemove = {
                                    revealedCardId = null
                                    viewModel.removeExercise(exercise.exerciseId)
                                },
                                modifier = Modifier.animateItem(),
                            )
                        }
                        if (draft.exercises.isNotEmpty()) item(key = "session-gap") { Spacer(Modifier.height(8.dp)) }
                        val nextStrip = state.nextExercises?.strip(
                            exercises = draft.exercises.map { it.exerciseId to it.sets.size },
                            hidden = state.hiddenNextIds,
                            available = catalogById.keys,
                            hasActiveSession = true,
                        )
                        if (nextStrip != null && nextStrip.items.isNotEmpty()) {
                            item(key = "next-strip") {
                                Column(
                                    Modifier.fillMaxWidth().padding(bottom = 10.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp),
                                ) {
                                    Row(
                                        Modifier.fillMaxWidth().padding(horizontal = PAGE_GUTTER),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(
                                            nextStrip.usualExerciseCount?.let { "Next · Usually ~$it exercises" } ?: "Up next",
                                            style = MaterialTheme.typography.titleSmall,
                                            fontWeight = FontWeight.SemiBold,
                                        )
                                    }
                                    LazyRow(
                                        contentPadding = PaddingValues(horizontal = PAGE_GUTTER),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    ) {
                                        items(nextStrip.items, key = { it.exerciseId }) { nextItem ->
                                            val ex = catalogById[nextItem.exerciseId] ?: return@items
                                            Card(
                                                shape = RoundedCornerShape(16.dp),
                                                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                                                modifier = Modifier.width(210.dp),
                                            ) {
                                                Row(
                                                    Modifier.heightIn(min = 60.dp).height(IntrinsicSize.Min),
                                                    verticalAlignment = Alignment.CenterVertically,
                                                ) {
                                                    Column(
                                                        modifier = Modifier.weight(1f).fillMaxHeight()
                                                            .clickable(onClickLabel = "Add ${ex.name}") { addAndOpen(ex) }
                                                            .padding(start = 12.dp, top = 8.dp, bottom = 8.dp),
                                                        verticalArrangement = Arrangement.Center,
                                                    ) {
                                                        Text(ex.name, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                                        Text(
                                                            nextItem.reason(),
                                                            style = MaterialTheme.typography.labelSmall,
                                                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                                                            maxLines = 1,
                                                            overflow = TextOverflow.Ellipsis,
                                                        )
                                                    }
                                                    IconButton(
                                                        onClick = { viewModel.hideNextExercise(nextItem.exerciseId) },
                                                        modifier = Modifier.size(48.dp),
                                                    ) {
                                                        Icon(
                                                            FastIcons.Xmark,
                                                            contentDescription = "Dismiss ${ex.name} suggestion",
                                                            modifier = Modifier.size(16.dp),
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

                    if (searching && state.aiEnabled) {
                        item(key = "coach-search") {
                            WorkoutCoachSearchSection(
                                searchText = searchQuery,
                                draft = draft,
                                catalog = state.catalog,
                                onAddAndOpen = ::addAndOpen,
                                onUpdateStartTime = viewModel::updateStartTime,
                            )
                        }
                    }

                    // iOS "Others are doing": leads the catalog while nothing is searched or filtered.
                    if (othersRow.isNotEmpty()) {
                        item(key = "header-others") { OthersDoingHeader(Modifier.animateItem()) }
                        item(key = "row-others") {
                            OthersDoingRow(
                                exercises = othersRow,
                                state = othersRowState,
                                activity = othersById,
                                onTap = ::addAndOpen,
                            )
                        }
                    }
                    if (sections.isEmpty()) {
                        item(key = "empty") {
                            EmptyCatalogMessage(
                                catalogLoaded = state.catalog.isNotEmpty(),
                                searchText = searchQuery.trim(),
                            )
                        }
                    }
                    sections.forEach { section ->
                        item(key = "header-${section.group.name}") {
                            CatalogHeader(
                                section = section,
                                selected = selectedMuscle == section.group,
                                onToggle = {
                                    if (selectedMuscle == section.group) clearFilters() else selectMuscle(section.group)
                                },
                                modifier = Modifier.animateItem(),
                            )
                        }
                        if (showsGrid) {
                            val rows = section.exercises.chunked(3)
                            items(rows.size, key = { "grid-${section.group.name}-$it" }) { index ->
                                CatalogGridRow(rows[index], addedIds, state.lastUsed, searchQuery, ::addAndOpen)
                            }
                        } else {
                            item(key = "row-${section.group.name}") {
                                CatalogCardRow(
                                    exercises = section.exercises,
                                    state = rowStates.getOrPut(section.group) { LazyListState() },
                                    addedIds = addedIds,
                                    lastUsed = state.lastUsed,
                                    highlight = searchQuery,
                                    onTap = ::addAndOpen,
                                )
                            }
                        }
                    }
                }

                SessionBottomBar(
                    scopes = scopes,
                    selectedIndex = selectedScope,
                    onSelect = { index ->
                        if (index == 0) clearFilters()
                        else when (filterMode) {
                            CatalogFilterMode.TYPES -> { selectedMuscleName = null; selectedTypeWire = types[index - 1].wire }
                            CatalogFilterMode.MUSCLES -> { selectedTypeWire = null; selectedMuscleName = CatalogMuscleGroup.entries[index - 1].name }
                        }
                    },
                    onToggleMode = {
                        setMode(if (filterMode == CatalogFilterMode.TYPES) CatalogFilterMode.MUSCLES else CatalogFilterMode.TYPES)
                        clearFilters()
                    },
                    modeLabel = if (filterMode == CatalogFilterMode.TYPES) "Filter by muscles" else "Filter by exercise types",
                    query = searchQuery,
                    onQueryChange = { searchQuery = it },
                    onSearchFocusChange = { searchFocused = it },
                    onCreateExercise = { onCreateExercise(null) },
                    createMatchName = createMatchName,
                    onCreateMatch = { onCreateExercise(createMatchName) },
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .onSizeChanged { bottomBarHeightPx = it.height },
                )
            }
        }
    }

    val openId = openExerciseId
    if (openId != null && draft != null) {
        // Opening a partner-only row must not add it (or their sets) to my workout.
        val sharedRow = if (showPartnerDialog) link?.allPartners?.firstNotNullOfOrNull { partner ->
            partner.exercises.firstOrNull { it.exerciseId == openId }
        } else null
        val missingOwn = showPartnerDialog && openId !in addedIds
        val pages = when {
            !showPartnerDialog -> draft.exercises
            missingOwn -> listOfNotNull(sharedRow?.copy(sets = emptyList())?.asDraft())
            else -> draft.exercises.filter { it.exerciseId == openId }
        }
        ExerciseSheet(
            partnerViewModel = partnerViewModel,
            startExerciseId = openId,
            exercises = pages,
            openedFromGroup = showPartnerDialog,
            missingOwn = missingOwn,
            onAddToWorkout = catalogById[openId]?.let { exercise -> { viewModel.addExercise(exercise) } },
            progress = state.progressMap,
            unit = state.unit,
            restRemaining = if (isRestActive) restRemaining else null,
            onStartBreak = viewModel::startBreak,
            onStopBreak = viewModel::stopRest,
            onPageChange = { openExerciseId = it },
            onClose = { openExerciseId = null },
            onLogSet = viewModel::logSet,
            onUpdateSet = viewModel::updateSet,
            onCopySet = viewModel::copySet,
            onRemoveSet = viewModel::removeSet,
            onUpdateNote = viewModel::updateSetNotes,
            onEditExercise = onEditExercise,
            onRemoveExercise = viewModel::removeExercise,
            plannedTargets = draft.plannedTargets,
            onConsumePlanned = viewModel::consumePlannedTarget,
            onReorderSets = viewModel::reorderSets,
            onResolveLiveSuggestion = viewModel::resolveLiveSetSuggestion,
            onSuggestionAccepted = viewModel::trackSuggestionAccepted,
            recordSetIds = state.recordSetIds,
            onReplayRecord = viewModel::replayRecord,
            recordToast = state.activePr,
            onRecordToastDismissed = viewModel::dismissPr,
        )
    } else {
        // Over the page, so a record never pushes the layout around. With a sheet open, the sheet shows it.
        PersonalRecordToastHost(state.activePr, onDismissed = viewModel::dismissPr)
    }

    if (adjustingPlan) {
        AdjustPlanDialog(
            onDismiss = { adjustingPlan = false },
            onAdjust = { request ->
                adjustingPlan = false
                viewModel.adjustPlan(request, timeZone)
            },
        )
    }

    when (confirm) {
        "discard" -> ConfirmDialog(
            title = "Discard workout?",
            text = "This deletes the workout and its sets everywhere, including on your other devices.",
            confirmLabel = "Discard",
            onConfirm = { viewModel.discard(); confirm = null },
            onDismiss = { confirm = null },
        )
    }

    if (showStartTimePicker && draft != null) {
        StartTimePickerDialog(
            currentStartedAtMillis = draft.startedAtMillis,
            onDismiss = { showStartTimePicker = false },
            onSave = {
                viewModel.updateStartTime(it)
                showStartTimePicker = false
            },
        )
    }

    val photoUrl = draft?.imageUrl
    if (showPhotoDialog && photoUrl != null) {
        PhotoPreviewDialog(
            imageUrl = photoUrl,
            onReplace = {
                showPhotoDialog = false
                photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            },
            onRemove = {
                showPhotoDialog = false
                viewModel.removePhoto()
            },
            onDismiss = { showPhotoDialog = false },
        )
    }
}

/** No category matched: a hint, or (while searching) the reason the Create button is offered. */
@Composable
private fun EmptyCatalogMessage(catalogLoaded: Boolean, searchText: String) {
    Column(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = 20.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        when {
            !catalogLoaded -> Text("Exercises are still loading", color = MaterialTheme.colorScheme.onSurfaceVariant)
            searchText.isNotEmpty() -> {
                Text("No exercises match “$searchText”", style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(6.dp))
                Text(
                    "Check the spelling or filter, or create it as a new exercise.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                )
            }
            else -> Text("Try another muscle, name, or equipment", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun PhotoPreviewDialog(
    imageUrl: String,
    onReplace: () -> Unit,
    onRemove: () -> Unit,
    onDismiss: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Workout photo") },
        text = {
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                NetworkImage(
                    url = imageUrl,
                    contentDescription = "Workout photo preview",
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(260.dp),
                    shape = RoundedCornerShape(12.dp),
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onReplace) {
                Text("Replace")
            }
        },
        dismissButton = {
            Row {
                TextButton(onClick = onRemove) {
                    Text("Remove", color = MaterialTheme.colorScheme.error)
                }
                TextButton(onClick = onDismiss) {
                    Text("Close")
                }
            }
        },
    )
}

@Composable
private fun ConfirmDialog(title: String, text: String, confirmLabel: String, onConfirm: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = { Text(text) },
        confirmButton = { TextButton(onClick = onConfirm) { Text(confirmLabel) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

/** The period pill switches the map between this week and this workout. */
@Composable
private fun BodyMapPeriodToggle(session: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.surfaceContainerLow)
            .clickable(onClickLabel = if (session) "Show this week" else "Show this session") { onChange(!session) }
            .padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(if (session) FastIcons.Calendar else FastIcons.Dumbbell, contentDescription = null, modifier = Modifier.size(18.dp))
        Text(if (session) "This week" else "This session", style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
    }
}
