package space.sgym.core.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AnalyticsTrackerTest {
    private class RecordingSink : AnalyticsSink {
        val identified = mutableListOf<String>()
        var resets = 0
        val events = mutableListOf<Pair<String, Map<String, Any>?>>()

        override fun identify(userId: String) {
            identified += userId
        }

        override fun reset() {
            resets++
        }

        override fun capture(event: String, properties: Map<String, Any>?) {
            events += event to properties
        }
    }

    @Test
    fun identifyDeduplicatesAndUsesUserIdOnly() {
        val sink = RecordingSink()
        val tracker = DefaultAnalyticsTracker(enabled = true, sink = sink)

        tracker.identify("  ")
        tracker.identify("user_abc")
        tracker.identify("user_abc")
        tracker.reset()
        tracker.identify("user_abc")

        assertEquals(listOf("user_abc", "user_abc"), sink.identified)
        assertEquals(1, sink.resets)
    }

    @Test
    fun consumePendingSignInIdentifiesAndTracksSignInEvent() {
        val sink = RecordingSink()
        val tracker = DefaultAnalyticsTracker(enabled = true, sink = sink)

        tracker.markPendingSignIn("google")
        tracker.consumePendingSignIn("user_123")
        // Second call should be a no-op once consumed.
        tracker.consumePendingSignIn("user_123")

        assertEquals(listOf("user_123"), sink.identified)
        assertEquals(1, sink.events.size)
        assertEquals(AnalyticsEvents.USER_SIGNED_IN, sink.events[0].first)
        assertEquals("google", sink.events[0].second?.get("method"))
    }

    @Test
    fun disabledTrackerDoesNotEmitEvents() {
        val sink = RecordingSink()
        val tracker = DefaultAnalyticsTracker(enabled = false, sink = sink)

        tracker.identify("user_123")
        tracker.markPendingSignIn("email")
        tracker.consumePendingSignIn("user_123")
        tracker.track(AnalyticsEvents.WORKOUT_STARTED, mapOf("source" to "manual"))
        tracker.reset()

        assertEquals(emptyList<String>(), sink.identified)
        assertEquals(emptyList<Pair<String, Map<String, Any>?>>(), sink.events)
        assertEquals(0, sink.resets)
        assertNull(NoOpAnalyticsTracker.let { null })
    }

    @Test
    fun normalizePostHogConfigRejectsEmptyPlaceholdersAndUnexpandedVars() {
        assertNull(space.sgym.core.convex.ConvexConfig.normalizeToken(""))
        assertNull(space.sgym.core.convex.ConvexConfig.normalizeToken("   "))
        assertNull(space.sgym.core.convex.ConvexConfig.normalizeToken("phc_your_project_token"))
        assertNull(space.sgym.core.convex.ConvexConfig.normalizeToken("$(POSTHOG_PROJECT_TOKEN)"))
        assertEquals("phc_template_123", space.sgym.core.convex.ConvexConfig.normalizeToken("  phc_template_123  "))
        assertEquals("https://us.i.posthog.com", space.sgym.core.convex.ConvexConfig.normalizeHost(""))
        assertEquals("https://us.i.posthog.com", space.sgym.core.convex.ConvexConfig.normalizeHost("$(POSTHOG_HOST)"))
        assertEquals("https://eu.i.posthog.com", space.sgym.core.convex.ConvexConfig.normalizeHost("https://eu.i.posthog.com"))
    }
}
