package space.sgym.core.model

import java.io.IOException
import java.util.Base64
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AuthRefreshTest {
    private val now = 1_800_000_000_000L

    private fun jwt(expSeconds: Long?): String {
        val encoder = Base64.getUrlEncoder().withoutPadding()
        val header = encoder.encodeToString("""{"alg":"RS256"}""".toByteArray())
        val body = encoder.encodeToString((if (expSeconds == null) "{}" else """{"exp":$expSeconds}""").toByteArray())
        return "$header.$body.signature"
    }

    private fun jwtExpiringIn(ms: Long) = jwt((now + ms) / 1000)

    private class Refusal : Exception("Invalid refresh token")

    @Test
    fun readsExpiryFromTheJwtAndTreatsUnreadableTokensAsUnknown() {
        assertEquals(1_800_003_600_000L, AuthRefresh.jwtExpiryMs(jwt(1_800_003_600)))
        assertNull(AuthRefresh.jwtExpiryMs("not-a-jwt"))
        assertNull(AuthRefresh.jwtExpiryMs("a.%%%.c"))
        assertNull(AuthRefresh.jwtExpiryMs(jwt(null)))
        assertTrue(AuthRefresh.isExpiringWithin("garbage", AuthRefresh.PROACTIVE_WINDOW_MS, now))
    }

    @Test
    fun renewsInsideTheWindowAndLeavesFreshTokensAlone() {
        val window = AuthRefresh.PROACTIVE_WINDOW_MS
        assertFalse(AuthRefresh.isExpiringWithin(jwtExpiringIn(60 * 60_000L), window, now))
        assertTrue(AuthRefresh.isExpiringWithin(jwtExpiringIn(window), window, now))
        assertTrue(AuthRefresh.isExpiringWithin(jwtExpiringIn(-1_000L), window, now))
    }

    @Test
    fun schedulesTheProactiveRenewalAheadOfExpiryNeverInThePast() {
        assertEquals(50 * 60_000L, AuthRefresh.msUntilProactiveRefresh(jwtExpiringIn(60 * 60_000L), now))
        assertEquals(0L, AuthRefresh.msUntilProactiveRefresh(jwtExpiringIn(1_000L), now))
        assertNull(AuthRefresh.msUntilProactiveRefresh("garbage", now))
    }

    @Test
    fun theLoopNeverSpinsOnAnExpiredTokenAndHasAFallbackForUnreadableOnes() {
        assertEquals(50 * 60_000L, AuthRefresh.loopDelayMs(jwtExpiringIn(60 * 60_000L), now))
        assertEquals(AuthRefresh.MIN_LOOP_DELAY_MS, AuthRefresh.loopDelayMs(jwtExpiringIn(-5_000L), now))
        assertEquals(AuthRefresh.UNKNOWN_EXPIRY_LOOP_MS, AuthRefresh.loopDelayMs("garbage", now))
    }

    @Test
    fun backoffGrowsThenHoldsAndJitterIsBounded() {
        assertEquals(listOf(1_000L, 2_000L, 5_000L, 15_000L, 30_000L, 60_000L, 60_000L, 60_000L), (0..7).map { AuthRefresh.retryDelayMs(it) })
        assertEquals(1_200L, AuthRefresh.retryDelayMs(0, jitter = 1.0))
        assertEquals(1_200L, AuthRefresh.retryDelayMs(0, jitter = 9.0))
        assertEquals(1_000L, AuthRefresh.retryDelayMs(-4))
    }

    @Test
    fun returnsTheFirstSuccessWithoutWaiting() = runTest {
        val waits = mutableListOf<Long>()
        val outcome = refreshWithRetry(sleep = { waits += it }, isRefused = { false }) { "tokens" }
        assertEquals(RefreshOutcome.Renewed("tokens"), outcome)
        assertTrue(waits.isEmpty())
        assertEquals(SessionAction.Keep, outcome.action())
    }

    @Test
    fun retriesTransientFailuresWithIncreasingWaitsThenSucceeds() = runTest {
        val waits = mutableListOf<Long>()
        var calls = 0
        val outcome = refreshWithRetry(sleep = { waits += it }, jitter = { 0.0 }, isRefused = { false }) {
            calls += 1
            if (calls < 3) throw IOException("offline")
            "tokens"
        }
        assertEquals(RefreshOutcome.Renewed("tokens"), outcome)
        assertEquals(listOf(1_000L, 2_000L), waits)
    }

    @Test
    fun aRefusedRefreshTokenEndsTheRoundWithoutRetrying() = runTest {
        var calls = 0
        val outcome = refreshWithRetry(sleep = { error("must not wait") }, isRefused = { it is Refusal }) {
            calls += 1
            throw Refusal()
        }
        assertTrue(outcome is RefreshOutcome.Refused)
        assertEquals(1, calls)
        assertEquals(SessionAction.SignOut, outcome.action())
    }

    @Test
    fun givesUpAfterARoundOfTransientFailuresWithoutSigningOut() = runTest {
        var calls = 0
        val waits = mutableListOf<Long>()
        val outcome = refreshWithRetry(sleep = { waits += it }, jitter = { 0.0 }, isRefused = { false }) {
            calls += 1
            throw IOException("Server Error")
        }
        assertEquals(AuthRefresh.ATTEMPTS_PER_ROUND, calls)
        assertEquals(listOf(1_000L, 2_000L, 5_000L), waits)
        assertTrue(outcome is RefreshOutcome.GaveUp)
        assertEquals(SessionAction.RetryLater, outcome.action())
    }

    @Test
    fun theRefusalCheckMaySuspendToInspectSavedState() = runTest {
        var stored: String? = "session"
        val outcome = refreshWithRetry(isRefused = { stored == null }) {
            stored = null
            throw IllegalStateException("provider cleared the session")
        }
        assertTrue(outcome is RefreshOutcome.Refused)
    }

    @Test
    fun cancellationPropagatesInsteadOfCountingAsAFailure() = runTest {
        var failure: Throwable? = null
        try {
            refreshWithRetry(isRefused = { false }) { throw CancellationException("scope closed") }
        } catch (error: CancellationException) {
            failure = error
        }
        assertTrue(failure is CancellationException)
    }

    @Test
    fun overlappingRoundsMakeOneServerCallWhenEachRechecksInsideTheLock() = runTest {
        // ConvexAuthRepository runs rounds under a mutex and re-checks "is it due" inside it,
        // so callers that queued behind a finished round find a fresh session and return.
        val gate = CompletableDeferred<Unit>()
        val mutex = Mutex()
        var serverCalls = 0
        var fresh = false
        val rounds = List(5) {
            async {
                mutex.withLock {
                    if (!fresh) {
                        refreshWithRetry(isRefused = { false }) {
                            gate.await()
                            serverCalls += 1
                            fresh = true
                        }
                    }
                }
            }
        }
        gate.complete(Unit)
        rounds.forEach { it.await() }
        assertEquals(1, serverCalls)
    }

    @Test
    fun signInMethodsMapProvidersAndHideGuest() {
        assertEquals(SignInMethod.GOOGLE, SignInMethod.fromId("google"))
        assertEquals(SignInMethod.APPLE, SignInMethod.fromId("apple"))
        assertEquals(SignInMethod.EMAIL, SignInMethod.fromId("email"))
        assertNull(SignInMethod.fromId("guest"))
        assertNull(SignInMethod.fromId("signup"))
        assertEquals(SignInMethod.EMAIL, SignInMethod.fromSignInName("signup"))
        assertEquals(SignInMethod.APPLE, SignInMethod.fromSignInName("apple"))
        assertNull(SignInMethod.fromSignInName("guest"))
        assertNull(SignInMethod.fromId(null))
        assertEquals("Last signed in with Google", SignInMethod.GOOGLE.accessibilityLabel)
        assertEquals("Last signed in with email", SignInMethod.EMAIL.accessibilityLabel)
    }
}
