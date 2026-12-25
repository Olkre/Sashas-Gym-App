package space.sgym.feature.settings.navigation

import androidx.navigation3.runtime.EntryProviderScope
import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable
import space.sgym.feature.settings.AIUsageScreen
import space.sgym.feature.settings.ActivityColorScreen
import space.sgym.feature.settings.AdvancedSettingsScreen
import space.sgym.feature.settings.BadgesScreen
import space.sgym.feature.settings.BlockedUsersScreen
import space.sgym.feature.settings.BodyWeightScreen
import space.sgym.feature.settings.CoachMemoryScreen
import space.sgym.feature.settings.ConnectionsScreen
import space.sgym.feature.settings.LinkedSignInOptionsScreen
import space.sgym.feature.settings.MCPAccessScreen
import space.sgym.feature.settings.OneRepMaxScreen
import space.sgym.feature.settings.PoliciesScreen
import space.sgym.feature.settings.SettingsScreen
import space.sgym.feature.settings.ThousandClubScreen
import space.sgym.feature.settings.TrainingSetupScreen
import space.sgym.feature.settings.WeeklyTargetDetailScreen
import space.sgym.feature.settings.WeeklyTargetsScreen
import space.sgym.feature.settings.YearInTrainingScreen

@Serializable
data object YearInTrainingRoute : NavKey

@Serializable
data object SettingsRoute : NavKey

@Serializable
data object MCPAccessRoute : NavKey

@Serializable
data object WeeklyTargetsRoute : NavKey

@Serializable
data class WeeklyTargetDetailRoute(val categoryName: String) : NavKey

@Serializable
data object ThousandClubRoute : NavKey

@Serializable
data object ConnectionsRoute : NavKey

@Serializable
data object BlockedUsersRoute : NavKey

@Serializable
data object ActivityColorRoute : NavKey

/** Body weight tracker, opened from Profile and from the Home card. */
@Serializable
data object BodyWeightRoute : NavKey

@Serializable
data object CoachMemoryRoute : NavKey

@Serializable
data class TrainingSetupRoute(val automatic: Boolean = false) : NavKey

@Serializable
data object AdvancedSettingsRoute : NavKey

@Serializable
data object AIUsageRoute : NavKey

@Serializable
data object LinkedSignInOptionsRoute : NavKey

@Serializable
data object PoliciesRoute : NavKey

/** Badges and achievements, opened from Profile. */
@Serializable
data object BadgesRoute : NavKey

/** The 1RM calculator, opened from Settings and from Coach's menu. */
@Serializable
data object OneRepMaxRoute : NavKey

fun EntryProviderScope<NavKey>.settingsEntries(
    navigate: (NavKey) -> Unit = {},
    onBack: () -> Unit = {},
    onOpenMember: (String) -> Unit = {},
    onOpenExercises: () -> Unit = {},
    onOpenCommunity: () -> Unit = {},
    onOpenSession: (String) -> Unit = {},
    onOpenWorkout: () -> Unit = {},
    onImportData: () -> Unit = {},
    onAskCoach: (String) -> Unit = {},
    onAskCoachPlan: () -> Unit = {},
    onEnvironmentSwitched: () -> Unit = {},
) {
    entry<SettingsRoute> {
        SettingsScreen(
            onOpenMCPAccess = { navigate(MCPAccessRoute) },
            onOpenWeeklyTargets = { navigate(WeeklyTargetsRoute) },
            onOpenYearInTraining = { navigate(YearInTrainingRoute) },
            onOpenThousandClub = { navigate(ThousandClubRoute) },
            onOpenBadges = { navigate(BadgesRoute) },
            onOpenOneRepMax = { navigate(OneRepMaxRoute) },
            onOpenConnections = { navigate(ConnectionsRoute) },
            onOpenBlockedUsers = { navigate(BlockedUsersRoute) },
            onOpenActivityColor = { navigate(ActivityColorRoute) },
            onOpenBodyWeight = { navigate(BodyWeightRoute) },
            onOpenExercises = onOpenExercises,
            onOpenCommunity = onOpenCommunity,
            onOpenCoachMemory = { navigate(CoachMemoryRoute) },
            onOpenTrainingSetup = { navigate(TrainingSetupRoute(automatic = false)) },
            onOpenAdvanced = { navigate(AdvancedSettingsRoute) },
            onImportData = onImportData,
            onAskCoach = onAskCoach,
            onOpenPolicies = { navigate(PoliciesRoute) },
        )
    }
    entry<YearInTrainingRoute> {
        YearInTrainingScreen(onBack = onBack)
    }
    entry<MCPAccessRoute> {
        MCPAccessScreen(onBack = onBack)
    }
    entry<WeeklyTargetsRoute> {
        WeeklyTargetsScreen(onBack = onBack)
    }
    entry<WeeklyTargetDetailRoute> { route ->
        WeeklyTargetDetailScreen(
            categoryName = route.categoryName,
            onBack = onBack,
            onOpenSession = onOpenSession,
            onOpenWorkout = onOpenWorkout,
        )
    }
    entry<ThousandClubRoute> {
        ThousandClubScreen(onBack = onBack)
    }
    entry<ConnectionsRoute> {
        ConnectionsScreen(onBack = onBack, onOpenMember = onOpenMember)
    }
    entry<BlockedUsersRoute> {
        BlockedUsersScreen(onBack = onBack)
    }
    entry<ActivityColorRoute> {
        ActivityColorScreen(onBack = onBack)
    }
    entry<BodyWeightRoute> {
        BodyWeightScreen(onBack = onBack)
    }
    entry<CoachMemoryRoute> {
        CoachMemoryScreen(onBack = onBack)
    }
    entry<TrainingSetupRoute> { route ->
        TrainingSetupScreen(
            automatic = route.automatic,
            onClose = onBack,
            onAskCoachPlan = {
                onBack()
                onAskCoachPlan()
            },
        )
    }
    entry<AdvancedSettingsRoute> {
        AdvancedSettingsScreen(
            onBack = onBack,
            onOpenAIUsage = { navigate(AIUsageRoute) },
            onOpenMCPAccess = { navigate(MCPAccessRoute) },
            onOpenSignInOptions = { navigate(LinkedSignInOptionsRoute) },
            onOpenBlockedUsers = { navigate(BlockedUsersRoute) },
            onEnvironmentSwitched = onEnvironmentSwitched,
        )
    }
    entry<AIUsageRoute> {
        AIUsageScreen(onBack = onBack)
    }
    entry<LinkedSignInOptionsRoute> {
        LinkedSignInOptionsScreen(onBack = onBack)
    }
    entry<PoliciesRoute> {
        PoliciesScreen(onBack = onBack)
    }
    entry<BadgesRoute> {
        BadgesScreen(onBack = onBack)
    }
    entry<OneRepMaxRoute> {
        OneRepMaxScreen(onBack = onBack)
    }
}
