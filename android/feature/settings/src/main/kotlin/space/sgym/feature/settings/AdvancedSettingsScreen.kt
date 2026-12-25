package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Build
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.designsystem.LoadingState
import space.sgym.core.model.AIUsageSummary
import space.sgym.core.model.DataEnvironment
import space.sgym.core.model.LinkedSignInOptions

@HiltViewModel
class AdvancedSettingsViewModel @Inject constructor(
    private val auth: AuthRepository,
    private val settings: SettingsRepository,
) : ViewModel() {

    val aiEnabled = settings.aiEnabled
    val currentEnvironment: DataEnvironment get() = settings.currentEnvironment()

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    fun clearLocalCache() = viewModelScope.launch {
        settings.clearLocalSessionCache()
            .onSuccess { _messages.send("Local workout cache cleared.") }
            .onFailure { _messages.send(it.message ?: "Couldn't clear cache.") }
    }

    fun switchEnvironment(environment: DataEnvironment, onRestartRequired: () -> Unit) {
        viewModelScope.launch {
            auth.signOut()
            settings.setEnvironment(environment)
            onRestartRequired()
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AdvancedSettingsScreen(
    onBack: () -> Unit,
    onOpenAIUsage: () -> Unit,
    onOpenMCPAccess: () -> Unit,
    onOpenSignInOptions: () -> Unit,
    onOpenBlockedUsers: () -> Unit,
    onEnvironmentSwitched: () -> Unit,
    viewModel: AdvancedSettingsViewModel = hiltViewModel(),
) {
    val aiEnabled by viewModel.aiEnabled.collectAsStateWithLifecycle(initialValue = true)
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(Unit) { viewModel.messages.collect { snackbar.showSnackbar(it) } }
    var pendingEnv by remember { mutableStateOf<DataEnvironment?>(null) }
    var confirmClearCache by rememberSaveable { mutableStateOf(false) }
    val currentEnv = viewModel.currentEnvironment

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text("Advanced") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(FastIcons.Back, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState()),
        ) {
            Text(
                "Account access",
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.primary,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(start = 16.dp, top = 12.dp, bottom = 4.dp),
            )
            if (aiEnabled) {
                ListItem(
                    modifier = Modifier.clickable(onClick = onOpenAIUsage),
                    headlineContent = { Text("AI usage") },
                    trailingContent = { Icon(FastIcons.ChevronRight, contentDescription = null) },
                )
            }
            ListItem(
                modifier = Modifier.clickable(onClick = onOpenMCPAccess),
                headlineContent = { Text("MCP connections") },
                supportingContent = { Text("Personal access tokens for Gemini, Claude, Cursor, Antigravity") },
                leadingContent = { Icon(Icons.Default.Build, contentDescription = null) },
                trailingContent = { Icon(FastIcons.ChevronRight, contentDescription = null) },
            )
            ListItem(
                modifier = Modifier.clickable(onClick = onOpenSignInOptions),
                headlineContent = { Text("Linked sign-in options") },
                trailingContent = { Icon(FastIcons.ChevronRight, contentDescription = null) },
            )
            ListItem(
                modifier = Modifier.clickable(onClick = onOpenBlockedUsers),
                headlineContent = { Text("Blocked people") },
                trailingContent = { Icon(FastIcons.ChevronRight, contentDescription = null) },
            )

            HorizontalDivider(Modifier.padding(top = 8.dp))
            Text(
                "Data environment",
                style = MaterialTheme.typography.labelLarge,
                color = MaterialTheme.colorScheme.primary,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(start = 16.dp, top = 16.dp, bottom = 4.dp),
            )
            ListItem(
                headlineContent = { Text("Current environment") },
                trailingContent = { Text(currentEnv.title, color = MaterialTheme.colorScheme.onSurfaceVariant) },
            )
            DataEnvironment.entries.forEach { env ->
                val isCurrent = env == currentEnv
                ListItem(
                    modifier = Modifier.clickable(enabled = !isCurrent) { pendingEnv = env },
                    headlineContent = {
                        Text(
                            "Switch to ${env.title}",
                            color = if (isCurrent) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.primary,
                        )
                    },
                )
            }

            HorizontalDivider(Modifier.padding(top = 8.dp))
            ListItem(
                modifier = Modifier.clickable { confirmClearCache = true },
                headlineContent = { Text("Clear local session cache") },
                supportingContent = { Text("Removes unfinished drafts on this device without changing completed workouts") },
            )
            Text(
                "Account details, profile image, and workout records are stored to synchronize your account across devices. Profile and workout information may be visible where community features allow it. You can permanently delete your account from Profile.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(16.dp),
            )
        }
    }

    pendingEnv?.let { env ->
        AlertDialog(
            onDismissRequest = { pendingEnv = null },
            title = { Text("Switch data environment?") },
            text = {
                Text("This signs you out. Test and production accounts and workouts are separate. Pending workout changes stay on this device in their original environment.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        pendingEnv = null
                        viewModel.switchEnvironment(env, onEnvironmentSwitched)
                    },
                ) {
                    Text("Sign out and switch to ${env.title}", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { pendingEnv = null }) { Text("Cancel") } },
        )
    }

    if (confirmClearCache) {
        AlertDialog(
            onDismissRequest = { confirmClearCache = false },
            title = { Text("Clear local session cache?") },
            text = { Text("This removes only unfinished workouts stored on this device. Completed workouts and account data stay untouched.") },
            confirmButton = {
                TextButton(onClick = { confirmClearCache = false; viewModel.clearLocalCache() }) {
                    Text("Clear cache", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmClearCache = false }) { Text("Cancel") } },
        )
    }
}

@HiltViewModel
class AIUsageViewModel @Inject constructor(private val settings: SettingsRepository) : ViewModel() {
    private val _state = MutableStateFlow<Result<AIUsageSummary>?>(null)
    val state: StateFlow<Result<AIUsageSummary>?> = _state

    init {
        viewModelScope.launch { _state.value = settings.myWeeklyAIUsage() }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AIUsageScreen(
    onBack: () -> Unit,
    viewModel: AIUsageViewModel = hiltViewModel(),
) {
    val result by viewModel.state.collectAsStateWithLifecycle()
    val dates = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault()) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("AI usage") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
            )
        },
    ) { padding ->
        val current = result
        when {
            current == null -> LoadingState(padding = padding)
            current.isFailure -> Column(Modifier.fillMaxSize().padding(padding).padding(16.dp)) {
                Text(current.exceptionOrNull()?.message ?: "Couldn't load usage.")
            }
            else -> {
                val usage = current.getOrThrow()
                val fraction = if (usage.weeklyLimit > 0) (usage.usedTokens.toFloat() / usage.weeklyLimit.toFloat()).coerceIn(0f, 1f) else 0f
                Column(
                    Modifier.fillMaxSize().padding(padding).padding(horizontal = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        "Week of ${dates.format(Instant.ofEpochMilli(usage.periodStartMillis))}",
                        style = MaterialTheme.typography.titleSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    ListItem(headlineContent = { Text("Used") }, trailingContent = { Text("%,d".format(usage.usedTokens)) })
                    ListItem(headlineContent = { Text("Left") }, trailingContent = { Text("%,d".format(usage.remainingTokens)) })
                    LinearProgressIndicator(progress = { fraction }, modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp))
                    Text("Usage resets every Monday at 00:00 UTC.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    HorizontalDivider(Modifier.padding(vertical = 8.dp))
                    Text("Token breakdown", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                    ListItem(headlineContent = { Text("Input") }, trailingContent = { Text("%,d".format(usage.inputTokens)) })
                    ListItem(headlineContent = { Text("Output") }, trailingContent = { Text("%,d".format(usage.outputTokens)) })
                    ListItem(headlineContent = { Text("Model calls") }, trailingContent = { Text("%,d".format(usage.requestCount)) })
                }
            }
        }
    }
}

@HiltViewModel
class LinkedSignInOptionsViewModel @Inject constructor(private val settings: SettingsRepository) : ViewModel() {
    private val _state = MutableStateFlow<Result<LinkedSignInOptions?>?>(null)
    val state: StateFlow<Result<LinkedSignInOptions?>?> = _state

    init {
        viewModelScope.launch { _state.value = settings.linkedSignInOptions() }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LinkedSignInOptionsScreen(
    onBack: () -> Unit,
    viewModel: LinkedSignInOptionsViewModel = hiltViewModel(),
) {
    val result by viewModel.state.collectAsStateWithLifecycle()
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Sign-in options") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
            )
        },
    ) { padding ->
        val current = result
        when {
            current == null -> LoadingState(padding = padding)
            current.isFailure -> Column(Modifier.fillMaxSize().padding(padding).padding(16.dp)) {
                Text(current.exceptionOrNull()?.message ?: "Couldn't load sign-in options.")
            }
            current.getOrNull() == null -> Column(Modifier.fillMaxSize().padding(padding).padding(16.dp)) {
                Text("Sign in again to manage this account.")
            }
            else -> {
                val options = current.getOrThrow()!!
                Column(Modifier.fillMaxSize().padding(padding).padding(horizontal = 16.dp)) {
                    ListItem(
                        headlineContent = { Text("Linked email") },
                        trailingContent = { Text(options.linkedEmail ?: options.userEmail ?: "Unavailable") },
                    )
                    HorizontalDivider()
                    ProviderRow("Email / Password", options.supportsPasswordSignIn)
                    ProviderRow("Apple", options.supportsAppleSignIn)
                    ProviderRow("Google", options.supportsGoogleSignIn)
                }
            }
        }
    }
}

@Composable
private fun ProviderRow(title: String, linked: Boolean) {
    ListItem(
        headlineContent = { Text(title) },
        trailingContent = {
            Text(
                if (linked) "Linked" else "Not linked",
                color = if (linked) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        },
    )
}
