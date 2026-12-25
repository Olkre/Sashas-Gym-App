package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuAnchorType
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import space.sgym.core.data.SettingsRepository
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.BodyWeight
import space.sgym.core.model.TrainingSetupSnapshot
import space.sgym.core.model.WeightUnit

data class TrainingSetupUiState(
    val loading: Boolean = true,
    val busy: Boolean = false,
    val unavailable: Boolean = false,
    val saved: Boolean = false,
    val error: String? = null,
    val unit: WeightUnit = WeightUnit.LB,
    val snapshot: TrainingSetupSnapshot? = null,
)

@HiltViewModel
class TrainingSetupViewModel @Inject constructor(
    private val settings: SettingsRepository,
) : ViewModel() {

    private data class Internal(
        val loading: Boolean = true,
        val busy: Boolean = false,
        val unavailable: Boolean = false,
        val saved: Boolean = false,
        val error: String? = null,
        val snapshot: TrainingSetupSnapshot? = null,
    )

    private val internal = MutableStateFlow(Internal())

    val uiState: StateFlow<TrainingSetupUiState> = combine(internal, settings.weightUnit) { i, unit ->
        TrainingSetupUiState(
            loading = i.loading,
            busy = i.busy,
            unavailable = i.unavailable,
            saved = i.saved,
            error = i.error,
            unit = unit,
            snapshot = i.snapshot,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), TrainingSetupUiState())

    init {
        load()
    }

    fun load() {
        internal.update { it.copy(loading = true, busy = true, error = null) }
        viewModelScope.launch {
            settings.trainingSetup()
                .onSuccess { snapshot ->
                    internal.value = Internal(
                        loading = false,
                        busy = false,
                        unavailable = snapshot == null,
                        snapshot = snapshot,
                    )
                }
                .onFailure { e ->
                    internal.value = Internal(loading = false, busy = false, error = e.message ?: "Couldn't load training setup.")
                }
        }
    }

    fun save(
        goal: String,
        experience: String,
        days: String,
        equipment: String,
        favorites: String,
        weightText: String,
        heightText: String,
    ) {
        val unit = uiState.value.unit
        val answers = linkedMapOf<String, String>()
        listOf(
            "goal" to goal,
            "experience" to experience,
            "days" to days,
            "equipment" to equipment,
            "favorites" to favorites,
        ).forEach { (k, v) ->
            val trimmed = v.trim()
            if (trimmed.isNotEmpty()) {
                if (trimmed.length > 200) {
                    internal.update { it.copy(error = "Keep each answer to 200 characters or fewer.") }
                    return
                }
                answers[k] = trimmed
            }
        }
        val trimmedWeight = weightText.trim()
        if (trimmedWeight.isNotEmpty()) {
            val lb = BodyWeight.parseLb(trimmedWeight, unit)
            if (lb == null || lb > 1500.0) {
                internal.update { it.copy(error = "Enter a valid body weight.") }
                return
            }
            answers["weightLb"] = "%.2f".format(java.util.Locale.US, lb)
        }
        val trimmedHeight = heightText.trim()
        if (trimmedHeight.isNotEmpty()) {
            val numeric = trimmedHeight.replace(',', '.').toDoubleOrNull()
            val cm = if (numeric == null) null else if (unit == WeightUnit.LB) numeric * 2.54 else numeric
            if (cm == null || !cm.isFinite() || cm <= 0.1 || cm > 300.0) {
                internal.update { it.copy(error = "Enter a valid height.") }
                return
            }
            answers["heightCm"] = "%.2f".format(java.util.Locale.US, cm)
        }
        if (answers.isEmpty()) return

        internal.update { it.copy(busy = true, error = null) }
        viewModelScope.launch {
            settings.saveTrainingSetup(answers)
                .onSuccess { internal.update { it.copy(busy = false, saved = true) } }
                .onFailure { e -> internal.update { it.copy(busy = false, error = e.message ?: "Couldn't save training setup.") } }
        }
    }

    fun skip(onDone: () -> Unit) {
        internal.update { it.copy(busy = true, error = null) }
        viewModelScope.launch {
            settings.skipTrainingSetup()
            internal.update { it.copy(busy = false) }
            onDone()
        }
    }
}

private val ExperienceLevels = listOf("New to training", "Less than a year", "1–3 years", "More than 3 years")
private val DaysPerWeek = (1..7).map { it.toString() }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TrainingSetupScreen(
    automatic: Boolean = false,
    onClose: () -> Unit,
    onAskCoachPlan: () -> Unit,
    viewModel: TrainingSetupViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val unit = state.unit
    val heightUnit = if (unit == WeightUnit.LB) "in" else "cm"

    var initialized by rememberSaveable { mutableStateOf(false) }
    var goal by rememberSaveable { mutableStateOf("") }
    var experience by rememberSaveable { mutableStateOf("") }
    var days by rememberSaveable { mutableStateOf("") }
    var equipment by rememberSaveable { mutableStateOf("") }
    var favorites by rememberSaveable { mutableStateOf("") }
    var weight by rememberSaveable { mutableStateOf("") }
    var height by rememberSaveable { mutableStateOf("") }

    if (!initialized && state.snapshot != null) {
        val ans = state.snapshot!!.answers
        goal = ans["goal"].orEmpty()
        experience = ans["experience"].orEmpty()
        days = ans["days"].orEmpty()
        equipment = ans["equipment"].orEmpty()
        favorites = ans["favorites"].orEmpty()
        ans["weightLb"]?.toDoubleOrNull()?.let { lb ->
            weight = "%.1f".format(unit.fromLb(lb)).trimEnd('0').trimEnd('.')
        }
        ans["heightCm"]?.toDoubleOrNull()?.let { cm ->
            val v = if (unit == WeightUnit.LB) cm / 2.54 else cm
            height = "%.1f".format(v).trimEnd('0').trimEnd('.')
        }
        initialized = true
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(if (state.saved) "Starter plan" else "Training setup") },
                navigationIcon = {
                    if (automatic && !state.saved) {
                        TextButton(onClick = { viewModel.skip(onClose) }, enabled = !state.busy) { Text("Skip") }
                    } else {
                        IconButton(onClick = onClose, enabled = !state.busy) {
                            Icon(FastIcons.Back, contentDescription = "Back")
                        }
                    }
                },
                actions = {
                    if (state.saved) {
                        TextButton(onClick = onClose) { Text("Done") }
                    }
                },
            )
        },
    ) { padding ->
        when {
            state.loading -> LoadingState(padding = padding)
            state.unavailable -> Box(
                Modifier.fillMaxSize().padding(padding).padding(24.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    "Sign in with a personal account to set up Coach.",
                    textAlign = TextAlign.Center,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            state.saved -> Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding)
                    .padding(28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Icon(
                    FastIcons.CheckmarkCircleFill,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.size(48.dp),
                )
                Spacer(Modifier.height(16.dp))
                Text(
                    "Ready for your first plan?",
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(8.dp))
                Text(
                    "Coach can suggest a week of training and what to do in your first workout, using the details you shared.",
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                )
                Spacer(Modifier.height(20.dp))
                Button(onClick = onAskCoachPlan) {
                    Text("Ask Coach for a plan")
                }
            }
            else -> Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text("Your training", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                OutlinedTextField(
                    value = goal,
                    onValueChange = { goal = it },
                    label = { Text("Training goal") },
                    placeholder = { Text("e.g. Get stronger") },
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                    modifier = Modifier.fillMaxWidth(),
                )
                DropdownPickerField(
                    label = "Training experience",
                    value = experience,
                    options = ExperienceLevels,
                    onSelect = { experience = it },
                )
                DropdownPickerField(
                    label = "Training days per week",
                    value = days,
                    options = DaysPerWeek,
                    onSelect = { days = it },
                )
                Text(
                    "Answer what you’d like to share. Coach will use these private notes across chats. You can edit or delete them in Profile → Coach memory.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )

                Text("Equipment and exercises", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                OutlinedTextField(
                    value = equipment,
                    onValueChange = { equipment = it },
                    label = { Text("Available equipment") },
                    placeholder = { Text("e.g. Dumbbells and a bench") },
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = favorites,
                    onValueChange = { favorites = it },
                    label = { Text("Favorite exercises") },
                    placeholder = { Text("e.g. Squats and rows") },
                    keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
                    modifier = Modifier.fillMaxWidth(),
                )

                Text("About you", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    OutlinedTextField(
                        value = weight,
                        onValueChange = { weight = it },
                        label = { Text("Body weight") },
                        suffix = { Text(unit.symbol) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        modifier = Modifier.weight(1f),
                    )
                    OutlinedTextField(
                        value = height,
                        onValueChange = { height = it },
                        label = { Text("Height") },
                        leadingIcon = { Icon(FastIcons.Ruler, contentDescription = null) },
                        suffix = { Text(heightUnit) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        modifier = Modifier.weight(1f),
                    )
                }

                state.error?.let {
                    Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                }

                val hasAny = listOf(goal, experience, days, equipment, favorites, weight, height).any { it.isNotBlank() }
                Button(
                    onClick = { viewModel.save(goal, experience, days, equipment, favorites, weight, height) },
                    enabled = !state.busy && hasAny,
                    modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                ) {
                    if (state.busy) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    } else {
                        Text("Save and continue")
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DropdownPickerField(
    label: String,
    value: String,
    options: List<String>,
    onSelect: (String) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(expanded = expanded, onExpandedChange = { expanded = !expanded }) {
        OutlinedTextField(
            value = value.ifEmpty { "Choose" },
            onValueChange = {},
            readOnly = true,
            label = { Text(label) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = expanded) },
            modifier = Modifier
                .fillMaxWidth()
                .menuAnchor(ExposedDropdownMenuAnchorType.PrimaryNotEditable),
        )
        ExposedDropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            options.forEach { option ->
                DropdownMenuItem(
                    text = { Text(option) },
                    onClick = { onSelect(option); expanded = false },
                )
            }
        }
    }
}
