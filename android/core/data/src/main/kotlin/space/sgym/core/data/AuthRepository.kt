package space.sgym.core.data

import android.net.Uri
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import space.sgym.core.model.SignInMethod
import space.sgym.core.model.User

sealed interface AuthStatus {
    data object Loading : AuthStatus
    data object SignedOut : AuthStatus
    data object SignedIn : AuthStatus
}

interface AuthRepository {
    val status: Flow<AuthStatus>

    /** Profile of the signed-in user, live from `users:me`. */
    fun observeMe(): Flow<User?>

    /** Restores the saved session, if any. Call once at startup. */
    suspend fun restore()

    suspend fun signIn(email: String, password: String): Result<Unit>
    suspend fun signUp(name: String, email: String, password: String): Result<Unit>

    /**
     * Google OAuth web client ID to request ID tokens for (Credential Manager's
     * `serverClientId`), or null when this build has no Google sign-in.
     */
    val googleWebClientId: String? get() = null

    /** Signs in (or signs up) with a Google ID token from Credential Manager. */
    suspend fun signInWithGoogle(idToken: String): Result<Unit> =
        Result.failure(UnsupportedOperationException("Google sign-in is not available."))

    /**
     * Starts an OAuth redirect flow for [provider] ("apple" or "google"),
     * returning the authorization URL to open in a browser or Custom Tab.
     */
    suspend fun startOAuth(provider: String): Result<String> =
        Result.failure(UnsupportedOperationException("OAuth is not available."))

    /**
     * Handles the OAuth deep link redirect (e.g. `sgymapp://auth?code=...`).
     */
    suspend fun handleOAuthCallback(uri: Uri): Result<Unit> =
        Result.failure(UnsupportedOperationException("OAuth is not available."))

    /** Current OAuth error message if any, observable by the UI. */
    val oAuthError: StateFlow<String?> get() = MutableStateFlow(null)

    fun clearOAuthError() {}

    /** The option this device signed in with last, kept after sign-out for the "Last used" badge. */
    val lastSignInMethod: StateFlow<SignInMethod?> get() = MutableStateFlow(null)

    /**
     * Renews the saved session now when its access token is close to expiry or the
     * client lost it, retrying transient failures with backoff. Signs out cleanly only
     * when the server refuses the refresh token. Cheap when the session is fresh.
     */
    suspend fun renewSessionIfDue() {}

    /** Suspends while signed in, renewing the session ahead of expiry. Cancel it on sign-out. */
    suspend fun keepSessionFresh() { awaitCancellation() }

    /** Restore authentication before background work, if a saved session exists. */
    suspend fun ensureSignedIn(): Boolean = false

    suspend fun signOut()

    /** Permanently deletes the account and its data on the server, then signs out. */
    suspend fun deleteAccount(): Result<Unit>
}
