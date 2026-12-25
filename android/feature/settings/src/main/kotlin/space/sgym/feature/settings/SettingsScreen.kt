package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.sp
import space.sgym.core.designsystem.Grouped
import space.sgym.core.designsystem.GroupedLargeTitle
import space.sgym.core.designsystem.GroupedSearchField
import space.sgym.core.designsystem.GroupedSection
import space.sgym.core.designsystem.GroupedSectionScope
import space.sgym.core.designsystem.GroupedSegmented
import space.sgym.core.designsystem.GroupedSwitch
import android.Manifest
import android.content.Intent
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.io.File
import java.io.ByteArrayOutputStream
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.WorkoutDataExport
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.designsystem.parseHexColor
import space.sgym.core.model.AppLanguage
import space.sgym.core.model.ThousandClubData
import space.sgym.core.model.User
import space.sgym.core.model.WeightUnit

data class SettingsUiState(
    val user: User? = null,
    val unit: WeightUnit = WeightUnit.LB,
    val language: AppLanguage = AppLanguage.SYSTEM,
    val aiEnabled: Boolean = true,
    val restNotificationEnabled: Boolean = true,
    val streakNotificationEnabled: Boolean = false,
    val weeklyTargetNotificationEnabled: Boolean = false,
    val isUploadingPhoto: Boolean = false,
)

@HiltViewModel
class SettingsViewModel @Inject constructor(
    private val auth: AuthRepository,
    private val settings: SettingsRepository,
) : ViewModel() {

    private val isUploading = MutableStateFlow(false)

    private val prefsFlow = combine(
        settings.weightUnit,
        settings.appLanguage,
        settings.aiEnabled,
        settings.restNotificationEnabled,
        combine(
            settings.streakNotificationEnabled,
            settings.weeklyTargetNotificationEnabled,
        ) { streak, weekly -> streak to weekly },
    ) { unit, language, ai, rest, (streak, weekly) ->
        PrefsSnapshot(unit, language, ai, rest, streak, weekly)
    }

    val uiState = combine(
        auth.observeMe().onStart { emit(null) },
        prefsFlow,
        isUploading,
    ) { user, prefs, uploading ->
        SettingsUiState(
            user = user,
            unit = prefs.unit,
            language = prefs.language,
            aiEnabled = prefs.aiEnabled,
            restNotificationEnabled = prefs.restEnabled,
            streakNotificationEnabled = prefs.streakEnabled,
            weeklyTargetNotificationEnabled = prefs.weeklyEnabled,
            isUploadingPhoto = uploading,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), SettingsUiState())

    // Null until DataStore has supplied its actual values; defaults must not cancel existing work.
    val reminderPreferences = combine(settings.streakNotificationEnabled, settings.weeklyTargetNotificationEnabled) { streak, weekly ->
        streak to weekly
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    val activityColorHex = settings.activityColorHex
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), "30A32E")

    fun setUnit(unit: WeightUnit) = viewModelScope.launch { settings.setWeightUnit(unit) }
    fun setLanguage(language: AppLanguage) = viewModelScope.launch { settings.setAppLanguage(language) }
    fun setAiEnabled(enabled: Boolean) = viewModelScope.launch { settings.setAiEnabled(enabled) }
    fun setRestNotificationEnabled(enabled: Boolean) = viewModelScope.launch { settings.setRestNotificationEnabled(enabled) }
    fun setStreakNotificationEnabled(enabled: Boolean) = viewModelScope.launch { settings.setStreakNotificationEnabled(enabled) }
    fun setWeeklyTargetNotificationEnabled(enabled: Boolean) = viewModelScope.launch { settings.setWeeklyTargetNotificationEnabled(enabled) }
    fun rename(name: String) = report { settings.updateDisplayName(name) }
    fun setPrivate(value: Boolean) = report { settings.setProfilePrivate(value) }
    fun setGender(gender: String) = report { settings.setBodyMapGender(gender) }

    fun uploadPhoto(bytes: ByteArray, mimeType: String) = viewModelScope.launch {
        if (isUploading.value) return@launch
        isUploading.value = true
        try {
            settings.uploadProfilePhoto(bytes, mimeType)
                .onFailure { _messages.send(it.message ?: "Couldn't upload photo.") }
        } finally {
            isUploading.value = false
        }
    }

    fun uploadPhoto(context: Context, uri: Uri) = viewModelScope.launch {
        if (isUploading.value) return@launch
        isUploading.value = true
        try {
            val bytes = withContext(Dispatchers.IO) {
                val source = ImageDecoder.createSource(context.contentResolver, uri)
                val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                    val longest = maxOf(info.size.width, info.size.height)
                    if (longest > 1280) {
                        val scale = 1280f / longest
                        decoder.setTargetSize(
                            (info.size.width * scale).toInt().coerceAtLeast(1),
                            (info.size.height * scale).toInt().coerceAtLeast(1),
                        )
                    }
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                }
                ByteArrayOutputStream().use { output ->
                    check(bitmap.compress(Bitmap.CompressFormat.JPEG, 85, output))
                    output.toByteArray()
                }
            }
            settings.uploadProfilePhoto(bytes, "image/jpeg")
                .onFailure { _messages.send(it.message ?: "Couldn't upload photo.") }
        } catch (e: java.io.IOException) {
            _messages.send("Couldn't read that photo. Please choose another.")
        } catch (e: IllegalArgumentException) {
            _messages.send("Couldn't read that photo. Please choose another.")
        } catch (e: SecurityException) {
            _messages.send("Couldn't access that photo. Please choose it again.")
        } catch (e: IllegalStateException) {
            _messages.send("Couldn't prepare that photo. Please choose another.")
        } finally {
            isUploading.value = false
        }
    }

    fun clearLocalCache() = viewModelScope.launch {
        settings.clearLocalSessionCache()
            .onSuccess { _messages.send("Local workout cache cleared.") }
            .onFailure { _messages.send(it.message ?: "Couldn't clear cache.") }
    }

    fun signOut() = viewModelScope.launch { auth.signOut() }
    fun deleteAccount() = report { auth.deleteAccount() }

    private fun report(block: suspend () -> Result<Unit>) = viewModelScope.launch {
        block().onFailure { _messages.send(it.message ?: "Something went wrong.") }
    }

    private data class PrefsSnapshot(
        val unit: WeightUnit,
        val language: AppLanguage,
        val aiEnabled: Boolean,
        val restEnabled: Boolean,
        val streakEnabled: Boolean,
        val weeklyEnabled: Boolean,
    )
}

/** Loads 1000-club progress and exports all completed sessions without changing `SettingsViewModel`'s constructor. */
@HiltViewModel
class ProfileExtrasViewModel @Inject constructor(
    private val settings: SettingsRepository,
    private val workouts: WorkoutRepository,
    exercises: ExerciseRepository,
) : ViewModel() {

    /** Active (not archived) exercises, for the Exercises row's subtitle; null until loaded. */
    val exerciseCount = exercises.observeExercises()
        .map { list -> list.count { !it.isArchived }.takeIf { list.isNotEmpty() } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    val thousandClub = MutableStateFlow<ThousandClubData?>(null)
    val exporting = MutableStateFlow(false)

    init {
        viewModelScope.launch {
            settings.getThousandClub().onSuccess { thousandClub.value = it }
        }
    }

    suspend fun previewWorkoutImport(text: String, csvTimeZone: String) =
        workouts.previewWorkoutImport(text, csvTimeZone)

    suspend fun saveWorkoutImport(payload: String) = workouts.saveWorkoutImport(payload)

    fun exportAll(
        onFilesReady: (csv: String, json: String) -> Unit,
        onError: (String) -> Unit,
    ) {
        if (exporting.value) return
        exporting.value = true
        viewModelScope.launch {
            workouts.exportAllSessions()
                .onSuccess { sessions ->
                    if (sessions.isEmpty()) {
                        onError("No workouts to export yet.")
                    } else {
                        onFilesReady(WorkoutDataExport.csv(sessions), WorkoutDataExport.json(sessions))
                    }
                }
                .onFailure { onError(it.message ?: "Couldn't export workout data.") }
            exporting.value = false
        }
    }
}

/**
 * The Profile tab, laid out and ordered like iOS `ProfileViewController`: a large title with a
 * stacked "Search settings or ask AI what to change" field over inset-grouped cards. Typing filters every setting into one
 * ranked card (iOS `ProfileSettingsSearch`), with "Ask Coach" underneath when AI is on.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    onOpenMCPAccess: () -> Unit = {},
    onOpenWeeklyTargets: () -> Unit = {},
    onOpenThousandClub: () -> Unit = {},
    onOpenBadges: () -> Unit = {},
    onOpenOneRepMax: () -> Unit = {},
    onOpenYearInTraining: () -> Unit = {},
    onOpenConnections: () -> Unit = {},
    onOpenBlockedUsers: () -> Unit = {},
    onOpenActivityColor: () -> Unit = {},
    onOpenBodyWeight: () -> Unit = {},
    onOpenExercises: () -> Unit = {},
    onOpenCommunity: () -> Unit = {},
    onOpenCoachMemory: () -> Unit = {},
    onOpenTrainingSetup: () -> Unit = {},
    onOpenAdvanced: () -> Unit = {},
    onImportData: () -> Unit = {},
    onOpenPolicies: () -> Unit = {},
    onAskCoach: (String) -> Unit = {},
    viewModel: SettingsViewModel = hiltViewModel(),
) {
    val extrasViewModel: ProfileExtrasViewModel = hiltViewModel()
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    var importing by remember(state.user?.id) { mutableStateOf(false) }
    if (importing) {
        WorkoutImportDialog(
            onClose = { importing = false },
            onCoach = if (state.aiEnabled) ({ importing = false; onImportData() }) else null,
            previewExport = extrasViewModel::previewWorkoutImport,
            saveWorkout = extrasViewModel::saveWorkoutImport,
        )
    }
    val club by extrasViewModel.thousandClub.collectAsStateWithLifecycle()
    val exporting by extrasViewModel.exporting.collectAsStateWithLifecycle()
    val exerciseCount by extrasViewModel.exerciseCount.collectAsStateWithLifecycle()
    val selectedHex by viewModel.activityColorHex.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    val context = LocalContext.current
    var pendingReminder by rememberSaveable { mutableStateOf<String?>(null) }
    val notificationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        when (pendingReminder) {
            "rest" -> viewModel.setRestNotificationEnabled(granted)
            "streak" -> viewModel.setStreakNotificationEnabled(granted)
            "weekly" -> viewModel.setWeeklyTargetNotificationEnabled(granted)
        }
        pendingReminder = null
    }
    val setReminder: (String, Boolean) -> Unit = { kind, enabled ->
        if (enabled && Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            pendingReminder = kind
            notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            when (kind) {
                "rest" -> viewModel.setRestNotificationEnabled(enabled)
                "streak" -> viewModel.setStreakNotificationEnabled(enabled)
                "weekly" -> viewModel.setWeeklyTargetNotificationEnabled(enabled)
            }
        }
    }
    val reminderPreferences by viewModel.reminderPreferences.collectAsStateWithLifecycle()
    val focus = LocalFocusManager.current

    var pendingCropUri by rememberSaveable { mutableStateOf<Uri?>(null) }
    val photoPicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia(),
    ) { uri: Uri? ->
        if (uri != null) {
            pendingCropUri = uri
        }
    }
    val pickPhoto = { photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }

    LaunchedEffect(Unit) { viewModel.messages.collect { snackbar.showSnackbar(it) } }
    LaunchedEffect(reminderPreferences) {
        reminderPreferences?.let { (streak, weekly) ->
            WorkoutReminders.syncStreakReminder(context, streak)
            WorkoutReminders.syncWeeklyTargetReminder(context, weekly)
        }
    }

    var dialog by rememberSaveable { mutableStateOf<String?>(null) }
    var showLanguages by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var exportFailure by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(exportFailure) {
        exportFailure?.let {
            snackbar.showSnackbar(it)
            exportFailure = null
        }
    }
    val user = state.user

    // iOS: the recorded or estimated total, or the three lifts while there is none.
    val clubSubtitle = remember(club, state.unit) {
        val total = club?.estimatedTotalLb ?: club?.recordedTotalLb
        if (total != null && total > 0.0) state.unit.format(total) else "Squat · Bench · Deadlift"
    }
    val presetName = ActivityColorPresets.firstOrNull { it.hex.equals(selectedHex, ignoreCase = true) }?.name ?: "Custom"

    val exportAll = {
        extrasViewModel.exportAll(
            onFilesReady = { csv, json ->
                val exportDir = File(context.cacheDir, "exports").apply { mkdirs() }
                val csvFile = File(exportDir, "sgym-workouts.csv").apply { writeText(csv) }
                val jsonFile = File(exportDir, "sgym-workouts.json").apply { writeText(json) }
                val authority = "${context.packageName}.fileprovider"
                val uris = arrayListOf(
                    FileProvider.getUriForFile(context, authority, csvFile),
                    FileProvider.getUriForFile(context, authority, jsonFile),
                )
                val shareIntent = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                    type = "*/*"
                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                context.startActivity(Intent.createChooser(shareIntent, "Export workout data"))
            },
            onError = { exportFailure = it },
        )
    }

    val accent = MaterialTheme.colorScheme.primary
    val destructive = Grouped.destructive

    /** Adds one setting as a cell; browsing and search share the same cells and actions. */
    fun GroupedSectionScope.setting(row: ProfileSettingRow) {
        // Leaving search for another screen drops the keyboard, as iOS resigns the search bar.
        fun open(action: () -> Unit): () -> Unit = { focus.clearFocus(); action() }
        when (row) {
            ProfileSettingRow.YearlyActivity -> item(row.title, FastIcons.ChartBar, row.summary, chevron = true, onClick = open(onOpenYearInTraining))
            ProfileSettingRow.Badges -> item(row.title, FastIcons.Medal, row.summary, chevron = true, tag = "profile_badges", onClick = open(onOpenBadges))
            ProfileSettingRow.BodyWeight -> item(row.title, FastIcons.ChartLine, row.summary, chevron = true, tag = "profile_body_weight", onClick = open(onOpenBodyWeight))
            ProfileSettingRow.ThousandClub -> item(row.title, FastIcons.Scalemass, clubSubtitle, chevron = true, onClick = open(onOpenThousandClub))
            ProfileSettingRow.OneRepMax -> item(row.title, FastIcons.Function, row.summary, chevron = true, tag = "settings_one_rep_max", onClick = open(onOpenOneRepMax))
            ProfileSettingRow.Exercises -> item(row.title, FastIcons.Dumbbell, exerciseCount?.let { "$it exercises" }, chevron = true, tag = "profile_exercises", onClick = open(onOpenExercises))
            ProfileSettingRow.Privacy -> item(row.title) {
                GroupedSwitch(user?.isPrivate == true, viewModel::setPrivate, enabled = user != null)
            }
            ProfileSettingRow.Community -> item(row.title, FastIcons.Person2, chevron = true, tag = "profile_community", onClick = open(onOpenCommunity))
            ProfileSettingRow.Connections -> item(row.title, FastIcons.Person, chevron = true, onClick = open(onOpenConnections))
            ProfileSettingRow.Language -> item(row.title, FastIcons.Globe, state.language.label, chevron = true, onClick = open { showLanguages = true })
            ProfileSettingRow.WeightUnit -> item(row.title, FastIcons.Scalemass) {
                GroupedSegmented(WeightUnit.entries.map { it to it.symbol }, state.unit, viewModel::setUnit, segmentWidth = 56.dp)
            }
            ProfileSettingRow.Anatomy -> item(row.title, FastIcons.FigureStand) {
                GroupedSegmented(
                    listOf("male" to "Male", "female" to "Female"),
                    user?.gender?.lowercase() ?: "male",
                    viewModel::setGender,
                    enabled = user != null,
                    segmentWidth = 76.dp,
                )
            }
            ProfileSettingRow.Ai -> item(row.title, FastIcons.Sparkles, row.summary) {
                GroupedSwitch(state.aiEnabled, viewModel::setAiEnabled)
            }
            ProfileSettingRow.WeeklyTargets -> item(row.title, FastIcons.Target, chevron = true, onClick = open(onOpenWeeklyTargets))
            ProfileSettingRow.TrainingSetup -> item(row.title, FastIcons.Clipboard, chevron = true, onClick = open(onOpenTrainingSetup))
            ProfileSettingRow.CoachMemory -> item(row.title, FastIcons.HeadProfile, chevron = true, onClick = open(onOpenCoachMemory))
            ProfileSettingRow.ActivityColor -> item(row.title, FastIcons.Palette, presetName, chevron = true, onClick = open(onOpenActivityColor))
            ProfileSettingRow.RestReminder -> item(row.title, FastIcons.Timer) {
                GroupedSwitch(state.restNotificationEnabled, onCheckedChange = { setReminder("rest", it) })
            }
            ProfileSettingRow.StreakReminder -> item(row.title, FastIcons.Flame) {
                GroupedSwitch(state.streakNotificationEnabled, onCheckedChange = { setReminder("streak", it) })
            }
            ProfileSettingRow.WeeklyTargetReminder -> item(row.title, FastIcons.Flag) {
                GroupedSwitch(state.weeklyTargetNotificationEnabled, onCheckedChange = { setReminder("weekly", it) })
            }
            ProfileSettingRow.ImportData -> item(row.title, FastIcons.Download, row.summary, chevron = true, onClick = open { importing = true })
            ProfileSettingRow.ExportData -> item(
                row.title,
                FastIcons.Share,
                if (exporting) "Preparing CSV and JSON…" else null,
                enabled = !exporting,
                onClick = open(exportAll),
                trailing = if (exporting) ({ CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) }) else null,
            )
            ProfileSettingRow.Advanced -> item(row.title, FastIcons.Gear, chevron = true, onClick = open(onOpenAdvanced))
            ProfileSettingRow.Policies -> item(row.title, FastIcons.HandRaised, chevron = true, tag = "profile_policies", onClick = open(onOpenPolicies))
            ProfileSettingRow.SignOut -> item(
                row.title,
                FastIcons.SignOut,
                titleColor = accent,
                tag = "profile_sign_out",
                onClick = open(viewModel::signOut),
            )
            ProfileSettingRow.Delete -> item(
                row.title,
                FastIcons.Trash,
                titleColor = destructive,
                iconTint = destructive,
                onClick = open { dialog = "delete" },
            )
            ProfileSettingRow.DisplayName -> item(row.title, FastIcons.Pencil, user?.name, enabled = user != null, onClick = open { dialog = "name" })
            ProfileSettingRow.ProfilePhoto -> item(row.title, FastIcons.Camera, enabled = user != null && !state.isUploadingPhoto, onClick = open(pickPhoto))
        }
    }

    // The order and grouping of iOS `ProfileViewController.Section`.
    val sections: List<Triple<String?, String?, List<ProfileSettingRow>>> = listOf(
        Triple(null, null, listOf(ProfileSettingRow.Privacy)),
        Triple(
            null,
            "Squat, bench, and deadlift total toward the 1000 club.",
            listOf(ProfileSettingRow.YearlyActivity, ProfileSettingRow.Badges, ProfileSettingRow.BodyWeight, ProfileSettingRow.ThousandClub, ProfileSettingRow.OneRepMax),
        ),
        Triple(null, null, listOf(ProfileSettingRow.Exercises)),
        Triple(null, null, listOf(ProfileSettingRow.Community, ProfileSettingRow.Connections)),
        Triple("Preferences", null, listOf(ProfileSettingRow.Language, ProfileSettingRow.WeightUnit, ProfileSettingRow.Anatomy, ProfileSettingRow.Ai)),
        Triple(
            "Training",
            null,
            if (state.aiEnabled) listOf(ProfileSettingRow.WeeklyTargets, ProfileSettingRow.TrainingSetup, ProfileSettingRow.CoachMemory)
            else listOf(ProfileSettingRow.WeeklyTargets),
        ),
        Triple("Appearance", "Accent color for charts and progress.", listOf(ProfileSettingRow.ActivityColor)),
        Triple(
            "Notifications",
            "An alert when your rest ends, a reminder on the day your streak would end, and a Thursday nudge for muscle groups behind their weekly target.",
            listOf(ProfileSettingRow.RestReminder, ProfileSettingRow.StreakReminder, ProfileSettingRow.WeeklyTargetReminder),
        ),
        Triple(
            "Your data",
            "Review an SGym CSV or JSON export before importing it, or export your completed workouts.",
            listOf(ProfileSettingRow.ImportData, ProfileSettingRow.ExportData),
        ),
        Triple("Advanced", null, listOf(ProfileSettingRow.Advanced)),
        Triple("Legal", "Review data collection, storage, and account deletion policies.", listOf(ProfileSettingRow.Policies)),
        Triple("Account", "Sign out of this account on this device.", listOf(ProfileSettingRow.SignOut)),
        Triple("Danger zone", "Permanently removes your account and related training data. This cannot be undone.", listOf(ProfileSettingRow.Delete)),
    )
    val searching = query.isNotBlank()
    val results = remember(query, sections, user != null) {
        if (!searching) emptyList()
        else {
            val candidates = sections.flatMap { (header, _, rows) -> rows.map { it to header } } +
                if (user != null) listOf(ProfileSettingRow.DisplayName to null, ProfileSettingRow.ProfilePhoto to null) else emptyList()
            ProfileSettingsSearch.rank(candidates, query)
        }
    }

    val scroll = rememberScrollState()

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        containerColor = Grouped.page,
        contentWindowInsets = WindowInsets(0),
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding)) {
            Column(
                Modifier
                    .fillMaxSize()
                    .verticalScroll(scroll)
                    .statusBarsPadding()
                    .testTag("profile"),
            ) {
                Spacer(Modifier.height(44.dp))
                GroupedLargeTitle("Profile")
                GroupedSearchField(query, { query = it }, "Search settings or ask AI what to change")
                Spacer(Modifier.height(16.dp))

                if (searching) {
                    GroupedSection(header = if (results.isEmpty()) "No settings found" else null) {
                        results.forEach { setting(it) }
                    }
                    if (results.isEmpty()) Spacer(Modifier.height(8.dp))
                    if (state.aiEnabled) {
                        GroupedSection {
                            item(
                                "Ask Coach",
                                FastIcons.Sparkles,
                                "Describe a setting you want to change",
                                chevron = true,
                                onClick = { focus.clearFocus(); onAskCoach(query.trim()) },
                            )
                        }
                    }
                } else {
                    sections.forEachIndexed { index, (header, footer, rows) ->
                        GroupedSection(
                            header = header,
                            footer = if (index == 0) "Hides your workouts from community activity and rankings. Your name and photo stay visible." else footer,
                        ) {
                            if (index == 0) {
                                custom {
                                    ProfileHeader(
                                        name = user?.name,
                                        email = user?.email,
                                        imageUrl = user?.image,
                                        uploading = state.isUploadingPhoto,
                                        onPhoto = pickPhoto,
                                        onEditName = { dialog = "name" },
                                    )
                                }
                            }
                            rows.forEach { setting(it) }
                        }
                    }
                }
                Spacer(Modifier.height(120.dp))
            }
        }
    }

    if (showLanguages) {
        LanguageSheet(
            current = state.language,
            onSelect = { language ->
                showLanguages = false
                if (language != state.language) viewModel.setLanguage(language)
            },
            onDismiss = { showLanguages = false },
        )
    }

    when (dialog) {
        "name" -> RenameDialog(user?.name.orEmpty(), onSave = { viewModel.rename(it); dialog = null }, onDismiss = { dialog = null })
        "delete" -> AlertDialog(
            onDismissRequest = { dialog = null },
            title = { Text("Delete account?") },
            text = { Text("This permanently deletes your account and related training data. This action cannot be undone.") },
            confirmButton = {
                TextButton(onClick = { dialog = null; viewModel.deleteAccount() }) {
                    Text("Delete account", color = Grouped.destructive, fontWeight = FontWeight.SemiBold)
                }
            },
            dismissButton = { TextButton(onClick = { dialog = null }) { Text("Cancel") } },
        )
    }

    pendingCropUri?.let { uri ->
        ProfilePhotoCropDialog(
            uri = uri,
            onDismiss = { pendingCropUri = null },
            onConfirm = { bytes ->
                pendingCropUri = null
                viewModel.uploadPhoto(bytes, "image/jpeg")
            },
        )
    }
}

/** iOS `ProfileHeaderCell`: photo, name with a capsule Edit button, and email. */
@Composable
private fun ProfileHeader(
    name: String?,
    email: String?,
    imageUrl: String?,
    uploading: Boolean,
    onPhoto: () -> Unit,
    onEditName: () -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = Grouped.rowPadding, vertical = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .clip(CircleShape)
                .clickable(enabled = !uploading && name != null, onClickLabel = "Change profile photo", onClick = onPhoto),
        ) {
            Avatar(name = name ?: "User", imageUrl = imageUrl, size = 72.dp)
            if (uploading) CircularProgressIndicator(modifier = Modifier.size(26.dp), strokeWidth = 2.dp)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    name ?: "Loading…",
                    fontSize = 20.sp,
                    lineHeight = 25.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Grouped.label,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    "Edit",
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Grouped.label.copy(alpha = if (name != null && !uploading) 1f else 0.4f),
                    modifier = Modifier
                        .padding(start = 8.dp)
                        .clip(CircleShape)
                        .background(Grouped.fill)
                        .clickable(enabled = name != null && !uploading, onClickLabel = "Edit display name", onClick = onEditName)
                        .padding(horizontal = 12.dp, vertical = 7.dp)
                        .testTag("profile_edit_name"),
                )
            }
            if (email != null) Text(email, fontSize = 15.sp, lineHeight = 20.sp, color = Grouped.secondary)
            if (uploading) Text("Uploading photo…", fontSize = 13.sp, color = Grouped.secondary)
        }
    }
}

/** iOS shows the languages as an action sheet: every option, the current one ticked, then Cancel. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LanguageSheet(current: AppLanguage, onSelect: (AppLanguage) -> Unit, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = Grouped.page, dragHandle = null) {
        Column(Modifier.padding(top = 20.dp).navigationBarsPadding()) {
            GroupedSection(header = "Language") {
                AppLanguage.entries.forEach { language ->
                    item(language.label, onClick = { onSelect(language) }) {
                        if (language == current) {
                            Icon(FastIcons.Checkmark, contentDescription = "Selected", tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(20.dp))
                        }
                    }
                }
            }
            GroupedSection {
                custom {
                    Text(
                        "Cancel",
                        fontSize = 17.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.primary,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.fillMaxWidth().clickable(onClick = onDismiss).padding(vertical = 15.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun RenameDialog(current: String, onSave: (String) -> Unit, onDismiss: () -> Unit) {
    var name by rememberSaveable { mutableStateOf(current) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Display name") },
        text = { OutlinedTextField(value = name, onValueChange = { name = it }, singleLine = true) },
        confirmButton = { TextButton(onClick = { onSave(name.trim()) }, enabled = name.isNotBlank()) { Text("Save") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}
