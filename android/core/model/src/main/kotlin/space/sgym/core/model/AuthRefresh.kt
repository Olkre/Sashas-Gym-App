package space.sgym.core.model

import java.util.Base64
import kotlin.random.Random
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull

/**
 * Decisions for keeping a saved Convex Auth session alive. This is pure Kotlin so it
 * runs in JVM unit tests; the Android wiring is in `ConvexAuthRepository`.
 *
 * The rule: a session ends only when the server refuses the refresh token. Being
 * offline, a timeout or a server error never ends it, because the refresh token is
 * still good and a later attempt may work.
 */
object AuthRefresh {
    /** Renew this long before the access token (JWT) expires. */
    const val PROACTIVE_WINDOW_MS: Long = 10 * 60_000L

    /** Waits between attempts after a transient failure. The last value repeats. */
    val RETRY_DELAYS_MS: List<Long> = listOf(1_000L, 2_000L, 5_000L, 15_000L, 30_000L, 60_000L)

    /** Attempts in one round before waiting for the next trigger. */
    const val ATTEMPTS_PER_ROUND: Int = 4

    /** Never wake the renewal loop more often than this, even if a token looks expired. */
    const val MIN_LOOP_DELAY_MS: Long = 30_000L

    /** Loop wake-up when the token's expiry can't be read. */
    const val UNKNOWN_EXPIRY_LOOP_MS: Long = 5 * 60_000L

    private val json = Json { ignoreUnknownKeys = true }

    /** The `exp` claim in milliseconds since the epoch, or null when the token can't be read. */
    fun jwtExpiryMs(jwt: String): Long? = runCatching {
        val payload = jwt.split('.')[1]
        val text = String(Base64.getUrlDecoder().decode(payload))
        json.parseToJsonElement(text).jsonObject["exp"]?.jsonPrimitive?.longOrNull?.times(1000)
    }.getOrNull()

    /** True when the expiry is unreadable, passed, or within [windowMs]. */
    fun isExpiringWithin(jwt: String, windowMs: Long, nowMs: Long): Boolean {
        val expiry = jwtExpiryMs(jwt) ?: return true
        return expiry - nowMs <= windowMs
    }

    /** How long to wait before the proactive renewal; null when the expiry can't be read. */
    fun msUntilProactiveRefresh(jwt: String, nowMs: Long): Long? =
        jwtExpiryMs(jwt)?.let { (it - PROACTIVE_WINDOW_MS - nowMs).coerceAtLeast(0L) }

    /** How long the renewal loop sleeps for [jwt]. */
    fun loopDelayMs(jwt: String, nowMs: Long): Long =
        msUntilProactiveRefresh(jwt, nowMs)?.coerceAtLeast(MIN_LOOP_DELAY_MS) ?: UNKNOWN_EXPIRY_LOOP_MS

    /** Delay before retry number [attempt] (0 is the first retry). [jitter] in 0..1 adds up to 20%. */
    fun retryDelayMs(attempt: Int, jitter: Double = 0.0): Long {
        val base = RETRY_DELAYS_MS[attempt.coerceIn(0, RETRY_DELAYS_MS.lastIndex)]
        return (base * (1.0 + 0.2 * jitter.coerceIn(0.0, 1.0))).toLong()
    }
}

sealed interface RefreshOutcome<out T> {
    data class Renewed<T>(val value: T) : RefreshOutcome<T>

    /** The server refused the refresh token: only signing in again helps. */
    data class Refused(val cause: Throwable) : RefreshOutcome<Nothing>

    /** Every attempt in the round failed transiently; the session is still good. */
    data class GaveUp(val cause: Throwable, val attempts: Int) : RefreshOutcome<Nothing>
}

enum class SessionAction { Keep, SignOut, RetryLater }

/** What a finished refresh round means for the saved session. */
fun RefreshOutcome<*>.action(): SessionAction = when (this) {
    is RefreshOutcome.Renewed -> SessionAction.Keep
    is RefreshOutcome.Refused -> SessionAction.SignOut
    is RefreshOutcome.GaveUp -> SessionAction.RetryLater
}

/**
 * Runs [block], retrying transient failures with backoff. A failure for which [isRefused]
 * is true ends the round at once, without a retry. Cancellation is never swallowed.
 */
suspend fun <T> refreshWithRetry(
    maxAttempts: Int = AuthRefresh.ATTEMPTS_PER_ROUND,
    sleep: suspend (Long) -> Unit = { delay(it) },
    jitter: () -> Double = { Random.nextDouble() },
    isRefused: suspend (Throwable) -> Boolean,
    block: suspend () -> T,
): RefreshOutcome<T> {
    require(maxAttempts >= 1) { "maxAttempts must be at least 1" }
    var last: Throwable? = null
    for (attempt in 0 until maxAttempts) {
        try {
            return RefreshOutcome.Renewed(block())
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Throwable) {
            last = failure
            if (isRefused(failure)) return RefreshOutcome.Refused(failure)
        }
        if (attempt < maxAttempts - 1) sleep(AuthRefresh.retryDelayMs(attempt, jitter()))
    }
    return RefreshOutcome.GaveUp(checkNotNull(last), maxAttempts)
}

/** The sign-in options that show a "Last used" badge. */
enum class SignInMethod(val id: String, val label: String) {
    GOOGLE("google", "Google"),
    APPLE("apple", "Apple"),
    EMAIL("email", "email");

    /** Spoken by screen readers for the badge, e.g. "Last signed in with Google". */
    val accessibilityLabel: String get() = "Last signed in with $label"

    companion object {
        /** Maps a stored value or OAuth provider name; guest and unknown names have no badge. */
        fun fromId(id: String?): SignInMethod? = entries.firstOrNull { it.id == id }

        /** Maps the sign-in names used for analytics: creating an account with email counts as email. */
        fun fromSignInName(name: String?): SignInMethod? = if (name == "signup") EMAIL else fromId(name)
    }
}
