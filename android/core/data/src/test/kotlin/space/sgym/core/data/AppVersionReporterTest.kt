package space.sgym.core.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppVersionReporterTest {
    private val info = AppVersionInfo(appVersion = "0.1.2", buildNumber = "7", osVersion = "Android 15 (API 35)")

    @Test
    fun signatureCoversAccountAndBuild() {
        assertEquals("user1|0.1.2|7|Android 15 (API 35)", appVersionSignature("user1", info))
        assertTrue(appVersionSignature("user1", info) != appVersionSignature("user2", info))
        assertTrue(appVersionSignature("user1", info) != appVersionSignature("user1", info.copy(buildNumber = "8")))
    }

    @Test
    fun reportsNewAccountOrBuildAndOtherwiseOncePerDay() {
        val signature = appVersionSignature("user1", info)
        assertTrue(isAppVersionReportDue(null, 0, signature, 1_000))
        assertFalse(isAppVersionReportDue(signature, 1_000, signature, 2_000))
        assertTrue(isAppVersionReportDue(signature, 1_000, signature, 1_000 + APP_VERSION_REPORT_INTERVAL_MS))
        assertTrue(isAppVersionReportDue(signature, 1_000, appVersionSignature("user2", info), 2_000))
        assertTrue(isAppVersionReportDue(signature, 5_000, signature, 1_000))
    }
}
