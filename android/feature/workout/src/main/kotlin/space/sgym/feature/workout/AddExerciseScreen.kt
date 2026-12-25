package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Clear
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseSearch
import space.sgym.core.model.ExerciseType

private val MUSCLE_GROUPS = listOf("Chest", "Back", "Legs", "Shoulders", "Arms", "Core")
private val EQUIPMENT_FILTERS = listOf("Barbell", "Dumbbell", "Cable", "Machine", "Bodyweight")

data class PickerUiState(
    val exercises: List<Exercise>? = null,
    val groupedExercises: Map<String, List<Exercise>> = emptyMap(),
    val inWorkout: Set<String> = emptySet(),
    val activeFilter: String? = null,
)

@HiltViewModel
class AddExerciseViewModel @Inject constructor(
    exercises: ExerciseRepository,
    private val workout: ActiveWorkoutRepository,
) : ViewModel() {
    var query by mutableStateOf("")
    var filter by mutableStateOf<String?>(null)

    val uiState = combine(
        exercises.observeExercises(),
        snapshotFlow { query },
        snapshotFlow { filter },
        workout.draft.map { draft -> draft?.exercises?.map { it.exerciseId }?.toSet().orEmpty() },
    ) { all, query, selectedFilter, inWorkout ->
        if (all.isEmpty()) {
            return@combine PickerUiState(exercises = null, inWorkout = inWorkout)
        }

        // Apply text query
        val textFiltered = if (query.isBlank()) {
            all
        } else {
            ExerciseSearch.filter(all, query) { it.name }
        }

        // Apply muscle or equipment filter
        val filterFiltered = if (selectedFilter == null || selectedFilter == "All") {
            textFiltered
        } else {
            textFiltered.filter { ex ->
                matchesFilter(ex, selectedFilter)
            }
        }

        // Group by muscle group
        val grouped = filterFiltered
            .groupBy { determinePrimaryMuscleGroup(it) }
            .toSortedMap(compareBy { groupName ->
                val index = MUSCLE_GROUPS.indexOf(groupName)
                if (index >= 0) index else MUSCLE_GROUPS.size
            })

        PickerUiState(
            exercises = filterFiltered,
            groupedExercises = grouped,
            inWorkout = inWorkout,
            activeFilter = selectedFilter,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), PickerUiState())

    fun add(exercise: Exercise) = workout.addExercise(exercise)
}

private fun matchesFilter(exercise: Exercise, filter: String): Boolean {
    val muscleGroup = determinePrimaryMuscleGroup(exercise)
    if (muscleGroup.equals(filter, ignoreCase = true)) return true

    // Equipment filter matching
    return when (filter) {
        "Barbell" -> exercise.type == ExerciseType.BARBELL || exercise.type == ExerciseType.SMITH
        "Dumbbell" -> exercise.type == ExerciseType.DUMBBELL
        "Cable" -> exercise.type == ExerciseType.CABLE
        "Machine" -> exercise.type == ExerciseType.MACHINE || exercise.type == ExerciseType.SMITH
        "Bodyweight" -> exercise.type == ExerciseType.CALISTHENICS || exercise.type == ExerciseType.HOLDS
        else -> false
    }
}

internal fun determinePrimaryMuscleGroup(exercise: Exercise): String {
    // 1. Highest muscle activation
    val topMuscle = exercise.muscles.maxByOrNull { it.percent }?.name?.lowercase()
    if (topMuscle != null) {
        when {
            "chest" in topMuscle || "pec" in topMuscle -> return "Chest"
            "back" in topMuscle || "lat" in topMuscle || "trap" in topMuscle || "rhomboid" in topMuscle -> return "Back"
            "quad" in topMuscle || "hamstring" in topMuscle || "glute" in topMuscle || "calf" in topMuscle || "calves" in topMuscle || "leg" in topMuscle -> return "Legs"
            "shoulder" in topMuscle || "delt" in topMuscle -> return "Shoulders"
            "bicep" in topMuscle || "tricep" in topMuscle || "forearm" in topMuscle || "arm" in topMuscle -> return "Arms"
            "ab" in topMuscle || "core" in topMuscle || "oblique" in topMuscle -> return "Core"
        }
    }

    // 2. Categories
    for (cat in exercise.categories) {
        val lower = cat.lowercase()
        when {
            "chest" in lower -> return "Chest"
            "back" in lower -> return "Back"
            "leg" in lower -> return "Legs"
            "shoulder" in lower -> return "Shoulders"
            "arm" in lower || "bicep" in lower || "tricep" in lower -> return "Arms"
            "core" in lower || "ab" in lower -> return "Core"
        }
    }

    // 3. Exercise name fallback
    val nameLower = exercise.name.lowercase()
    return when {
        "bench" in nameLower || "chest" in nameLower || "press" in nameLower && "overhead" !in nameLower && "leg" !in nameLower -> "Chest"
        "row" in nameLower || "pull" in nameLower && "leg" !in nameLower || "lat" in nameLower || "deadlift" in nameLower -> "Back"
        "squat" in nameLower || "leg" in nameLower || "calf" in nameLower || "lunge" in nameLower -> "Legs"
        "overhead" in nameLower || "shoulder" in nameLower || "lateral" in nameLower -> "Shoulders"
        "curl" in nameLower || "tricep" in nameLower || "dip" in nameLower -> "Arms"
        "crunch" in nameLower || "plank" in nameLower || "sit-up" in nameLower -> "Core"
        else -> "Other"
    }
}

internal fun determineDisplayMuscle(exercise: Exercise): String {
    val topMuscle = exercise.muscles.maxByOrNull { it.percent }?.name
    if (!topMuscle.isNullOrBlank()) return topMuscle
    return determinePrimaryMuscleGroup(exercise)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AddExerciseScreen(
    onDone: () -> Unit,
    viewModel: AddExerciseViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val scrollState = rememberScrollState()

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Text(
                        "Add Exercise",
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold,
                    )
                },
                navigationIcon = {
                    IconButton(onClick = onDone) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
                actions = {
                    TextButton(onClick = onDone) {
                        Text(
                            "Done",
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.primary,
                        )
                    }
                },
                windowInsets = TopAppBarDefaults.windowInsets,
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding),
        ) {
            // Search Bar
            OutlinedTextField(
                value = viewModel.query,
                onValueChange = { viewModel.query = it },
                placeholder = { Text("Search by name, muscle, equipment…") },
                leadingIcon = {
                    Icon(
                        FastIcons.Search,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                },
                trailingIcon = {
                    AnimatedVisibility(visible = viewModel.query.isNotEmpty(), enter = fadeIn(), exit = fadeOut()) {
                        IconButton(onClick = { viewModel.query = "" }) {
                            Icon(FastIcons.XmarkCircleFill, contentDescription = "Clear search")
                        }
                    }
                },
                singleLine = true,
                shape = RoundedCornerShape(16.dp),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedContainerColor = MaterialTheme.colorScheme.surfaceContainerLow,
                    unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainerLow,
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 6.dp)
                    .testTag("picker_search"),
            )

            // Filter Pills Row
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .horizontalScroll(scrollState)
                    .padding(horizontal = 16.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                val isAllSelected = viewModel.filter == null || viewModel.filter == "All"
                FilterChip(
                    selected = isAllSelected,
                    onClick = { viewModel.filter = null },
                    label = { Text("All", fontWeight = if (isAllSelected) FontWeight.Bold else FontWeight.Normal) },
                    colors = FilterChipDefaults.filterChipColors(
                        selectedContainerColor = MaterialTheme.colorScheme.primaryContainer,
                        selectedLabelColor = MaterialTheme.colorScheme.primary,
                    ),
                )

                MUSCLE_GROUPS.forEach { group ->
                    val isSelected = viewModel.filter == group
                    FilterChip(
                        selected = isSelected,
                        onClick = { viewModel.filter = if (isSelected) null else group },
                        label = { Text(group, fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal) },
                        colors = FilterChipDefaults.filterChipColors(
                            selectedContainerColor = MaterialTheme.colorScheme.primaryContainer,
                            selectedLabelColor = MaterialTheme.colorScheme.primary,
                        ),
                    )
                }

                EQUIPMENT_FILTERS.forEach { eq ->
                    val isSelected = viewModel.filter == eq
                    FilterChip(
                        selected = isSelected,
                        onClick = { viewModel.filter = if (isSelected) null else eq },
                        label = { Text(eq, fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal) },
                        colors = FilterChipDefaults.filterChipColors(
                            selectedContainerColor = MaterialTheme.colorScheme.secondaryContainer,
                            selectedLabelColor = MaterialTheme.colorScheme.secondary,
                        ),
                    )
                }
            }

            Spacer(Modifier.height(4.dp))

            // Results List
            val exercises = state.exercises
            if (exercises == null) {
                LoadingState()
            } else if (exercises.isEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(32.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(
                            "No exercises match your search",
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                        )
                        Text(
                            "Try searching with different terms or selecting another muscle filter.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    // If searching or filtering by specific category, show flat list; otherwise show grouped
                    if (viewModel.query.isNotBlank() || viewModel.filter != null) {
                        items(exercises, key = { it.id }) { exercise ->
                            val isAdded = exercise.id in state.inWorkout
                            ExercisePickerCard(
                                exercise = exercise,
                                isAdded = isAdded,
                                onAdd = { viewModel.add(exercise) },
                            )
                        }
                    } else {
                        state.groupedExercises.forEach { (groupName, list) ->
                            item(key = "header_$groupName") {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(top = 12.dp, bottom = 4.dp, start = 4.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                ) {
                                    Text(
                                        text = groupName,
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.Bold,
                                        color = MaterialTheme.colorScheme.onSurface,
                                    )
                                    Text(
                                        text = "${list.size} exercises",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                }
                            }
                            items(list, key = { it.id }) { exercise ->
                                val isAdded = exercise.id in state.inWorkout
                                ExercisePickerCard(
                                    exercise = exercise,
                                    isAdded = isAdded,
                                    onAdd = { viewModel.add(exercise) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * Exercise Card in the Add Exercise Catalog matching iOS Fast Gym design.
 */
@Composable
private fun ExercisePickerCard(
    exercise: Exercise,
    isAdded: Boolean,
    onAdd: () -> Unit,
) {
    Card(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(enabled = !isAdded, onClick = onAdd),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(
            containerColor = if (isAdded) MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.5f) else MaterialTheme.colorScheme.surfaceContainerLow,
        ),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            ExerciseBadge(
                name = exercise.name,
                icon = exercise.icon,
                type = exercise.type.wire,
            )

            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = exercise.name,
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val displayMuscle = determineDisplayMuscle(exercise)
                Text(
                    text = "${exercise.type.label}  ·  $displayMuscle",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (isAdded) {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.6f),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(
                            imageVector = FastIcons.Checkmark,
                            contentDescription = "Added to workout",
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(16.dp),
                        )
                        Text(
                            text = "Added",
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.primary,
                        )
                    }
                }
            } else {
                FilledTonalButton(
                    onClick = onAdd,
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                    shape = RoundedCornerShape(12.dp),
                    colors = ButtonDefaults.filledTonalButtonColors(
                        containerColor = MaterialTheme.colorScheme.primaryContainer,
                        contentColor = MaterialTheme.colorScheme.primary,
                    ),
                ) {
                    Icon(
                        imageVector = FastIcons.Plus,
                        contentDescription = "Add exercise",
                        modifier = Modifier.size(16.dp),
                    )
                    Spacer(Modifier.width(4.dp))
                    Text(
                        text = "Add",
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.Bold,
                    )
                }
            }
        }
    }
}
