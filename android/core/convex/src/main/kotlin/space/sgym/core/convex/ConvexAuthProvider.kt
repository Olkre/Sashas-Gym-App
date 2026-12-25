package space.sgym.core.convex

import android.content.Context
import android.net.ConnectivityManager
import android.util.Base64
import dagger.hilt.android.qualifiers.ApplicationContext
import dev.convex.android.AuthProvider
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull

/**
 * Plugs Convex Auth's email/password and Google ID token flows into the official client's
 * [AuthProvider] contract.
 *
 * - [login] uses the credentials staged with [stage] (the contract has no
 *   parameter for them, since it was designed around hosted login pages).
 * - [loginFromCache] restores the saved session and rotates it with the refresh
 *   token. The client also calls it when the server rejects an expired JWT.
 */
@Singleton
class ConvexAuthProvider @Inject constructor(
    private val api: ConvexAuthApi,
    private val store: TokenStore,
    @ApplicationContext context: Context,
) : AuthProvider<AuthSession> {

    private val connectivity = context.getSystemService(ConnectivityManager::class.java)

    @Volatile
    private var staged: SignInRequest? = null

    /** Refresh tokens rotate, so only one refresh may run at a time. */
    private val refreshLock = Mutex()
    private var tokenChanged: ((String?) -> Unit)? = null

    fun stage(request: SignInRequest) {
        staged = request
    }

    override suspend fun login(
        context: Context,
        onIdToken: (String?) -> Unit,
    ): Result<AuthSession> = refreshLock.withLock {
        runCatching {
            val request = checkNotNull(staged) { "No credentials staged for sign-in." }
            staged = null
            val session = when (request) {
                is PasswordSignIn -> api.signInWithPassword(request)
                is GoogleIdTokenSignIn -> api.signInWithGoogleIdToken(request.idToken)
                is OAuthSignIn -> api.finishOAuth(request.provider, request.code, request.verifier)
            }
            store.save(session)
            tokenChanged = onIdToken
            session
        }
    }

    /**
     * A JWT for plain HTTP calls that bypass the WebSocket client (the Coach
     * stream). Refreshes when it expires within a minute, or when [forceRefresh]
     * is set after the server rejected it. Null when signed out.
     */
    suspend fun accessToken(forceRefresh: Boolean = false): String? = refreshLock.withLock {
        val saved = store.load() ?: return null
        if (!forceRefresh && !isExpiringSoon(saved.token)) return saved.token
        try {
            refreshAndSave(saved).also { tokenChanged?.invoke(it.token) }.token
        } catch (offline: IOException) {
            saved.token
        } catch (rejected: AuthRejectedException) {
            tokenChanged?.invoke(null)
            null
        }
    }

    override suspend fun loginFromCache(onIdToken: (String?) -> Unit): Result<AuthSession> = refreshLock.withLock {
        runCatching {
            restore().also { tokenChanged = onIdToken }
        }.onFailure { if (it is AuthRejectedException) tokenChanged?.invoke(null) }
    }

    /** Pushes a renewed token into the current WebSocket without re-entering the login flow. */
    suspend fun renewSession(expectedToken: String) = refreshLock.withLock {
        val notify = tokenChanged ?: return@withLock
        val saved = store.load() ?: throw AuthRejectedException("Not signed in.")
        if (saved.token != expectedToken) return@withLock
        notify(refreshAndSave(saved).token)
    }

    private suspend fun restore(): AuthSession {
        val saved = store.load() ?: throw AuthRejectedException("Not signed in.")
        // Start with the same offline fallback as an I/O failure when there is no route.
        if (connectivity?.let { it.activeNetwork == null } == true) return saved
        return try {
            refreshAndSave(saved)
        } catch (offline: IOException) {
            // Keep the user signed in offline; the client refreshes again once
            // the server rejects the stale JWT.
            saved
        }
    }

    private suspend fun refreshAndSave(saved: AuthSession): AuthSession = try {
        api.refresh(saved.refreshToken).also { store.save(it) }
    } catch (rejected: AuthRejectedException) {
        store.clear()
        throw rejected
    }

    private fun isExpiringSoon(jwt: String): Boolean {
        val exp = runCatching {
            val payload = jwt.split('.')[1]
            val text = String(Base64.decode(payload, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP))
            Json.parseToJsonElement(text).jsonObject["exp"]?.jsonPrimitive?.longOrNull
        }.getOrNull() ?: return true
        return exp * 1000 - System.currentTimeMillis() < 60_000
    }

    override suspend fun logout(context: Context): Result<Void?> = refreshLock.withLock {
        staged = null
        tokenChanged = null
        store.clear()
        Result.success(null)
    }

    override fun extractIdToken(authResult: AuthSession): String = authResult.token
}
