package space.sgym.feature.home.navigation

import androidx.navigation3.runtime.EntryProviderScope
import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable
import space.sgym.feature.home.CommunityFeedScreen
import space.sgym.feature.home.CommunityProfileScreen
import space.sgym.feature.home.HomeScreen
import space.sgym.feature.home.HomeWorkoutStart
import space.sgym.feature.home.LeaderboardScreen

@Serializable
data object HomeRoute : NavKey

@Serializable
data object LeaderboardRoute : NavKey

@Serializable
data object CommunityFeedRoute : NavKey

@Serializable
data class CommunityProfileRoute(val userId: String) : NavKey

fun EntryProviderScope<NavKey>.homeEntries(
    onOpenWorkout: () -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenExercise: (String) -> Unit,
    onOpenHistory: () -> Unit,
    navigate: (NavKey) -> Unit,
    onBack: () -> Unit,
    onViewAllExercises: () -> Unit = {},
    onCreateExercise: () -> Unit = {},
    onOpenBodyWeight: () -> Unit = {},
    onOpenPlans: () -> Unit = {},
    onCreatePlan: () -> Unit = {},
    onOpenWeeklyTarget: (String) -> Unit = {},
    prepareWorkoutStart: (HomeWorkoutStart, () -> Unit) -> Unit = { _, start -> start() },
    onWorkoutStartFailed: () -> Unit = {},
) {
    entry<HomeRoute> {
        HomeScreen(
            onOpenWorkout = onOpenWorkout,
            onOpenSession = onOpenSession,
            onOpenExercise = onOpenExercise,
            onOpenHistory = onOpenHistory,
            onOpenFeed = { navigate(CommunityFeedRoute) },
            onOpenMember = { navigate(CommunityProfileRoute(it)) },
            onViewAllExercises = onViewAllExercises,
            onCreateExercise = onCreateExercise,
            onOpenBodyWeight = onOpenBodyWeight,
            onOpenPlans = onOpenPlans,
            onCreatePlan = onCreatePlan,
            onOpenWeeklyTarget = onOpenWeeklyTarget,
            prepareWorkoutStart = prepareWorkoutStart,
            onWorkoutStartFailed = onWorkoutStartFailed,
        )
    }
    entry<CommunityFeedRoute> {
        CommunityFeedScreen(
            onBack = onBack,
            onOpenMember = { navigate(CommunityProfileRoute(it)) },
            onOpenLeaderboard = { navigate(LeaderboardRoute) },
        )
    }
    entry<LeaderboardRoute> {
        LeaderboardScreen(
            onBack = onBack,
            onOpenMember = { navigate(CommunityProfileRoute(it)) },
        )
    }
    entry<CommunityProfileRoute> { key ->
        CommunityProfileScreen(
            userId = key.userId,
            onBack = onBack,
            onOpenSession = onOpenSession,
        )
    }
}
