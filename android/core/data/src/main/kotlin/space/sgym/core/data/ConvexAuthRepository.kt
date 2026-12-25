package space.sgym.core.data

import android.content.Context
import android.net.Uri
import dagger.hilt.android.qualifiers.ApplicationContext
import dev.convex.android.AuthState
import dev.convex.android.ConvexClientWithAuth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.job
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import space.sgym.core.convex.AuthSession
import space.sgym.core.convex.ConvexAuthApi
import space.sgym.core.convex.ConvexAuthProvider
import space.sgym.core.convex.ConvexConfig
import space.sgym.core.convex.GoogleIdTokenSignIn
import space.sgym.core.convex.OAuthSignIn
import space.sgym.core.convex.PasswordSignIn
import space.sgym.core.convex.SignInRequest
import space.sgym.core.convex.TokenStore
import space.sgym.core.data.wire.UserDto
import space.sgym.core.model.AuthRefresh
import space.sgym.core.model.SessionAction
import space.sgym.core.model.SignInMethod
import space.sgym.core.model.User
import space.sgym.core.model.action
import space.sgym.core.model.refreshWithRetry

@Singleton
internal class ConvexAuthRepository @Inject constructor(
    @ApplicationContext private val context: Context,
    private val client: ConvexClientWithAuth<AuthSession>,
    private val authProvider: ConvexAuthProvider,
    private val homeCache: HomeReadCache,
    private val sessionStore: TokenStore,
    private val api: ConvexAuthApi,
    config: ConvexConfig,
    private val analytics: AnalyticsTracker = NoOpAnalyticsTracker,
) : AuthRepository {

    override val googleWebClientId: String? = config.googleWebClientId

    private data class PendingOAuth(val provider: String, val verifier: String)
    private var pendingOAuth: PendingOAuth? = null
    private val _oAuthError = MutableStateFlow<String?>(null)
    override val oAuthError: StateFlow<String?> = _oAuthError.asStateFlow()

    override fun clearOAuthError() {
        _oAuthError.value = null
    }

    private val lastSignInPreferences by lazy { context.getSharedPreferences(LAST_SIGN_IN_PREFERENCES, Context.MODE_PRIVATE) }
    private val _lastSignInMethod by lazy {
        MutableStateFlow(SignInMethod.fromId(lastSignInPreferences.getString(KEY_LAST_SIGN_IN, null)))
    }
    override val lastSignInMethod: StateFlow<SignInMethod?> get() = _lastSignInMethod.asStateFlow()

    private val renewMutex = Mutex()
    private val restoring = MutableStateFlow(true)
    private var restoreJob: Job? = null

    override val status: Flow<AuthStatus> =
        combine(restoring, client.authState, homeCache.offlineAccount) { isRestoring, state, offlineAccount ->
            when {
                state is AuthState.Authenticated || offlineAccount != null -> AuthStatus.SignedIn
                isRestoring -> AuthStatus.Loading
                else -> AuthStatus.SignedOut
            }
        }

    @OptIn(ExperimentalCoroutinesApi::class)
    override fun observeMe(): Flow<User?> = status.flatMapLatest { status ->
        if (status != AuthStatus.SignedIn) flowOf(null)
        else homeCache.observe<UserDto?>("users:me").map { it.getOrNull()?.toModel() }
    }

    override suspend fun restore() = coroutineScope {
        restoreJob = coroutineContext.job
        try {
            val connectivity = context.getSystemService(android.net.ConnectivityManager::class.java)
            if (connectivity?.let { it.activeNetwork == null } == true) {
                homeCache.offlineAccount.value = sessionStore.load()?.let { accountFromToken(it.token) }
            }
            client.loginFromCache()
            Unit
        } finally {
            restoreJob = null
            homeCache.offlineAccount.value = null
            restoring.value = false
        }
    }

    override suspend fun signIn(email: String, password: String): Result<Unit> =
        login(PasswordSignIn(email = email, password = password))

    override suspend fun signUp(name: String, email: String, password: String): Result<Unit> =
        login(PasswordSignIn(email = email, password = password, isSignUp = true, name = name))

    override suspend fun signInWithGoogle(idToken: String): Result<Unit> =
        login(GoogleIdTokenSignIn(idToken))

    override suspend fun startOAuth(provider: String): Result<String> = runCatching {
        _oAuthError.value = null
        val start = api.startOAuth(provider, redirectTo = "sgymapp://auth")
        pendingOAuth = PendingOAuth(provider, start.verifier)
        start.redirect
    }.recoverCatching {
        val message = it.userMessage("Couldn't start $provider sign-in.")
        _oAuthError.value = message
        throw IllegalStateException(message, it)
    }

    override suspend fun handleOAuthCallback(uri: Uri): Result<Unit> {
        if (uri.scheme != "sgymapp" || uri.host != "auth") return Result.success(Unit)

        val errorParam = uri.getQueryParameter("error") ?: uri.getQueryParameter("error_description")
        if (!errorParam.isNullOrBlank()) {
            pendingOAuth = null
            val message = "Sign-in was cancelled or failed ($errorParam)."
            _oAuthError.value = message
            return Result.failure(IllegalStateException(message))
        }

        val code = uri.getQueryParameter("code")
        if (code.isNullOrBlank()) {
            pendingOAuth = null
            val message = "Sign-in callback did not include an authorization code."
            _oAuthError.value = message
            return Result.failure(IllegalStateException(message))
        }

        val pending = pendingOAuth
        pendingOAuth = null
        if (pending == null) {
            val message = "No sign-in was in progress."
            _oAuthError.value = message
            return Result.failure(IllegalStateException(message))
        }

        _oAuthError.value = null
        val result = login(OAuthSignIn(pending.provider, code, pending.verifier))
        result.onFailure {
            _oAuthError.value = it.userMessage("Could not complete ${pending.provider} sign-in.")
        }
        return result
    }

    override suspend fun renewSessionIfDue() {
        // One round at a time: callers that queue behind a round find the session fresh and return.
        renewMutex.withLock {
            val saved = sessionStore.load() ?: return
            if (restoring.value || homeCache.offlineAccount.value != null) return
            if (client.authState.value !is AuthState.Authenticated) return
            val expiring = AuthRefresh.isExpiringWithin(saved.token, AuthRefresh.PROACTIVE_WINDOW_MS, System.currentTimeMillis())
            if (!expiring) return
            val account = homeCache.activeAccount()
            // The provider clears the saved session only when the server refused the refresh
            // token. A saved session that survives a failure means the failure was transient.
            val outcome = refreshWithRetry(isRefused = { sessionStore.load() == null }) {
                authProvider.renewSession(saved.token)
            }
            if (outcome.action() == SessionAction.SignOut) endSessionAfterRefusal(account)
        }
    }

    override suspend fun keepSessionFresh() {
        while (true) {
            val saved = sessionStore.load() ?: return
            delay(AuthRefresh.loopDelayMs(saved.token, System.currentTimeMillis()))
            renewSessionIfDue()
        }
    }

    /** The server refused the refresh token: clear what this device kept for the account. */
    private suspend fun endSessionAfterRefusal(account: String?) {
        client.logout(context)
        homeCache.clearAccount(account)
        analytics.reset()
    }

    override suspend fun signOut() = renewMutex.withLock {
        val account = homeCache.activeAccount()
        if (homeCache.offlineAccount.value != null && client.authState.value !is AuthState.Authenticated) {
            restoreJob?.cancel()
            homeCache.offlineAccount.value = null
            authProvider.logout(context)
        } else {
            // Revoke the session server-side first; the local sign-out happens regardless.
            runCatching { client.action<kotlinx.serialization.json.JsonElement?>("auth:signOut") }
            client.logout(context)
        }
        homeCache.clearAccount(account)
        analytics.reset()
    }

    override suspend fun deleteAccount(): Result<Unit> = renewMutex.withLock {
        runCatching {
            val account = homeCache.activeAccount()
            client.mutation<kotlinx.serialization.json.JsonElement?>("users:deleteAccountAndRelatedData")
            client.logout(context)
            homeCache.clearAccount(account)
            analytics.reset()
            Unit
        }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't delete your account."), it) }
    }

    /** For background work: makes sure the client has a session after a cold start. */
    override suspend fun ensureSignedIn(): Boolean {
        if (client.authState.value is AuthState.Authenticated) return true
        return client.loginFromCache().isSuccess
    }

    private suspend fun login(request: SignInRequest): Result<Unit> = renewMutex.withLock {
        authProvider.stage(request)
        val method = when (request) {
            is PasswordSignIn -> when {
                request.isSignUp -> "signup"
                request.email.equals("test@gmail.com", ignoreCase = true) -> "guest"
                else -> "email"
            }
            is GoogleIdTokenSignIn -> "google"
            is OAuthSignIn -> request.provider
        }
        client.login(context).onSuccess {
            analytics.markPendingSignIn(method)
            rememberSignIn(SignInMethod.fromSignInName(method))
        }.map { }
    }

    /** The guest account has no button of its own, so it leaves the badge as it was. */
    private fun rememberSignIn(method: SignInMethod?) {
        val remembered = method ?: return
        lastSignInPreferences.edit().putString(KEY_LAST_SIGN_IN, remembered.id).apply()
        _lastSignInMethod.value = remembered
    }

    private companion object {
        const val LAST_SIGN_IN_PREFERENCES = "sgym_last_sign_in"
        const val KEY_LAST_SIGN_IN = "method"
    }
}
