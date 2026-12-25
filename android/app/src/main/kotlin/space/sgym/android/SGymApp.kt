package space.sgym.android

import android.animation.ValueAnimator
import androidx.activity.compose.BackHandler
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavBackStack
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.entryProvider
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import androidx.navigation3.ui.defaultTransitionSpec
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.DashboardSurface
import space.sgym.core.designsystem.FastIcons
import space.sgym.core.designsystem.NetworkImage
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.User
import space.sgym.core.model.WorkoutDraft
import space.sgym.feature.coach.CoachIcon
import space.sgym.feature.coach.navigation.CoachRoute
import space.sgym.feature.coach.navigation.coachEntries
import space.sgym.feature.exercises.navigation.ExerciseDetailRoute
import space.sgym.feature.exercises.navigation.ExerciseEditRoute
import space.sgym.feature.exercises.navigation.ExerciseLibraryRoute
import space.sgym.feature.exercises.navigation.exerciseEntries
import space.sgym.feature.history.SessionDeletionSnackbarHost
import space.sgym.feature.history.navigation.HistoryRoute
import space.sgym.feature.history.navigation.PlansRoute
import space.sgym.feature.history.navigation.SavedWorkoutEditorRoute
import space.sgym.feature.history.navigation.SessionDetailRoute
import space.sgym.feature.history.navigation.historyEntries
import space.sgym.feature.home.navigation.CommunityProfileRoute
import space.sgym.feature.home.navigation.HomeRoute
import space.sgym.feature.home.navigation.LeaderboardRoute
import space.sgym.feature.home.navigation.homeEntries
import space.sgym.feature.settings.navigation.BodyWeightRoute
import space.sgym.feature.settings.navigation.OneRepMaxRoute
import space.sgym.feature.settings.navigation.PoliciesRoute
import space.sgym.feature.settings.navigation.SettingsRoute
import space.sgym.feature.settings.navigation.TrainingSetupRoute
import space.sgym.feature.settings.navigation.WeeklyTargetDetailRoute
import space.sgym.feature.settings.navigation.settingsEntries
import space.sgym.feature.workout.navigation.AddExerciseRoute
import space.sgym.feature.workout.navigation.WorkoutRoute
import space.sgym.feature.workout.navigation.workoutEntries

private enum class Tab(val root: NavKey, val label: String, val icon: ImageVector) {
    HOME(HomeRoute, "Home", HomeTabIcon),
    COACH(CoachRoute(), "Coach", CoachIcon),
    PROFILE(SettingsRoute, "Profile", FastIcons.Profile),
}

/**
 * Signed-in shell: Home, Coach and Profile tabs, each with its own Navigation 3 back stack.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SGymApp(
    activeWorkout: WorkoutDraft?,
    profile: User? = null,
    aiEnabled: Boolean = true,
    offerTrainingSetup: Boolean = false,
    onConsumeTrainingSetupOffer: () -> Unit = {},
    onRestartApp: () -> Unit = {},
    pendingLink: String? = null,
    resolveLink: suspend (AppLink) -> AppLink = { it },
    onLinkHandled: (String) -> Unit = {},
) {
    val stacks: Map<Tab, NavBackStack<NavKey>> = Tab.entries.associateWith { rememberNavBackStack(it.root) }
    var current by rememberSaveable { mutableStateOf(Tab.HOME) }
    val visibleTabs = if (aiEnabled) Tab.entries else Tab.entries.filter { it != Tab.COACH }
    LaunchedEffect(aiEnabled) {
        if (!aiEnabled && current == Tab.COACH) current = Tab.HOME
    }

    val backStack = stacks.getValue(current)
    val top = backStack.lastOrNull()
    val inWorkout = top is WorkoutRoute || top is AddExerciseRoute
    var pendingCreatedExerciseId by rememberSaveable { mutableStateOf<String?>(null) }

    val navigate: (NavKey) -> Unit = { key -> if (backStack.lastOrNull() != key) backStack.add(key) }
    val back: () -> Unit = { if (backStack.size > 1) backStack.removeAt(backStack.lastIndex) }
    val openTab: (Tab) -> Unit = { tab ->
        if (tab == current) {
            while (backStack.size > 1) backStack.removeAt(backStack.lastIndex)
        }
        current = tab
    }
    val openCoachWithPrompt: (String) -> Unit = { prompt ->
        val coachStack = stacks.getValue(Tab.COACH)
        while (coachStack.size > 1) coachStack.removeAt(coachStack.lastIndex)
        coachStack[0] = CoachRoute(initialPrompt = prompt)
        current = Tab.COACH
    }

    LaunchedEffect(offerTrainingSetup, aiEnabled) {
        if (offerTrainingSetup && aiEnabled) {
            onConsumeTrainingSetupOffer()
            navigate(TrainingSetupRoute(automatic = true))
        }
    }

    LaunchedEffect(pendingLink) {
        val uri = pendingLink ?: return@LaunchedEffect
        val link = AppLink.parse(uri)?.let { resolveLink(it) } ?: return@LaunchedEffect
        val tab = when (link) {
            AppLink.Coach -> if (aiEnabled) Tab.COACH else Tab.HOME
            AppLink.Policies -> current
            else -> Tab.HOME
        }
        val route = when (link) {
            AppLink.Workout -> WorkoutRoute
            AppLink.Exercises -> ExerciseLibraryRoute
            is AppLink.Exercise -> ExerciseDetailRoute(link.nameOrId)
            is AppLink.Session -> SessionDetailRoute(link.id)
            AppLink.Plans -> PlansRoute
            is AppLink.Member -> CommunityProfileRoute(link.id)
            AppLink.Policies -> PoliciesRoute
            AppLink.Home, AppLink.Coach -> null
        }
        val stack = stacks.getValue(tab)
        if (link != AppLink.Policies && stack.size > 1) stack.subList(1, stack.size).clear()
        if (route != null && stack.lastOrNull() != route) stack.add(route)
        current = tab
        onLinkHandled(uri)
    }

    // Back from another tab's root goes Home before leaving the app.
    BackHandler(enabled = backStack.size == 1 && current != Tab.HOME) { current = Tab.HOME }

    // Home and Profile roots scroll under a floating tab bar, as on iOS.

    val homeVisible = current == Tab.HOME && top is HomeRoute
    val floatingTabs = homeVisible || (current == Tab.PROFILE && top is SettingsRoute)
    val captureLayer = rememberGraphicsLayer()
    val scope = rememberCoroutineScope()
    val stillOnHome by rememberUpdatedState(homeVisible)
    var captureRequest by remember { mutableStateOf<CompletableDeferred<Unit>?>(null) }
    var startTransition by remember { mutableStateOf<StartSessionTransition?>(null) }
    var revealingWorkout by remember { mutableStateOf(false) }
    fun clearStartTransition() {
        startTransition = null
        revealingWorkout = false
    }
    LaunchedEffect(current, top) {
        if ((revealingWorkout && (current != Tab.HOME || top !is WorkoutRoute)) ||
            (!revealingWorkout && !homeVisible)
        ) clearStartTransition()
    }

    Box(Modifier.fillMaxSize().drawWithContent {
        val request = captureRequest
        if (homeVisible && request != null && !request.isCompleted) {
            captureLayer.record { this@drawWithContent.drawContent() }
            drawLayer(captureLayer)
            request.complete(Unit)
        } else {
            drawContent()
        }
    }) {
    Scaffold(
        snackbarHost = { SessionDeletionSnackbarHost() },
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        bottomBar = {
            if (!floatingTabs && !inWorkout && !(current == Tab.COACH && top !is CoachRoute) && !WindowInsets.isImeVisible) {
                Column(
                    Modifier.fillMaxWidth().navigationBarsPadding().padding(top = 2.dp, bottom = 6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    // The session bar would cover the Coach composer, so it stays off Coach.
                    if (activeWorkout != null && current != Tab.COACH) WorkoutBar(activeWorkout) { navigate(WorkoutRoute) }
                    CompactTabs(visibleTabs, current, profile, openTab)
                }
            }
        },
    ) { padding ->
        val bottomPadding = padding.calculateBottomPadding()
        NavDisplay(
            backStack = backStack,
            onBack = back,
            transitionSpec = {
                if (revealingWorkout && backStack.lastOrNull() == WorkoutRoute) {
                    EnterTransition.None togetherWith ExitTransition.None
                } else {
                    defaultTransitionSpec<NavKey>()()
                }
            },
            modifier = Modifier
                .fillMaxSize()
                .padding(bottom = bottomPadding)
                .consumeWindowInsets(WindowInsets(bottom = bottomPadding)),
            entryDecorators = listOf(
                rememberSaveableStateHolderNavEntryDecorator(),
                rememberViewModelStoreNavEntryDecorator(),
            ),
            entryProvider = entryProvider {
                homeEntries(
                    onOpenWorkout = {
                        if (stillOnHome && startTransition != null) revealingWorkout = true
                        navigate(WorkoutRoute)
                    },
                    prepareWorkoutStart = { request, start ->
                        if (captureRequest == null && startTransition == null) {
                            if (!ValueAnimator.areAnimatorsEnabled()) {
                                start()
                            } else {
                                val captured = CompletableDeferred<Unit>()
                                captureRequest = captured
                                scope.launch {
                                    try {
                                        val snapshot = withTimeoutOrNull(300) {
                                            captured.await()
                                            captureLayer.toImageBitmap()
                                        }
                                        if (snapshot != null && stillOnHome) {
                                            startTransition = StartSessionTransition(snapshot, request)
                                        }
                                    } catch (cancelled: CancellationException) {
                                        throw cancelled
                                    } catch (_: IllegalStateException) {
                                        // A detached layer may be unavailable. Open the workout normally.
                                    } finally {
                                        captureRequest = null
                                    }
                                    if (stillOnHome) start()
                                }
                            }
                        }
                    },
                    onWorkoutStartFailed = { clearStartTransition() },
                    onOpenSession = { navigate(SessionDetailRoute(it)) },
                    onOpenExercise = { navigate(ExerciseDetailRoute(it)) },
                    onOpenHistory = { navigate(HistoryRoute) },
                    navigate = navigate,
                    onBack = back,
                    onViewAllExercises = { navigate(ExerciseLibraryRoute) },
                    onCreateExercise = { navigate(ExerciseEditRoute()) },
                    onOpenBodyWeight = { navigate(BodyWeightRoute) },
                    onOpenPlans = { navigate(PlansRoute) },
                    onCreatePlan = { navigate(SavedWorkoutEditorRoute()) },
                    onOpenWeeklyTarget = { navigate(WeeklyTargetDetailRoute(it)) },
                )
                exerciseEntries(
                    navigate = navigate,
                    onBack = back,
                    onOpenSession = { navigate(SessionDetailRoute(it)) },
                    onOpenMember = { navigate(CommunityProfileRoute(it)) },
                    onCreatedForWorkout = { pendingCreatedExerciseId = it },
                )
                historyEntries(
                    navigate = navigate,
                    onBack = back,
                    onOpenExercise = { navigate(ExerciseDetailRoute(it)) },
                    onOpenWorkout = { back(); navigate(WorkoutRoute) },
                )
                workoutEntries(
                    onOpenMember = { navigate(CommunityProfileRoute(it)) },
                    onOpenCommunity = { navigate(LeaderboardRoute) },
                    navigate = navigate,
                    onBack = back,
                    onCreateExercise = { name -> navigate(ExerciseEditRoute(initialName = name, addToWorkout = true)) },
                    onEditExercise = { navigate(ExerciseEditRoute(it)) },
                    onOpenHistory = { navigate(HistoryRoute) },
                    onOpenPlans = { navigate(PlansRoute) },
                    onOpenOneRepMax = { navigate(OneRepMaxRoute) },
                    onOpenCoach = { navigate(CoachRoute()) },
                    onOpenWeeklyTarget = { navigate(WeeklyTargetDetailRoute(it)) },
                    pendingCreatedExerciseId = { pendingCreatedExerciseId },
                    onConsumeCreatedExercise = { pendingCreatedExerciseId = null },
                )
                coachEntries(
                    onOpenSession = { navigate(SessionDetailRoute(it)) },
                    onOpenOneRepMax = { navigate(OneRepMaxRoute) },
                    onOpenPlans = { navigate(PlansRoute) },
                )
                settingsEntries(
                    navigate = navigate,
                    onBack = back,
                    onOpenMember = { navigate(CommunityProfileRoute(it)) },
                    onOpenExercises = { navigate(ExerciseLibraryRoute) },
                    onOpenCommunity = { navigate(LeaderboardRoute) },
                    onOpenSession = { navigate(SessionDetailRoute(it)) },
                    onOpenWorkout = { navigate(WorkoutRoute) },
                    onImportData = {
                        openCoachWithPrompt(
                            "Help me import my workout history or plan. I can paste notes, text, CSV, or share a screenshot.",
                        )
                    },
                    onAskCoach = { request ->
                        openCoachWithPrompt("Help me change a setting in SGym: $request")
                    },
                    onAskCoachPlan = {
                        openCoachWithPrompt(
                            "Suggest a week of training and what I should do in my first workout based on my training setup.",
                        )
                    },
                    onEnvironmentSwitched = onRestartApp,
                )
            },
        )
    }
    if (floatingTabs && !WindowInsets.isImeVisible) {
        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().navigationBarsPadding().padding(top = 2.dp, bottom = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            // Fast Gym keeps the session bar off Profile.
            if (activeWorkout != null && current == Tab.HOME) WorkoutBar(activeWorkout) { navigate(WorkoutRoute) }
            CompactTabs(visibleTabs, current, profile, openTab)
        }
    }
        startTransition?.let { transition ->
            StartSessionOverlay(
                transition = transition,
                workoutReady = revealingWorkout && top is WorkoutRoute,
                onFinished = { clearStartTransition() },
            )
        }
    }
    // Keep pending celebrations available after the workout flow.
    if (!inWorkout && WorkoutRoute !in backStack && startTransition == null) {
        space.sgym.feature.settings.BadgeCelebrationHost()
    }
}

@Composable
private fun CompactTabs(tabs: List<Tab>, current: Tab, profile: User?, onSelect: (Tab) -> Unit) {
    Surface(
        shape = CircleShape,
        color = DashboardSurface,
        shadowElevation = 3.dp,
    ) {
        Row(Modifier.selectableGroup().padding(horizontal = 3.dp, vertical = 2.dp)) {
            tabs.forEach { tab ->
                val selected = tab == current
                Box(
                    Modifier.width(54.dp).height(44.dp).clip(CircleShape)
                        .background(MaterialTheme.colorScheme.onSurface.copy(alpha = if (selected) 0.09f else 0f))
                        .selectable(selected = selected, role = Role.Tab, onClick = { onSelect(tab) })
                        .semantics { contentDescription = tab.label }
                        .testTag("tab_${tab.name.lowercase()}"),
                    contentAlignment = Alignment.Center,
                ) {
                    if (tab == Tab.PROFILE && profile?.image != null) {
                        NetworkImage(
                            url = profile.image,
                            contentDescription = null,
                            modifier = Modifier.size(22.dp).clearAndSetSemantics {},
                            shape = CircleShape,
                            placeholder = { Avatar(name = profile.name ?: "User", size = 22.dp) },
                        )
                    } else {
                        Icon(
                            tab.icon, contentDescription = null, modifier = Modifier.size(22.dp),
                            tint = if (selected) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun WorkoutBar(draft: WorkoutDraft, onOpen: () -> Unit) {
    // iOS SessionActionBar in its Continue state.
    space.sgym.core.designsystem.SessionActionBar(
        startedAtMillis = draft.startedAtMillis,
        exerciseCount = draft.exercises.size,
        starting = false,
        onClick = onOpen,
        modifier = Modifier.padding(horizontal = 20.dp).testTag("workout_bar"),
    )
}
