package space.sgym.feature.auth

import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.AuthStatus
import space.sgym.core.model.SignInMethod
import space.sgym.core.model.User

@OptIn(ExperimentalCoroutinesApi::class)
class SignInViewModelTest {
    @Before fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())
    @After fun tearDown() = Dispatchers.resetMain()

    private class FakeAuth(
        private val result: Result<Unit>,
        override val googleWebClientId: String? = null,
        var oAuthStartResult: Result<String> = Result.success("https://appleid.apple.com/auth/authorize?client_id=xyz"),
    ) : AuthRepository {
        var signInCalls = 0
        var lastEmail: String? = null
        var lastPassword: String? = null
        var googleTokens = mutableListOf<String>()
        var oAuthProviders = mutableListOf<String>()
        override suspend fun signInWithGoogle(idToken: String): Result<Unit> { googleTokens += idToken; return result }
        override val status: Flow<AuthStatus> = emptyFlow()
        override fun observeMe(): Flow<User?> = emptyFlow()
        override suspend fun restore() = Unit
        override suspend fun signIn(email: String, password: String): Result<Unit> {
            signInCalls++
            lastEmail = email
            lastPassword = password
            return result
        }
        override suspend fun signUp(name: String, email: String, password: String) = result
        override suspend fun startOAuth(provider: String): Result<String> { oAuthProviders += provider; return oAuthStartResult }
        override suspend fun handleOAuthCallback(uri: Uri): Result<Unit> = result
        override val oAuthError = MutableStateFlow<String?>(null)
        override fun clearOAuthError() { oAuthError.value = null }
        override val lastSignInMethod = MutableStateFlow<SignInMethod?>(null)
        override suspend fun signOut() = Unit
        override suspend fun deleteAccount() = Result.success(Unit)
    }

    @Test
    fun failedSignInShowsErrorAndClearsPassword() {
        val auth = FakeAuth(Result.failure(Exception("That email and password don't match.")))
        val vm = SignInViewModel(auth)
        vm.onEmailChange("a@b.co")
        vm.onPasswordChange("wrong")
        vm.submit()

        assertEquals(1, auth.signInCalls)
        assertEquals("That email and password don't match.", vm.state.error)
        assertEquals("", vm.state.password)
        assertFalse(vm.state.isSubmitting)
    }

    @Test
    fun signUpNeedsNameAndLongPassword() {
        val vm = SignInViewModel(FakeAuth(Result.success(Unit)))
        vm.toggleMode()
        vm.onEmailChange("a@b.co")
        vm.onPasswordChange("short")
        assertFalse(vm.state.canSubmit)
    }

    @Test
    fun googleAvailableWithoutClientId() {
        val vm = SignInViewModel(FakeAuth(Result.success(Unit)))
        assertTrue(vm.state.isGoogleAvailable)
        assertNull(vm.googleWebClientId)
    }

    @Test
    fun googleTokenSignsIn() {
        val auth = FakeAuth(Result.success(Unit), googleWebClientId = "web-client")
        val vm = SignInViewModel(auth)
        assertTrue(vm.state.isGoogleAvailable)
        assertTrue(vm.onGoogleStarted())
        assertTrue(vm.state.isGoogleSubmitting)
        assertFalse(vm.state.canSubmit)
        // A second tap while the picker is open does nothing.
        assertFalse(vm.onGoogleStarted())

        vm.onGoogleResult(GoogleCredentialResult.Token("id-token"))
        assertEquals(listOf("id-token"), auth.googleTokens)
        assertFalse(vm.state.isGoogleSubmitting)
        assertNull(vm.state.error)
    }

    @Test
    fun googleCancelAndFailure() {
        val auth = FakeAuth(Result.failure(Exception("Couldn't sign in with Google.")), googleWebClientId = "web-client")
        val vm = SignInViewModel(auth)

        vm.onGoogleStarted()
        vm.onGoogleResult(GoogleCredentialResult.Cancelled)
        assertFalse(vm.state.isGoogleSubmitting)
        assertNull(vm.state.error)

        vm.onGoogleStarted()
        vm.onGoogleResult(GoogleCredentialResult.Failed("No Google account is available on this device."))
        assertEquals("No Google account is available on this device.", vm.state.error)

        vm.onGoogleStarted()
        vm.onGoogleResult(GoogleCredentialResult.Token("id-token"))
        assertEquals("Couldn't sign in with Google.", vm.state.error)
        assertFalse(vm.state.isGoogleSubmitting)
    }

    @Test
    fun appleSignInStartsOAuthFlow() {
        val auth = FakeAuth(Result.success(Unit))
        val vm = SignInViewModel(auth)
        var launchedUrl: String? = null

        vm.startAppleSignIn { launchedUrl = it }

        assertEquals(listOf("apple"), auth.oAuthProviders)
        assertEquals("https://appleid.apple.com/auth/authorize?client_id=xyz", launchedUrl)
        assertTrue(vm.state.isAppleSubmitting)
    }

    @Test
    fun googleOAuthStartsFlow() {
        val auth = FakeAuth(Result.success(Unit))
        val vm = SignInViewModel(auth)
        var launchedUrl: String? = null

        vm.startGoogleOAuth { launchedUrl = it }

        assertEquals(listOf("google"), auth.oAuthProviders)
        assertEquals("https://appleid.apple.com/auth/authorize?client_id=xyz", launchedUrl)
        assertTrue(vm.state.isGoogleSubmitting)
    }

    @Test
    fun oAuthErrorEmitsToState() {
        val auth = FakeAuth(Result.success(Unit))
        val vm = SignInViewModel(auth)
        vm.startAppleSignIn { }

        assertTrue(vm.state.isAppleSubmitting)
        auth.oAuthError.value = "Sign-in was cancelled."

        assertEquals("Sign-in was cancelled.", vm.state.error)
        assertFalse(vm.state.isAppleSubmitting)
    }

    @Test
    fun signInAsGuestCallsAuthWithGuestCredentials() {
        val auth = FakeAuth(Result.success(Unit))
        val vm = SignInViewModel(auth)
        vm.signInAsGuest()

        assertEquals(1, auth.signInCalls)
        assertEquals("test@gmail.com", auth.lastEmail)
        assertEquals("t", auth.lastPassword)
    }

    @Test
    fun lastSignInMethodShowsOnTheWelcomeStateAndFollowsChanges() {
        val auth = FakeAuth(Result.success(Unit))
        val vm = SignInViewModel(auth)
        assertNull(vm.state.lastSignIn)

        auth.lastSignInMethod.value = SignInMethod.GOOGLE
        assertEquals(SignInMethod.GOOGLE, vm.state.lastSignIn)

        auth.lastSignInMethod.value = SignInMethod.EMAIL
        assertEquals(SignInMethod.EMAIL, vm.state.lastSignIn)
        // Typing in the form must not drop the badge.
        vm.onEmailChange("a@b.co")
        assertEquals(SignInMethod.EMAIL, vm.state.lastSignIn)
    }

    @Test
    fun lastSignInMethodIsAlreadyKnownWhenTheScreenOpens() {
        val auth = FakeAuth(Result.success(Unit)).apply { lastSignInMethod.value = SignInMethod.APPLE }
        assertEquals(SignInMethod.APPLE, SignInViewModel(auth).state.lastSignIn)
    }
}
