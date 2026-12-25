package space.sgym.feature.coach.navigation

import androidx.navigation3.runtime.EntryProviderScope
import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable
import space.sgym.feature.coach.CoachScreen

@Serializable
data class CoachRoute(val initialPrompt: String? = null) : NavKey

fun EntryProviderScope<NavKey>.coachEntries(
    onOpenSession: (String) -> Unit,
    onOpenOneRepMax: () -> Unit = {},
    onOpenPlans: () -> Unit = {},
) {
    entry<CoachRoute> { route ->
        CoachScreen(
            onOpenSession = onOpenSession,
            onOpenOneRepMax = onOpenOneRepMax,
            onOpenPlans = onOpenPlans,
            initialPrompt = route.initialPrompt,
        )
    }
}
