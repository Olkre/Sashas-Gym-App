package space.sgym.android

import android.net.Uri
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.AnalyticsTracker
import space.sgym.core.data.AppVersionReporter
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.AuthStatus
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.NoOpAnalyticsTracker
import space.sgym.core.data.NoOpAppVersionReporter
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.model.AppLanguage
import space.sgym.core.model.BodyMapGender
import space.sgym.core.model.User
import space.sgym.core.model.WorkoutDraft

@HiltViewModel
class MainViewModel @Inject constructor(
    private val auth: AuthRepository,
    private val workout: ActiveWorkoutRepository,
    private val exercises: ExerciseRepository,
    private val savedState: SavedStateHandle,
    private val settings: SettingsRepository,
    private val home: HomeRepository,
    private val generation: space.sgym.core.data.ExerciseGenerationRepository,
    private val analytics: AnalyticsTracker = NoOpAnalyticsTracker,
    private val appVersions: AppVersionReporter = NoOpAppVersionReporter,
) : ViewModel() {

    /** Publish only complete, account-scoped Home results to the widget display snapshot. */
    fun observeWidgetTraining() = combine(home.observeCalendar(), home.observeWeeklyTargets(), home.observeMuscleUsageSummary()) { calendar, targets, muscles ->
        val loadedCalendar = calendar.getOrNull()
        val loadedTargets = targets.getOrNull()
        val loadedMuscles = muscles.getOrNull()
        if (loadedCalendar != null && loadedTargets != null && loadedMuscles != null) Triple(loadedCalendar, loadedTargets, loadedMuscles) else null
    }

    val authStatus: StateFlow<AuthStatus> = auth.status
        .stateIn(viewModelScope, SharingStarted.Eagerly, AuthStatus.Loading)

    /** Drives the "workout in progress" bar above the tabs. */
    val activeWorkout: StateFlow<WorkoutDraft?> = workout.draft

    val activityColorHex: StateFlow<String> = settings.activityColorHex
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), "30A32E")

    val aiEnabled: StateFlow<Boolean> = settings.aiEnabled
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), true)

    val restNotificationEnabled: StateFlow<Boolean> = settings.restNotificationEnabled
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), true)

    val appLanguage: StateFlow<AppLanguage> = settings.appLanguage
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), AppLanguage.SYSTEM)

    private val _offerTrainingSetup = kotlinx.coroutines.flow.MutableStateFlow(false)
    val offerTrainingSetup: StateFlow<Boolean> = _offerTrainingSetup
    private var checkedTrainingSetupForUser: String? = null
    private var signedInUserId: String? = null

    /** The app came to the foreground: the reporter sends only for a new build or after a day. */
    fun appForegrounded() {
        reportAppVersion()
        viewModelScope.launch { auth.renewSessionIfDue() }
    }

    private fun reportAppVersion() {
        val uid = signedInUserId ?: return
        viewModelScope.launch { appVersions.reportIfDue(uid) }
    }

    fun consumeTrainingSetupOffer() {
        _offerTrainingSetup.value = false
    }

    /** The signed-in account, for the Profile tab's photo. */
    @OptIn(ExperimentalCoroutinesApi::class)
    val profile: StateFlow<User?> = auth.status
        .flatMapLatest { status -> if (status == AuthStatus.SignedIn) auth.observeMe() else flowOf(null) }
        .catch { emit(null) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    /** Body map figure from the profile (Settings), for every body map in the app. */
    val bodyMapGender: StateFlow<BodyMapGender> = profile
        .map { BodyMapGender.fromProfile(it?.gender) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), BodyMapGender.MALE)

    @OptIn(ExperimentalCoroutinesApi::class)
    val iconJobs = auth.status.flatMapLatest { status ->
        if (status == AuthStatus.SignedIn) generation.iconJobs().map { it.getOrDefault(emptyList()) }
        else flowOf(emptyList())
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    fun acknowledgeIcon(id: String) {
        viewModelScope.launch { runCatching { generation.acknowledge(id) } }
    }

    init {
        // Survives rotation because the ViewModel does; runs once per process.
        viewModelScope.launch { auth.restore() }
        viewModelScope.launch {
            auth.status.map { it == AuthStatus.SignedIn }.distinctUntilChanged().collectLatest { signedIn ->
                if (signedIn) auth.keepSessionFresh()
            }
        }
        viewModelScope.launch {
            profile.collect { user ->
                val uid = user?.id
                signedInUserId = uid
                if (uid == null) {
                    checkedTrainingSetupForUser = null
                    _offerTrainingSetup.value = false
                } else {
                    analytics.identify(uid)
                    analytics.consumePendingSignIn(uid)
                    reportAppVersion()
                    if (checkedTrainingSetupForUser != uid) {
                        checkedTrainingSetupForUser = uid
                        settings.trainingSetup().onSuccess { snapshot ->
                            if (snapshot?.pending == true && checkedTrainingSetupForUser == uid) {
                                _offerTrainingSetup.value = true
                            }
                        }
                    }
                }
            }
        }
    }

    val pendingLink = savedState.getStateFlow<String?>("pendingLink", null)

    fun receiveLink(uri: String) {
        if (AppLink.parse(uri) != null) savedState["pendingLink"] = uri
    }

    fun linkHandled(uri: String) {
        if (pendingLink.value == uri) savedState["pendingLink"] = null
    }

    internal suspend fun resolveLink(link: AppLink): AppLink = when (link) {
        AppLink.Workout -> if (workout.resumeExisting()) link else AppLink.Home
        is AppLink.Session -> if (workout.resumeExisting(link.id)) AppLink.Workout else link
        is AppLink.Exercise -> {
            val catalog = withTimeoutOrNull(2_000) { exercises.observeExercises().first { it.isNotEmpty() } }.orEmpty()
            val match = catalog.firstOrNull { it.id == link.nameOrId }
                ?: catalog.firstOrNull { it.name.equals(link.nameOrId, ignoreCase = true) }
            match?.let { AppLink.Exercise(it.id) } ?: AppLink.Exercises
        }
        else -> link
    }

    fun handleAuthRedirect(uri: Uri) {
        viewModelScope.launch {
            auth.handleOAuthCallback(uri)
        }
    }
}
