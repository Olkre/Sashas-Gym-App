package space.sgym.feature.history

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.Exercise
import space.sgym.core.model.PlannedExercise
import space.sgym.core.model.PlannedSet
import space.sgym.core.model.WeightUnit

data class SavedWorkoutEditorUiState(
    val loading: Boolean = true,
    val saving: Boolean = false,
    val unit: WeightUnit = WeightUnit.LB,
    val catalog: List<Exercise> = emptyList(),
    val expectedVersion: Int? = null,
    val error: String? = null,
)

@HiltViewModel(assistedFactory = SavedWorkoutEditorViewModel.Factory::class)
class SavedWorkoutEditorViewModel @AssistedInject constructor(
    @Assisted private val planId: String?,
    private val workouts: WorkoutRepository,
    exercises: ExerciseRepository,
    settings: SettingsRepository,
) : ViewModel() {

    private val _loading = MutableStateFlow(planId != null)
    private val _saving = MutableStateFlow(false)
    private val _expectedVersion = MutableStateFlow<Int?>(null)
    private val _error = MutableStateFlow<String?>(null)

    var title by mutableStateOf("")
    var comments by mutableStateOf("")
    val planExercises = mutableStateListOf<PlannedExercise>()

    val uiState: StateFlow<SavedWorkoutEditorUiState> = combine(
        _loading,
        _saving,
        settings.weightUnit,
        exercises.observeExercises(),
        combine(_expectedVersion, _error) { v, e -> v to e },
    ) { loading, saving, unit, catalog, (version, error) ->
        SavedWorkoutEditorUiState(
            loading = loading,
            saving = saving,
            unit = unit,
            catalog = catalog,
            expectedVersion = version,
            error = error,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), SavedWorkoutEditorUiState(loading = planId != null))

    init {
        if (planId != null) {
            viewModelScope.launch {
                workouts.getPlan(planId)
                    .onSuccess { plan ->
                        if (plan != null) {
                            title = plan.title
                            comments = plan.comments.orEmpty()
                            planExercises.clear()
                            planExercises.addAll(plan.exercises)
                            _expectedVersion.value = plan.editVersion
                        }
                        _loading.value = false
                    }
                    .onFailure { e ->
                        _error.value = e.message ?: "Couldn't load plan."
                        _loading.value = false
                    }
            }
        }
    }

    fun addExercise(exercise: Exercise) {
        val defaultSet = when (exercise.type.metricsKind) {
            space.sgym.core.model.MetricsKind.CARDIO -> PlannedSet(durationMinutes = 20.0)
            space.sgym.core.model.MetricsKind.ACTIVITY -> PlannedSet(durationMinutes = 30.0)
            space.sgym.core.model.MetricsKind.HOLDS -> PlannedSet(durationSeconds = 30.0)
            space.sgym.core.model.MetricsKind.STRENGTH -> PlannedSet(reps = 8)
        }
        planExercises.add(
            PlannedExercise(
                exerciseName = exercise.name,
                exerciseId = exercise.id,
                sets = listOf(defaultSet, defaultSet, defaultSet),
            ),
        )
    }

    fun removeExercise(index: Int) {
        if (index in planExercises.indices) planExercises.removeAt(index)
    }

    fun addSet(exerciseIndex: Int) {
        val current = planExercises.getOrNull(exerciseIndex) ?: return
        val copy = current.sets.lastOrNull() ?: PlannedSet(reps = 8)
        planExercises[exerciseIndex] = current.copy(sets = current.sets + copy)
    }

    fun removeSet(exerciseIndex: Int, setIndex: Int) {
        val current = planExercises.getOrNull(exerciseIndex) ?: return
        if (current.sets.size <= 1) return
        planExercises[exerciseIndex] = current.copy(sets = current.sets.filterIndexed { i, _ -> i != setIndex })
    }

    fun updateSet(exerciseIndex: Int, setIndex: Int, reps: Int?, weightLb: Double?) {
        val current = planExercises.getOrNull(exerciseIndex) ?: return
        val oldSet = current.sets.getOrNull(setIndex) ?: return
        val updated = oldSet.copy(reps = reps, weightLb = weightLb)
        planExercises[exerciseIndex] = current.copy(
            sets = current.sets.mapIndexed { i, s -> if (i == setIndex) updated else s },
        )
    }

    fun save(onSaved: () -> Unit) {
        val cleanTitle = title.trim()
        if (cleanTitle.isEmpty() || _saving.value) return
        _saving.value = true
        _error.value = null
        viewModelScope.launch {
            workouts.savePlanFromLibrary(
                plannedWorkoutId = planId,
                expectedVersion = _expectedVersion.value,
                title = cleanTitle,
                comments = comments.trim(),
                exercises = planExercises.toList(),
            ).onSuccess {
                _saving.value = false
                onSaved()
            }.onFailure { e ->
                _saving.value = false
                _error.value = e.message ?: "Couldn't save plan."
            }
        }
    }

    @AssistedFactory
    interface Factory {
        fun create(planId: String?): SavedWorkoutEditorViewModel
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SavedWorkoutEditorScreen(
    planId: String? = null,
    onBack: () -> Unit,
    viewModel: SavedWorkoutEditorViewModel =
        hiltViewModel<SavedWorkoutEditorViewModel, SavedWorkoutEditorViewModel.Factory>(key = "plan-edit-$planId") {
            it.create(planId)
        },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(state.error) { state.error?.let { snackbar.showSnackbar(it) } }
    var pickingExercise by remember { mutableStateOf(false) }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text(if (planId == null) "New plan" else "Edit plan") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
                actions = {
                    TextButton(
                        onClick = { viewModel.save(onBack) },
                        enabled = viewModel.title.isNotBlank() && viewModel.planExercises.isNotEmpty() && !state.saving,
                    ) {
                        if (state.saving) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Text("Save")
                    }
                },
            )
        },
    ) { padding ->
        if (state.loading) {
            LoadingState(padding = padding)
            return@Scaffold
        }
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                OutlinedTextField(
                    value = viewModel.title,
                    onValueChange = { viewModel.title = it },
                    label = { Text("Plan name") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            item {
                OutlinedTextField(
                    value = viewModel.comments,
                    onValueChange = { viewModel.comments = it },
                    label = { Text("Notes (optional)") },
                    minLines = 2,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            items(viewModel.planExercises.size, key = { idx -> "${idx}-${viewModel.planExercises[idx].exerciseName}" }) { exIdx ->
                val ex = viewModel.planExercises[exIdx]
                Card(
                    shape = RoundedCornerShape(16.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
                ) {
                    Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Text(ex.exerciseName, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                            IconButton(onClick = { viewModel.removeExercise(exIdx) }) {
                                Icon(FastIcons.Trash, contentDescription = "Remove exercise")
                            }
                        }
                        ex.sets.forEachIndexed { setIdx, set ->
                            var repsText by remember(exIdx, setIdx, set.reps) { mutableStateOf(set.reps?.toString().orEmpty()) }
                            var weightText by remember(exIdx, setIdx, set.weightLb) {
                                mutableStateOf(set.weightLb?.let { "%.1f".format(state.unit.fromLb(it)).trimEnd('0').trimEnd('.') }.orEmpty())
                            }
                            Row(
                                Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text("#${setIdx + 1}", style = MaterialTheme.typography.labelMedium)
                                OutlinedTextField(
                                    value = weightText,
                                    onValueChange = { next ->
                                        weightText = next
                                        val parsed = next.toDoubleOrNull()?.let { state.unit.toLb(it) }
                                        viewModel.updateSet(exIdx, setIdx, repsText.toIntOrNull(), parsed)
                                    },
                                    label = { Text(state.unit.symbol) },
                                    singleLine = true,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                                    modifier = Modifier.weight(1f),
                                )
                                OutlinedTextField(
                                    value = repsText,
                                    onValueChange = { next ->
                                        repsText = next
                                        val parsedWeight = weightText.toDoubleOrNull()?.let { state.unit.toLb(it) }
                                        viewModel.updateSet(exIdx, setIdx, next.toIntOrNull(), parsedWeight)
                                    },
                                    label = { Text("Reps") },
                                    singleLine = true,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                                    modifier = Modifier.weight(1f),
                                )
                                IconButton(onClick = { viewModel.removeSet(exIdx, setIdx) }, enabled = ex.sets.size > 1) {
                                    Icon(FastIcons.Xmark, contentDescription = "Remove set")
                                }
                            }
                        }
                        TextButton(onClick = { viewModel.addSet(exIdx) }) {
                            Icon(FastIcons.Plus, contentDescription = null, modifier = Modifier.size(16.dp))
                            Text("Add set", modifier = Modifier.padding(start = 4.dp))
                        }
                    }
                }
            }
            item {
                OutlinedButton(onClick = { pickingExercise = true }, modifier = Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
                    Icon(FastIcons.Plus, contentDescription = null)
                    Text("Add exercise", modifier = Modifier.padding(start = 6.dp))
                }
            }
        }
    }

    if (pickingExercise) {
        var query by remember { mutableStateOf("") }
        val filtered = remember(state.catalog, query) {
            val q = query.trim().lowercase()
            if (q.isEmpty()) state.catalog.take(40) else state.catalog.filter { it.name.lowercase().contains(q) }.take(40)
        }
        AlertDialog(
            onDismissRequest = { pickingExercise = false },
            title = { Text("Add exercise") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = query,
                        onValueChange = { query = it },
                        label = { Text("Search exercises") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    LazyColumn(Modifier.heightIn(max = 320.dp)) {
                        items(filtered, key = { it.id }) { ex ->
                            ListItem(
                                modifier = Modifier.clickable {
                                    viewModel.addExercise(ex)
                                    pickingExercise = false
                                },
                                leadingContent = { ExerciseBadge(ex.name, ex.icon, type = ex.type.wire, size = 28.dp) },
                                headlineContent = { Text(ex.name) },
                            )
                            HorizontalDivider()
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { pickingExercise = false }) { Text("Close") } },
        )
    }
}
