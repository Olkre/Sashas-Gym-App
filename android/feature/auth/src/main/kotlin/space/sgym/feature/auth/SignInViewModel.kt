package space.sgym.feature.auth

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.launch
import space.sgym.core.data.AuthRepository
import space.sgym.core.model.SignInMethod

data class SignInUiState(
    val isSignUp: Boolean = false,
    val name: String = "",
    val email: String = "",
    val password: String = "",
    val isSubmitting: Boolean = false,
    val isGoogleSubmitting: Boolean = false,
    val isAppleSubmitting: Boolean = false,
    val isGoogleAvailable: Boolean = true,
    val isAppleAvailable: Boolean = true,
    val error: String? = null,
    /** The option this device signed in with last, for the "Last used" badge. */
    val lastSignIn: SignInMethod? = null,
) {
    val isBusy: Boolean get() = isSubmitting || isGoogleSubmitting || isAppleSubmitting

    val canSubmit: Boolean
        get() = !isBusy && email.contains('@') && password.isNotEmpty() &&
            (!isSignUp || (name.isNotBlank() && password.length >= MIN_PASSWORD))

    companion object {
        const val MIN_PASSWORD = 8
    }
}

@HiltViewModel
class SignInViewModel @Inject constructor(
    private val auth: AuthRepository,
    private val savedState: SavedStateHandle = SavedStateHandle(),
) : ViewModel() {

    // Text fields need synchronous state updates, so this uses Compose state
    // rather than a StateFlow (avoids cursor jumps while typing).
    var state by mutableStateOf(SignInUiState(isSignUp = savedState["signUp"] ?: false))
        private set

    init {
        viewModelScope.launch {
            auth.lastSignInMethod.collect { state = state.copy(lastSignIn = it) }
        }
        viewModelScope.launch {
            auth.oAuthError.collect { err ->
                if (err != null) {
                    state = state.copy(
                        error = err,
                        isAppleSubmitting = false,
                        isGoogleSubmitting = false,
                    )
                }
            }
        }
    }

    /** Web client ID to request Google ID tokens for; null if using web OAuth fallback. */
    val googleWebClientId: String? get() = auth.googleWebClientId

    fun onNameChange(value: String) { state = state.copy(name = value, error = null) }
    fun onEmailChange(value: String) { state = state.copy(email = value, error = null) }
    fun onPasswordChange(value: String) { state = state.copy(password = value, error = null) }
    fun selectMode(signUp: Boolean) {
        savedState["signUp"] = signUp
        state = state.copy(isSignUp = signUp, error = null)
    }
    fun toggleMode() = selectMode(!state.isSignUp)
    fun clearError() { state = state.copy(error = null) }

    fun submit() {
        val current = state
        if (!current.canSubmit) return
        state = current.copy(isSubmitting = true, error = null)
        viewModelScope.launch {
            val result = if (current.isSignUp) {
                auth.signUp(current.name, current.email, current.password)
            } else {
                auth.signIn(current.email, current.password)
            }
            // On success the app leaves this screen via AuthStatus.SignedIn.
            state = state.copy(
                isSubmitting = false,
                password = if (result.isSuccess) state.password else "",
                error = result.exceptionOrNull()?.let { it.message ?: "Sign in failed." },
            )
        }
    }

    /** Starts the Apple OAuth flow via Convex. */
    fun startAppleSignIn(onLaunchUrl: (String) -> Unit) {
        if (state.isBusy) return
        state = state.copy(isAppleSubmitting = true, error = null)
        auth.clearOAuthError()
        viewModelScope.launch {
            val result = auth.startOAuth("apple")
            result.onSuccess { url ->
                onLaunchUrl(url)
            }.onFailure { err ->
                state = state.copy(
                    isAppleSubmitting = false,
                    error = err.message ?: "Couldn't start Apple sign-in.",
                )
            }
        }
    }

    /** Starts the Google OAuth flow via Convex. */
    fun startGoogleOAuth(onLaunchUrl: (String) -> Unit) {
        if (state.isBusy) return
        state = state.copy(isGoogleSubmitting = true, error = null)
        auth.clearOAuthError()
        viewModelScope.launch {
            val result = auth.startOAuth("google")
            result.onSuccess { url ->
                onLaunchUrl(url)
            }.onFailure { err ->
                state = state.copy(
                    isGoogleSubmitting = false,
                    error = err.message ?: "Couldn't start Google sign-in.",
                )
            }
        }
    }

    /** Call before showing the Google account picker. Returns false if busy. */
    fun onGoogleStarted(): Boolean {
        if (state.isBusy) return false
        state = state.copy(isGoogleSubmitting = true, error = null)
        return true
    }

    /** Fast Gym guest account for testing and review without personal credentials. */
    fun signInAsGuest() {
        if (state.isBusy) return
        state = state.copy(isSubmitting = true, error = null)
        viewModelScope.launch {
            val result = auth.signIn("test@gmail.com", "t")
            state = state.copy(
                isSubmitting = false,
                error = result.exceptionOrNull()?.let { it.message ?: "Couldn't sign in as guest." },
            )
        }
    }

    internal fun onGoogleResult(result: GoogleCredentialResult) {
        when (result) {
            GoogleCredentialResult.Cancelled -> state = state.copy(isGoogleSubmitting = false)
            is GoogleCredentialResult.Failed -> state = state.copy(isGoogleSubmitting = false, error = result.message)
            is GoogleCredentialResult.Token -> viewModelScope.launch {
                val signIn = auth.signInWithGoogle(result.idToken)
                // On success the app leaves this screen via AuthStatus.SignedIn.
                state = state.copy(
                    isGoogleSubmitting = false,
                    error = signIn.exceptionOrNull()?.let { it.message ?: "Couldn't sign in with Google." },
                )
            }
        }
    }
}
