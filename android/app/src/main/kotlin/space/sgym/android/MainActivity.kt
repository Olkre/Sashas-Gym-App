package space.sgym.android

import android.app.LocaleManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.LocaleList
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dagger.hilt.android.AndroidEntryPoint
import javax.inject.Inject
import kotlin.system.exitProcess
import space.sgym.core.convex.ConvexConfig
import space.sgym.core.data.AuthStatus
import space.sgym.core.designsystem.LocalAppLanguage
import space.sgym.core.designsystem.LocalConvexDeploymentUrl
import space.sgym.core.designsystem.SGymTheme
import space.sgym.core.designsystem.bodymap.LocalBodyMapGender
import space.sgym.core.designsystem.parseHexColor
import space.sgym.core.model.AppLanguage
import space.sgym.feature.auth.SignInScreen
import space.sgym.feature.settings.PoliciesScreen
import space.sgym.feature.workout.WorkoutNotificationNotifier
import space.sgym.android.widgets.TrainingWidgetSnapshot

@AndroidEntryPoint
class MainActivity : ComponentActivity() {

    private val viewModel: MainViewModel by viewModels()

    @Inject lateinit var convexConfig: ConvexConfig

    override fun onCreate(savedInstanceState: Bundle?) {
        // Keep the system splash up until we know whether a session exists,
        // so signed-in users never see the sign-in screen flash.
        installSplashScreen().setKeepOnScreenCondition {
            viewModel.authStatus.value == AuthStatus.Loading
        }
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) handleIncomingIntent(intent)
        setContent {
            val colorHex by viewModel.activityColorHex.collectAsStateWithLifecycle()
            val accentColor = remember(colorHex) { parseHexColor(colorHex) }
            val bodyMapGender by viewModel.bodyMapGender.collectAsStateWithLifecycle()
            val appLanguage by viewModel.appLanguage.collectAsStateWithLifecycle()
            val aiEnabled by viewModel.aiEnabled.collectAsStateWithLifecycle()
            val restNotificationEnabled by viewModel.restNotificationEnabled.collectAsStateWithLifecycle()
            val offerTrainingSetup by viewModel.offerTrainingSetup.collectAsStateWithLifecycle()

            LaunchedEffect(appLanguage) {
                applyPerAppLocale(appLanguage)
            }

            SGymTheme(accentColor = accentColor) {
                CompositionLocalProvider(
                    LocalConvexDeploymentUrl provides convexConfig.deploymentUrl,
                    LocalBodyMapGender provides bodyMapGender,
                    LocalAppLanguage provides appLanguage,
                ) {
                    val status by viewModel.authStatus.collectAsStateWithLifecycle()
                    val workout by viewModel.activeWorkout.collectAsStateWithLifecycle()
                    val context = androidx.compose.ui.platform.LocalContext.current
                    var permissionRevision by remember { mutableStateOf(0) }
                    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
                        permissionRevision++
                        viewModel.appForegrounded()
                    }
                    LaunchedEffect(status, workout, restNotificationEnabled, permissionRevision) {
                        if (status == AuthStatus.SignedIn) WorkoutNotificationNotifier.update(context, workout, restNotificationEnabled)
                        else if (status == AuthStatus.SignedOut) WorkoutNotificationNotifier.cancel(context)
                    }
                    val pendingLink by viewModel.pendingLink.collectAsStateWithLifecycle()
                    val profile by viewModel.profile.collectAsStateWithLifecycle()
                    LaunchedEffect(status, profile?.id, colorHex, bodyMapGender) {
                        when (status) {
                            AuthStatus.SignedOut -> TrainingWidgetSnapshot.clear(context)
                            AuthStatus.SignedIn -> {
                                val id = profile?.id
                                if (id == null) TrainingWidgetSnapshot.clear(context)
                                else {
                                    val owner = "${convexConfig.deploymentUrl}:$id"
                                    TrainingWidgetSnapshot.prepareOwner(context, owner)
                                    viewModel.observeWidgetTraining().collect { data ->
                                        if (data != null) {
                                            val (calendar, targets, muscles) = data
                                            TrainingWidgetSnapshot.publish(
                                                context, owner, calendar, targets, muscles, colorHex, bodyMapGender,
                                            )
                                        }
                                    }
                                }
                            }
                            AuthStatus.Loading -> Unit
                        }
                    }
                    val iconJobs by viewModel.iconJobs.collectAsStateWithLifecycle()
                    val shownJobs = remember { mutableSetOf<String>() }
                    LaunchedEffect(iconJobs) {
                        iconJobs.filter { !it.running }.forEach { job ->
                            if (shownJobs.add(job.id)) {
                                android.widget.Toast.makeText(
                                    context,
                                    if (job.status == "succeeded") "Icon ready for ${job.name}" else job.error ?: "Couldn't generate icon for ${job.name}",
                                    android.widget.Toast.LENGTH_LONG,
                                ).show()
                                viewModel.acknowledgeIcon(job.id)
                            }
                        }
                    }
                    // Crossfade between auth states so sign-in → home doesn't hard-cut.
                    AnimatedContent(
                        targetState = status,
                        transitionSpec = { fadeIn(tween(250)) togetherWith fadeOut(tween(150)) },
                        label = "authStatus",
                    ) { current ->
                        when (current) {
                            AuthStatus.Loading -> Unit
                            AuthStatus.SignedOut -> {
                                var showingPrivacy by rememberSaveable { mutableStateOf(false) }
                                BackHandler(enabled = showingPrivacy) { showingPrivacy = false }
                                val screenState = rememberSaveableStateHolder()
                                if (showingPrivacy) {
                                    PoliciesScreen(onBack = { showingPrivacy = false })
                                } else {
                                    screenState.SaveableStateProvider("auth") {
                                        SignInScreen(onPrivacy = { showingPrivacy = true })
                                    }
                                }
                            }
                            AuthStatus.SignedIn -> SGymApp(
                                activeWorkout = workout,
                                profile = profile,
                                aiEnabled = aiEnabled,
                                offerTrainingSetup = offerTrainingSetup,
                                onConsumeTrainingSetupOffer = viewModel::consumeTrainingSetupOffer,
                                onRestartApp = ::restartForEnvironmentSwitch,
                                pendingLink = pendingLink.takeIf { status == AuthStatus.SignedIn },
                                resolveLink = viewModel::resolveLink,
                                onLinkHandled = viewModel::linkHandled,
                            )
                        }
                    }
                }
            }
        }
    }

    private fun applyPerAppLocale(language: AppLanguage) {
        if (Build.VERSION.SDK_INT >= 33) {
            val localeManager = getSystemService(LocaleManager::class.java) ?: return
            val target = language.tag?.let { LocaleList.forLanguageTags(it) } ?: LocaleList.getEmptyLocaleList()
            if (localeManager.applicationLocales != target) {
                localeManager.applicationLocales = target
            }
        }
    }

    private fun restartForEnvironmentSwitch() {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName) ?: return
        val restartIntent = Intent.makeRestartActivityTask(launchIntent.component)
        startActivity(restartIntent)
        exitProcess(0)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        if (uri.scheme == "sgymapp" && uri.host == "auth") {
            viewModel.handleAuthRedirect(uri)
        } else {
            viewModel.receiveLink(uri.toString())
        }
    }
}
