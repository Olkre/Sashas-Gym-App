package space.sgym.core.data

import com.posthog.PostHog
import java.util.concurrent.atomic.AtomicReference
import javax.inject.Inject
import javax.inject.Singleton
import space.sgym.core.convex.ConvexConfig

object AnalyticsEvents {
    const val USER_SIGNED_IN = "user_signed_in"
    const val WORKOUT_STARTED = "workout_started"
    const val WORKOUT_FINISHED = "workout_finished"
    const val SHARED_SESSION_JOINED = "shared_session_joined"
    const val SET_LOGGED = "set_logged"
    const val FORM_REVIEW_RUN = "form_review_run"
    const val SET_SUGGESTION_ACCEPTED = "set_suggestion_accepted"
    const val REST_TIMER_STARTED = "rest_timer_started"
    const val REST_TIMER_EXPIRED = "rest_timer_expired"
}

interface AnalyticsSink {
    fun identify(userId: String)
    fun reset()
    fun capture(event: String, properties: Map<String, Any>?)
}

internal object PostHogAnalyticsSink : AnalyticsSink {
    override fun identify(userId: String) {
        PostHog.identify(distinctId = userId)
    }

    override fun reset() {
        PostHog.reset()
    }

    override fun capture(event: String, properties: Map<String, Any>?) {
        PostHog.capture(event = event, properties = properties)
    }
}

interface AnalyticsTracker {
    fun identify(userId: String?)
    fun reset()
    fun track(event: String, properties: Map<String, Any> = emptyMap())
    fun markPendingSignIn(method: String)
    fun consumePendingSignIn(userId: String)
}

object NoOpAnalyticsTracker : AnalyticsTracker {
    override fun identify(userId: String?) = Unit
    override fun reset() = Unit
    override fun track(event: String, properties: Map<String, Any>) = Unit
    override fun markPendingSignIn(method: String) = Unit
    override fun consumePendingSignIn(userId: String) = Unit
}

class DefaultAnalyticsTracker(
    private val enabled: Boolean,
    private val sink: AnalyticsSink = PostHogAnalyticsSink,
) : AnalyticsTracker {
    private val identifiedUserId = AtomicReference<String?>(null)
    private val pendingSignInMethod = AtomicReference<String?>(null)

    /** Identifies the member strictly by Convex user ID with no email, display name, or other PII. */
    override fun identify(userId: String?) {
        val cleanId = userId?.trim()?.takeIf { it.isNotEmpty() } ?: return
        if (!enabled) return
        val previous = identifiedUserId.getAndSet(cleanId)
        if (previous != cleanId) {
            sink.identify(cleanId)
        }
    }

    override fun reset() {
        identifiedUserId.set(null)
        pendingSignInMethod.set(null)
        if (enabled) {
            sink.reset()
        }
    }

    override fun track(event: String, properties: Map<String, Any>) {
        if (!enabled) return
        sink.capture(event, properties.ifEmpty { null })
    }

    override fun markPendingSignIn(method: String) {
        pendingSignInMethod.set(method)
    }

    override fun consumePendingSignIn(userId: String) {
        val cleanId = userId.trim().takeIf { it.isNotEmpty() } ?: return
        val method = pendingSignInMethod.getAndSet(null) ?: return
        identify(cleanId)
        track(AnalyticsEvents.USER_SIGNED_IN, mapOf("method" to method))
    }
}

@Singleton
internal class PostHogAnalyticsTracker @Inject constructor(
    config: ConvexConfig,
) : AnalyticsTracker {
    private val delegate = DefaultAnalyticsTracker(enabled = config.posthogProjectToken != null)

    override fun identify(userId: String?) = delegate.identify(userId)
    override fun reset() = delegate.reset()
    override fun track(event: String, properties: Map<String, Any>) = delegate.track(event, properties)
    override fun markPendingSignIn(method: String) = delegate.markPendingSignIn(method)
    override fun consumePendingSignIn(userId: String) = delegate.consumePendingSignIn(userId)
}
