package space.sgym.android

import android.app.Application
import androidx.hilt.work.HiltWorkerFactory
import androidx.work.Configuration
import com.posthog.PersonProfiles
import com.posthog.android.PostHogAndroid
import com.posthog.android.PostHogAndroidConfig
import dagger.hilt.android.HiltAndroidApp
import javax.inject.Inject
import space.sgym.core.convex.ConvexConfig

@HiltAndroidApp
class SGymApplication : Application(), Configuration.Provider {

    @Inject
    lateinit var workerFactory: HiltWorkerFactory

    @Inject
    lateinit var convexConfig: ConvexConfig

    override fun onCreate() {
        super.onCreate()
        convexConfig.posthogProjectToken?.let { token ->
            val config = PostHogAndroidConfig(
                projectToken = token,
                host = convexConfig.posthogHost,
            ).apply {
                personProfiles = PersonProfiles.IDENTIFIED_ONLY
                errorTrackingConfig.autoCapture = false
                captureApplicationLifecycleEvents = true
                captureScreenViews = false
            }
            PostHogAndroid.setup(this, config)
        }
    }

    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder().setWorkerFactory(workerFactory).build()
}
