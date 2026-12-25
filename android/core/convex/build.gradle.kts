import java.util.Properties
import java.net.URI

plugins {
    alias(libs.plugins.sgym.android.library)
    alias(libs.plugins.sgym.hilt)
    alias(libs.plugins.kotlin.serialization)
}

// Explicit deployment URLs prevent forks from connecting to another installation.
val localProperties = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use(::load)
}
fun deploymentUrl(name: String): String {
    val value = (providers.gradleProperty(name).orNull ?: localProperties.getProperty(name))?.trim()
    val uri = value?.let { runCatching { URI(it) }.getOrNull() }
    require(uri != null && uri.scheme == "https" && uri.host != null && uri.userInfo == null &&
        uri.query == null && uri.fragment == null && (uri.path.isNullOrEmpty() || uri.path == "/")) {
        "Set $name to an HTTPS Convex deployment origin using -P$name=... or android/local.properties."
    }
    return value!!.trimEnd('/')
}
val convexUrl = deploymentUrl("sgym.convexUrl")
val convexTestUrl = deploymentUrl("sgym.convexTestUrl")
require(convexUrl != convexTestUrl) { "Production and test Convex URLs must be different." }

// Google sign-in: the Google OAuth *web* client ID that the Convex deployment
// uses as AUTH_GOOGLE_ID. Set with -Psgym.googleWebClientId=... or a
// `sgym.googleWebClientId=...` line in android/local.properties. When empty the
// app hides the Google button.
val googleWebClientId: String = providers.gradleProperty("sgym.googleWebClientId").orNull
    ?: localProperties.getProperty("sgym.googleWebClientId")
    ?: ""

// PostHog analytics: set with -Psgym.posthogProjectToken=... / -Psgym.posthogHost=...
// or `sgym.posthogProjectToken=` / `sgym.posthogHost=` in android/local.properties.
val posthogProjectToken: String = providers.gradleProperty("sgym.posthogProjectToken").orNull
    ?: localProperties.getProperty("sgym.posthogProjectToken")
    ?: localProperties.getProperty("POSTHOG_PROJECT_TOKEN")
    ?: ""
val posthogHost: String = providers.gradleProperty("sgym.posthogHost").orNull
    ?: localProperties.getProperty("sgym.posthogHost")
    ?: localProperties.getProperty("POSTHOG_HOST")
    ?: "https://us.i.posthog.com"

fun String.escapeBuildConfig(): String =
    replace("\\", "\\\\").replace("\"", "\\\"")

android {
    namespace = "space.sgym.core.convex"
    buildFeatures.buildConfig = true
    defaultConfig {
        buildConfigField("String", "CONVEX_URL", "\"${convexUrl.escapeBuildConfig()}\"")
        buildConfigField("String", "CONVEX_TEST_URL", "\"${convexTestUrl.escapeBuildConfig()}\"")
        buildConfigField("String", "GOOGLE_WEB_CLIENT_ID", "\"${googleWebClientId.escapeBuildConfig()}\"")
        buildConfigField("String", "POSTHOG_PROJECT_TOKEN", "\"${posthogProjectToken.escapeBuildConfig()}\"")
        buildConfigField("String", "POSTHOG_HOST", "\"${posthogHost.escapeBuildConfig()}\"")
    }
}

dependencies {
    api(libs.convex.android)
    api(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.core)
    testImplementation(libs.kotlinx.coroutines.test)
}
