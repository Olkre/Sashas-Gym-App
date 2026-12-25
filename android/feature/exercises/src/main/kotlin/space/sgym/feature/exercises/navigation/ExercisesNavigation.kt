package space.sgym.feature.exercises.navigation

import androidx.navigation3.runtime.EntryProviderScope
import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable
import space.sgym.feature.exercises.ExerciseDetailScreen
import space.sgym.feature.exercises.ExerciseEditScreen
import space.sgym.feature.exercises.ExerciseLibraryScreen

@Serializable
data object ExerciseLibraryRoute : NavKey

@Serializable
data class ExerciseDetailRoute(val exerciseId: String) : NavKey

/** [exerciseId] null creates a new exercise, named [initialName] when given; [addToWorkout] adds it upon creation. */
@Serializable
data class ExerciseEditRoute(
    val exerciseId: String? = null,
    val initialName: String? = null,
    val addToWorkout: Boolean = false,
) : NavKey

fun EntryProviderScope<NavKey>.exerciseEntries(
    navigate: (NavKey) -> Unit,
    onBack: () -> Unit,
    onOpenSession: (String) -> Unit,
    onOpenMember: (String) -> Unit = {},
    onCreatedForWorkout: (String) -> Unit = {},
) {
    entry<ExerciseLibraryRoute> {
        ExerciseLibraryScreen(
            onOpenExercise = { navigate(ExerciseDetailRoute(it)) },
            onCreateExercise = { navigate(ExerciseEditRoute()) },
            onBack = onBack,
        )
    }
    entry<ExerciseDetailRoute> { route ->
        ExerciseDetailScreen(
            exerciseId = route.exerciseId,
            onBack = onBack,
            onEdit = { navigate(ExerciseEditRoute(route.exerciseId)) },
            onOpenSession = onOpenSession,
            onOpenMember = onOpenMember,
        )
    }
    entry<ExerciseEditRoute> { route ->
        ExerciseEditScreen(
            exerciseId = route.exerciseId,
            initialName = route.initialName,
            onSavedId = { id ->
                if (route.addToWorkout) onCreatedForWorkout(id)
            },
            onDone = onBack,
        )
    }
}
