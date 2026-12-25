package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import space.sgym.core.data.SettingsRepository
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.CoachMemoryEntry
import space.sgym.core.model.CoachMemoryKind

data class CoachMemoryUiState(
    val loading: Boolean = true,
    val busy: Boolean = false,
    val entries: List<CoachMemoryEntry> = emptyList(),
    val error: String? = null,
)

@HiltViewModel
class CoachMemoryViewModel @Inject constructor(
    private val settings: SettingsRepository,
) : ViewModel() {

    private val _state = MutableStateFlow(CoachMemoryUiState())
    val uiState: StateFlow<CoachMemoryUiState> = _state

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    init {
        refresh()
    }

    fun refresh() {
        _state.update { it.copy(loading = it.entries.isEmpty(), busy = true, error = null) }
        viewModelScope.launch {
            settings.listCoachMemory()
                .onSuccess { list -> _state.value = CoachMemoryUiState(loading = false, busy = false, entries = list) }
                .onFailure { e ->
                    _state.update { it.copy(loading = false, busy = false, error = e.message ?: "Couldn't load memory.") }
                }
        }
    }

    fun save(id: String?, kind: CoachMemoryKind, text: String, onDone: () -> Unit) {
        val trimmed = text.trim()
        if (trimmed.isEmpty() || trimmed.length > 240) return
        _state.update { it.copy(busy = true) }
        viewModelScope.launch {
            settings.saveCoachMemory(id, kind, trimmed)
                .onSuccess { onDone(); refresh() }
                .onFailure { e ->
                    _state.update { it.copy(busy = false) }
                    _messages.send(e.message ?: "Couldn't save memory.")
                }
        }
    }

    fun remove(entry: CoachMemoryEntry) {
        _state.update { it.copy(busy = true) }
        viewModelScope.launch {
            settings.removeCoachMemory(entry.id)
                .onSuccess { refresh() }
                .onFailure { e ->
                    _state.update { it.copy(busy = false) }
                    _messages.send(e.message ?: "Couldn't delete memory.")
                }
        }
    }

    fun clearAll() {
        _state.update { it.copy(busy = true) }
        viewModelScope.launch {
            settings.clearCoachMemory()
                .onSuccess { refresh() }
                .onFailure { e ->
                    _state.update { it.copy(busy = false) }
                    _messages.send(e.message ?: "Couldn't clear memory.")
                }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CoachMemoryScreen(
    onBack: () -> Unit,
    viewModel: CoachMemoryViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(Unit) { viewModel.messages.collect { snackbar.showSnackbar(it) } }
    var editing by remember { mutableStateOf<CoachMemoryEntry?>(null) }
    var adding by rememberSaveable { mutableStateOf(false) }
    var confirmingClear by rememberSaveable { mutableStateOf(false) }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text("Coach memory") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
                actions = {
                    IconButton(
                        onClick = { adding = true },
                        enabled = !state.loading && !state.busy && state.entries.size < 30,
                    ) {
                        Icon(FastIcons.Plus, contentDescription = "Add memory")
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
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(
                top = padding.calculateTopPadding() + 8.dp,
                bottom = padding.calculateBottomPadding() + 32.dp,
            ),
        ) {
            if (state.entries.isEmpty()) {
                item {
                    ListItem(
                        headlineContent = { Text(state.error ?: "No saved memories") },
                        supportingContent = {
                            Text("Tell Coach what matters to your training, or tap + to add a note.")
                        },
                    )
                }
            } else {
                items(state.entries, key = { it.id }) { entry ->
                    ListItem(
                        modifier = Modifier.clickable(enabled = !state.busy) { editing = entry },
                        headlineContent = { Text(entry.text) },
                        supportingContent = { Text(entry.kind.label) },
                        trailingContent = {
                            IconButton(onClick = { viewModel.remove(entry) }, enabled = !state.busy) {
                                Icon(FastIcons.Trash, contentDescription = "Delete")
                            }
                        },
                    )
                }
            }
            item {
                Text(
                    state.error
                        ?: "Coach automatically remembers training reasons, preferences, and constraints you share. These private notes help across chats. Up to 30 notes, 240 characters each.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                )
            }
            if (state.entries.isNotEmpty()) {
                item {
                    HorizontalDivider()
                    ListItem(
                        modifier = Modifier.clickable(enabled = !state.busy) { confirmingClear = true },
                        headlineContent = { Text("Clear all memory", color = MaterialTheme.colorScheme.error) },
                    )
                }
            }
        }
    }

    if (adding || editing != null) {
        val current = editing
        var kind by remember(current) { mutableStateOf(current?.kind ?: CoachMemoryKind.PREFERENCE) }
        var text by remember(current) { mutableStateOf(current?.text.orEmpty()) }
        AlertDialog(
            onDismissRequest = { adding = false; editing = null },
            title = { Text(if (current == null) "Add memory" else "Edit memory") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                        CoachMemoryKind.entries.forEachIndexed { index, item ->
                            SegmentedButton(
                                selected = kind == item,
                                onClick = { kind = item },
                                shape = SegmentedButtonDefaults.itemShape(index, CoachMemoryKind.entries.size),
                                icon = {},
                            ) {
                                Text(
                                    when (item) {
                                        CoachMemoryKind.REASON -> "Reason"
                                        CoachMemoryKind.PREFERENCE -> "Pref"
                                        CoachMemoryKind.CONSTRAINT -> "Limit"
                                    },
                                )
                            }
                        }
                    }
                    OutlinedTextField(
                        value = text,
                        onValueChange = { if (it.length <= 240) text = it },
                        label = { Text(kind.label) },
                        supportingText = { Text("${text.trim().length}/240") },
                        minLines = 2,
                        maxLines = 5,
                    )
                }
            },
            confirmButton = {
                TextButton(
                    enabled = !state.busy && text.trim().isNotEmpty(),
                    onClick = { viewModel.save(current?.id, kind, text) { adding = false; editing = null } },
                ) { Text("Save") }
            },
            dismissButton = {
                TextButton(onClick = { adding = false; editing = null }) { Text("Cancel") }
            },
        )
    }

    if (confirmingClear) {
        AlertDialog(
            onDismissRequest = { confirmingClear = false },
            title = { Text("Clear all Coach memory?") },
            text = { Text("This removes every saved reason, preference, and constraint from your account.") },
            confirmButton = {
                TextButton(onClick = { confirmingClear = false; viewModel.clearAll() }) {
                    Text("Clear all", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmingClear = false }) { Text("Cancel") } },
        )
    }
}
