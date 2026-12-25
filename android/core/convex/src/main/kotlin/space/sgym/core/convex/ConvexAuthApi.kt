package space.sgym.core.convex

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

/** Thrown when Convex rejects the credentials or refresh token. */
class AuthRejectedException(message: String) : Exception(message)

/**
 * Calls `auth:signIn` over Convex's HTTP API. These run before a session
 * exists, so they do not need (or disturb) the WebSocket client.
 */
@Singleton
class ConvexAuthApi @Inject constructor(
    private val config: ConvexConfig,
    private val json: Json,
) {
    suspend fun signInWithPassword(request: PasswordSignIn): AuthSession = signIn(
        fallbackError = if (request.isSignUp) SIGN_UP_FAILED else SIGN_IN_FAILED,
        args = buildJsonObject {
            put("provider", "password")
            putJsonObject("params") {
                put("flow", if (request.isSignUp) "signUp" else "signIn")
                put("email", request.email.trim().lowercase())
                put("password", request.password)
                request.name?.let { put("name", it.trim()) }
            }
        },
    )

    /**
     * Signs in with a Google ID token from Credential Manager. The backend's
     * `google-id-token` provider verifies it and links the same "google" account
     * that web and iOS create through the redirect flow.
     */
    suspend fun signInWithGoogleIdToken(idToken: String): AuthSession = signIn(
        fallbackError = GOOGLE_SIGN_IN_FAILED,
        args = buildJsonObject {
            put("provider", "google-id-token")
            putJsonObject("params") { put("idToken", idToken) }
        },
    )

    suspend fun refresh(refreshToken: String): AuthSession {
        val value = action(
            "auth:signIn",
            buildJsonObject { put("refreshToken", refreshToken) },
            "Couldn't renew your session.",
            renewing = true,
        )
        return decodeRenewedSession(json, value)
    }

    /**
     * Starts an OAuth redirect flow for [provider] (e.g. "apple" or "google").
     * Returns the web authorization URL to open and the PKCE verifier to keep.
     */
    suspend fun startOAuth(provider: String, redirectTo: String = "sgymapp://auth"): OAuthStart {
        val value = action(
            path = "auth:signIn",
            args = buildJsonObject {
                put("provider", provider)
                putJsonObject("params") { put("redirectTo", redirectTo) }
            },
            fallbackError = "Couldn't start $provider sign-in.",
        )
        val response = json.decodeFromJsonElement(SignInResponse.serializer(), value)
        val redirect = response.redirect ?: throw AuthRejectedException("Did not receive a redirect URL from Convex.")
        val verifier = response.verifier ?: throw AuthRejectedException("Did not receive an OAuth verifier from Convex.")
        return OAuthStart(redirect, verifier)
    }

    /**
     * Completes OAuth sign-in after the browser redirects back to `sgymapp://auth?code=...`.
     */
    suspend fun finishOAuth(provider: String, code: String, verifier: String): AuthSession = signIn(
        fallbackError = "Couldn't complete $provider sign-in.",
        args = buildJsonObject {
            put("provider", provider)
            putJsonObject("params") { put("code", code) }
            put("verifier", verifier)
        },
    )

    private suspend fun signIn(fallbackError: String, args: JsonObject): AuthSession {
        val value = action("auth:signIn", args, fallbackError)
        val response = json.decodeFromJsonElement(SignInResponse.serializer(), value)
        return response.tokens ?: throw AuthRejectedException("Sign in did not return a session.")
    }

    /** POST /api/action. Network failures surface as [IOException]. */
    private suspend fun action(
        path: String,
        args: JsonObject,
        fallbackError: String,
        renewing: Boolean = false,
    ): JsonElement = withContext(Dispatchers.IO) {
        val connection = URL("${config.deploymentUrl}/api/action").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("Convex-Client", "sgym-android-1")
            val body = buildJsonObject {
                put("path", path)
                put("format", "json")
                put("args", args)
            }
            connection.outputStream.use { it.write(body.toString().toByteArray()) }

            val status = connection.responseCode
            val stream = if (status in 200..299 || status == 560) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            val envelope = runCatching { json.decodeFromString(Envelope.serializer(), text) }.getOrNull()
                ?: throw IOException("Unreadable response from Convex (HTTP $status).")

            if (status in 200..299 && envelope.status == "success" && envelope.value != null) return@withContext envelope.value
            if (renewing) throw IOException(fallbackError)
            throw AuthRejectedException(friendlyAuthError(envelope.errorMessage ?: envelope.message, fallbackError))
        } finally {
            connection.disconnect()
        }
    }

    @Serializable
    private data class Envelope(
        val status: String? = null,
        val value: JsonElement? = null,
        val errorMessage: String? = null,
        val message: String? = null,
    )

    @Serializable
    private data class SignInResponse(
        val tokens: AuthSession? = null,
        val redirect: String? = null,
        val verifier: String? = null,
    )
}

internal fun decodeRenewedSession(json: Json, value: JsonElement): AuthSession {
    val tokens = (value as? JsonObject)?.get("tokens")
        ?: throw IOException("Convex omitted the renewed session.")
    if (tokens == JsonNull) throw AuthRejectedException(SESSION_EXPIRED)
    return try {
        json.decodeFromJsonElement(AuthSession.serializer(), tokens)
    } catch (error: kotlinx.serialization.SerializationException) {
        throw IOException("Convex returned an unreadable session.", error)
    }
}

/** Result of [ConvexAuthApi.startOAuth]. */
data class OAuthStart(
    val redirect: String,
    val verifier: String,
)

/** Credentials staged for [ConvexAuthProvider.login]. */
sealed interface SignInRequest

data class OAuthSignIn(
    val provider: String,
    val code: String,
    val verifier: String,
) : SignInRequest {
    override fun toString() = "OAuthSignIn(provider=$provider, code=…)"
}

data class GoogleIdTokenSignIn(val idToken: String) : SignInRequest {
    override fun toString() = "GoogleIdTokenSignIn(idToken=…)"
}

data class PasswordSignIn(
    val email: String,
    val password: String,
    val isSignUp: Boolean = false,
    val name: String? = null,
) : SignInRequest

internal const val SIGN_IN_FAILED = "Couldn't sign in. Check your email and password."
internal const val SIGN_UP_FAILED = "Couldn't create the account. The email may already be in use."
internal const val GOOGLE_SIGN_IN_FAILED = "Couldn't sign in with Google. Try again or use your email and password."
internal const val SESSION_EXPIRED = "Your session expired. Please sign in again."

/**
 * Convex Auth reports failures as codes inside the error string. Production
 * deployments redact server errors to "Server Error", so [fallback] carries the
 * most likely cause for the call that failed.
 */
internal fun friendlyAuthError(raw: String?, fallback: String): String {
    val message = raw.orEmpty()
    return when {
        "InvalidAccountId" in message -> "No password account for this email. It may use Apple or Google sign-in."
        "InvalidSecret" in message -> "Wrong password. Try again."
        "TooManyFailedAttempts" in message -> "Too many attempts. Try again in a few minutes."
        else -> fallback
    }
}
