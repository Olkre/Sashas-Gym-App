package space.sgym.core.data

import dev.convex.android.ClientException
import dev.convex.android.ConvexClient
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeout
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.SetMetrics

/**
 * One-shot read: the official client only has subscriptions, so take the first
 * result. [timeoutMs] bounds the wait when the socket can't connect.
 */
internal suspend inline fun <reified T> ConvexClient.queryOnce(
    name: String,
    args: Map<String, Any?>? = null,
    timeoutMs: Long = 15_000,
): T = withTimeout(timeoutMs) { subscribe<T>(name, args).first().getOrThrow() }

/**
 * Convex `v.number()` is float64. The client encodes Int/Long as int64, which
 * the server rejects, so every number sent goes through here as Double.
 */
internal fun SetMetrics.toConvexArgs(): Map<String, Any> = buildMap {
    put("kind", kind.wire)
    when (kind) {
        MetricsKind.STRENGTH -> {
            put("reps", (reps ?: 0).toDouble())
            weightLb?.let { put("weightLb", it) }
        }
        MetricsKind.CARDIO -> {
            durationMinutes?.let { put("durationMinutes", it) }
            distanceMiles?.let { put("distanceMiles", it) }
            effort?.let { put("effort", it) }
        }
        MetricsKind.ACTIVITY -> {
            durationMinutes?.let { put("durationMinutes", it) }
            effort?.let { put("effort", it) }
        }
        MetricsKind.HOLDS -> {
            put("durationSeconds", (durationSeconds ?: 0).toDouble())
            quality?.let { put("quality", it) }
        }
    }
}

/** A readable message for a failed Convex call. Production redacts server errors. */
internal fun Throwable.userMessage(fallback: String): String = when (this) {
    is ClientException.ConvexException -> message?.takeIf { it.isNotBlank() } ?: fallback
    is ClientException.ServerException -> fallback
    is kotlinx.coroutines.TimeoutCancellationException -> "Can't reach the server. Check your connection."
    else -> fallback
}
