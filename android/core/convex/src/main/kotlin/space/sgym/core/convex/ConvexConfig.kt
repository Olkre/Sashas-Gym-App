package space.sgym.core.convex

import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

enum class ConvexEnvironment(val wire: String, val title: String, val defaultUrl: String) {
    PRODUCTION("production", "Production", BuildConfig.CONVEX_URL.trimEnd('/')),
    TEST("test", "Test", BuildConfig.CONVEX_TEST_URL.trimEnd('/'));

    companion object {
        fun fromWire(value: String?): ConvexEnvironment =
            entries.firstOrNull { it.wire == value } ?: PRODUCTION
    }
}

@Singleton
class ConvexConfig @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    val environment: ConvexEnvironment =
        ConvexEnvironment.fromWire(prefs.getString(KEY_ENV, null))

    /** Active Convex deployment URL for this process. */
    val deploymentUrl: String = environment.defaultUrl

    /** Google OAuth web client ID for Credential Manager, or null when not configured. */
    val googleWebClientId: String? = BuildConfig.GOOGLE_WEB_CLIENT_ID.trim().ifEmpty { null }

    /** PostHog project token from local Gradle properties, or null when unconfigured. */
    val posthogProjectToken: String? = normalizeToken(BuildConfig.POSTHOG_PROJECT_TOKEN)

    /** PostHog ingestion host. */
    val posthogHost: String = normalizeHost(BuildConfig.POSTHOG_HOST)

    fun setEnvironment(env: ConvexEnvironment) {
        prefs.edit().putString(KEY_ENV, env.wire).commit()
    }

    companion object {
        private const val PREFS_NAME = "sgym_environment"
        private const val KEY_ENV = "selected_environment"
        private const val DEFAULT_POSTHOG_HOST = "https://us.i.posthog.com"

        fun normalizeToken(raw: String?): String? =
            raw?.trim()?.takeIf { it.isNotEmpty() && it != "phc_your_project_token" && !it.contains("$(") }

        fun normalizeHost(raw: String?): String =
            raw?.trim()?.takeIf { it.isNotEmpty() && !it.contains("$(") } ?: DEFAULT_POSTHOG_HOST
    }
}
