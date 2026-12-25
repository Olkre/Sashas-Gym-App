package space.sgym.feature.history.navigation

import androidx.navigation3.runtime.EntryProviderScope
import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable
import space.sgym.feature.history.HistoryScreen
import space.sgym.feature.history.HistoryTab
import space.sgym.feature.history.SavedWorkoutEditorScreen
import space.sgym.feature.history.SessionDetailScreen

@Serializable
data object HistoryRoute : NavKey

@Serializable
data object PlansRoute : NavKey

@Serializable
data class SavedWorkoutEditorRoute(val planId: String? = null) : NavKey

@Serializable
data class SessionDetailRoute(val sessionId: String) : NavKey

fun EntryProviderScope<NavKey>.historyEntries(
    navigate: (NavKey) -> Unit,
    onBack: () -> Unit,
    onOpenExercise: (String) -> Unit,
    onOpenWorkout: () -> Unit,
) {
    entry<HistoryRoute> {
        HistoryScreen(
            onOpenSession = { navigate(SessionDetailRoute(it)) },
            onOpenWorkout = onOpenWorkout,
            onCreatePlan = { navigate(SavedWorkoutEditorRoute()) },
            onEditPlan = { navigate(SavedWorkoutEditorRoute(it)) },
            onBack = onBack,
        )
    }
    entry<PlansRoute> {
        HistoryScreen(
            onOpenSession = { navigate(SessionDetailRoute(it)) },
            onOpenWorkout = onOpenWorkout,
            onCreatePlan = { navigate(SavedWorkoutEditorRoute()) },
            onEditPlan = { navigate(SavedWorkoutEditorRoute(it)) },
            onBack = onBack,
            initialTab = HistoryTab.PLANS,
        )
    }
    entry<SavedWorkoutEditorRoute> { route ->
        SavedWorkoutEditorScreen(planId = route.planId, onBack = onBack)
    }
    entry<SessionDetailRoute> { route ->
        SessionDetailScreen(
            sessionId = route.sessionId,
            onBack = onBack,
            onOpenExercise = onOpenExercise,
            onOpenWorkout = onOpenWorkout,
        )
    }
}
