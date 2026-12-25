package space.sgym.feature.exercises

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import space.sgym.core.designsystem.ExerciseRow
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.designsystem.StateMessage
import space.sgym.core.model.CatalogMuscleGroup
import space.sgym.core.model.SessionCatalog

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ExerciseLibraryScreen(
    onOpenExercise: (String) -> Unit,
    onCreateExercise: () -> Unit,
    onBack: (() -> Unit)? = null,
    viewModel: ExerciseLibraryViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    var filterByMuscle by rememberSaveable { mutableStateOf(false) }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Exercises") },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                    }
                },
                actions = {
                    IconButton(onClick = onCreateExercise) { Icon(FastIcons.Plus, contentDescription = "New exercise") }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            OutlinedTextField(
                value = viewModel.query,
                onValueChange = { viewModel.query = it },
                placeholder = { Text("Search exercises") },
                leadingIcon = { Icon(FastIcons.Search, contentDescription = null) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp).testTag("exercise_search"),
            )
            Row(
                Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                TextButton(onClick = {
                    filterByMuscle = !filterByMuscle
                    viewModel.clearFilter()
                }) {
                    Icon(FastIcons.Filter, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(if (filterByMuscle) "Filter by type" else "Filter by muscle")
                }
                FilterChip(
                    selected = viewModel.type == null && viewModel.muscle == null,
                    onClick = viewModel::clearFilter,
                    label = { Text("All") },
                )
                if (filterByMuscle) {
                    CatalogMuscleGroup.entries.forEach { group ->
                        FilterChip(
                            selected = viewModel.muscle == group,
                            onClick = { viewModel.muscle = group.takeUnless { it == viewModel.muscle } },
                            label = { Text(group.title) },
                        )
                    }
                } else {
                    state.types.forEach { type ->
                        FilterChip(
                            selected = viewModel.type == type,
                            onClick = { viewModel.type = type.takeUnless { it == viewModel.type } },
                            label = { Text(SessionCatalog.typeTitle(type)) },
                        )
                    }
                }
            }
            when {
                state.isLoading -> LoadingState()
                state.exercises.isEmpty() -> StateMessage(
                    if (viewModel.query.isBlank()) "No exercises for this filter."
                    else "No exercises match \"${viewModel.query}\".",
                )
                else -> LazyColumn(Modifier.fillMaxSize().testTag("exercise_list")) {
                    items(state.exercises, key = { it.id }) { exercise ->
                        ExerciseRow(exercise, Modifier.clickable { onOpenExercise(exercise.id) })
                    }
                }
            }
        }
    }
}
