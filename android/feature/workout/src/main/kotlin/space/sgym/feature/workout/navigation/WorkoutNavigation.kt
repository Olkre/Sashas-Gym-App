package space.sgym.feature.workout.navigation

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.graphics.Color
import androidx.navigation3.runtime.EntryProviderScope
import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable
import space.sgym.feature.workout.AddExerciseScreen
import space.sgym.feature.workout.WorkoutScreen

@Serializable
data object WorkoutRoute : NavKey

@Serializable
data object AddExerciseRoute : NavKey

fun EntryProviderScope<NavKey>.workoutEntries(
    navigate: (NavKey) -> Unit,
    onBack: () -> Unit,
    onCreateExercise: (name: String?) -> Unit,
    onEditExercise: (String) -> Unit,
    onOpenMember: (String) -> Unit,
    onOpenCommunity: () -> Unit,
    onOpenHistory: () -> Unit = {},
    onOpenPlans: () -> Unit = {},
    onOpenOneRepMax: () -> Unit = {},
    onOpenCoach: () -> Unit = {},
    onOpenWeeklyTarget: (String) -> Unit = {},
    pendingCreatedExerciseId: () -> String? = { null },
    onConsumeCreatedExercise: () -> Unit = {},
) {
    entry<WorkoutRoute> {
        val colors = MaterialTheme.colorScheme
        val workoutColors = if (isSystemInDarkTheme()) colors else colors.copy(
            surface = Color.White,
            surfaceContainerLowest = Color.White,
            surfaceContainerLow = Color(0xFFF8F8F7),
            surfaceContainer = Color(0xFFF0F0EE),
            surfaceContainerHigh = Color(0xFFE9E9E7),
            surfaceContainerHighest = Color(0xFFE3E3E1),
        )
        MaterialTheme(colorScheme = workoutColors) {
            WorkoutScreen(
                onClose = onBack,
                onCreateExercise = onCreateExercise,
                onEditExercise = onEditExercise,
                onOpenMember = onOpenMember,
                onOpenCommunity = onOpenCommunity,
                onOpenHistory = onOpenHistory,
                onOpenPlans = onOpenPlans,
                onOpenOneRepMax = onOpenOneRepMax,
                onOpenCoach = onOpenCoach,
                onOpenWeeklyTarget = onOpenWeeklyTarget,
                pendingCreatedExerciseId = pendingCreatedExerciseId(),
                onConsumeCreatedExercise = onConsumeCreatedExercise,
            )
        }
    }
    entry<AddExerciseRoute> {
        AddExerciseScreen(onDone = onBack)
    }
}
