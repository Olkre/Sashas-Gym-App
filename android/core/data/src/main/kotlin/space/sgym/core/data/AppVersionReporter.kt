package space.sgym.core.data

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import dagger.hilt.android.qualifiers.ApplicationContext
import dev.convex.android.ConvexClientWithAuth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.serialization.json.JsonElement
import space.sgym.core.convex.AuthSession

/** What this install tells the server about itself (`convex/appVersions.ts`). */
data class AppVersionInfo(
    val appVersion: String,
    val buildNumber: String,
    val osVersion: String,
)

/**
 * Tells Convex which build this install runs when the user signs in or the app returns to the
 * foreground. Safe to call as often as needed: it sends only for a new build or account, or
 * after a day. Failures are ignored and retried on the next call.
 */
interface AppVersionReporter {
    suspend fun reportIfDue(userId: String)
}

object NoOpAppVersionReporter : AppVersionReporter {
    override suspend fun reportIfDue(userId: String) = Unit
}

/** Matches the server: an unchanged build is re-reported once a day. */
const val APP_VERSION_REPORT_INTERVAL_MS: Long = 24L * 60 * 60 * 1000

internal fun appVersionSignature(userId: String, info: AppVersionInfo): String =
    listOf(userId, info.appVersion, info.buildNumber, info.osVersion).joinToString("|")

internal fun isAppVersionReportDue(
    storedSignature: String?,
    storedAtMs: Long,
    signature: String,
    nowMs: Long,
): Boolean = storedSignature != signature ||
    nowMs < storedAtMs ||
    nowMs - storedAtMs >= APP_VERSION_REPORT_INTERVAL_MS

@Singleton
internal class ConvexAppVersionReporter @Inject constructor(
    @ApplicationContext private val context: Context,
    private val client: ConvexClientWithAuth<AuthSession>,
) : AppVersionReporter {
    private val preferences by lazy { context.getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE) }
    private val reporting = Mutex()
    private var lastAttempt: Pair<String, Long>? = null

    override suspend fun reportIfDue(userId: String) {
        val info = currentInfo() ?: return
        val signature = appVersionSignature(userId, info)
        val now = System.currentTimeMillis()
        if (!reporting.tryLock()) return
        try {
            val due = isAppVersionReportDue(
                storedSignature = preferences.getString(KEY_SIGNATURE, null),
                storedAtMs = preferences.getLong(KEY_AT, 0L),
                signature = signature,
                nowMs = now,
            )
            if (!due) return
            lastAttempt?.let { (previous, at) ->
                if (previous == signature && now - at in 0 until RETRY_MS) return
            }
            lastAttempt = signature to now
            client.mutation<JsonElement?>(
                "appVersions:report",
                mapOf(
                    "platform" to "android",
                    "app" to "android",
                    "appVersion" to info.appVersion,
                    "buildNumber" to info.buildNumber,
                    "osVersion" to info.osVersion,
                ),
            )
            preferences.edit().putString(KEY_SIGNATURE, signature).putLong(KEY_AT, now).apply()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
        } finally {
            reporting.unlock()
        }
    }

    @Suppress("DEPRECATION")
    private fun currentInfo(): AppVersionInfo? {
        val packageInfo = try {
            context.packageManager.getPackageInfo(context.packageName, 0)
        } catch (_: PackageManager.NameNotFoundException) {
            return null
        }
        val build = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) packageInfo.longVersionCode else packageInfo.versionCode.toLong()
        return AppVersionInfo(
            appVersion = packageInfo.versionName.orEmpty(),
            buildNumber = build.toString(),
            osVersion = "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
        )
    }

    private companion object {
        const val PREFERENCES_NAME = "sgym_app_version_report"
        const val KEY_SIGNATURE = "signature"
        const val KEY_AT = "at"
        const val RETRY_MS = 2 * 60 * 1000L
    }
}
