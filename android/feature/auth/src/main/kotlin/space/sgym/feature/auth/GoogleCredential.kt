package space.sgym.feature.auth

import android.content.Context
import android.util.Log
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import com.google.android.libraries.identity.googleid.GoogleIdTokenParsingException

internal sealed interface GoogleCredentialResult {
    data class Token(val idToken: String) : GoogleCredentialResult {
        override fun toString() = "Token(idToken=…)"
    }
    data object Cancelled : GoogleCredentialResult
    data class Failed(val message: String) : GoogleCredentialResult
}

/**
 * Shows the "Sign in with Google" account picker and returns a Google ID token
 * issued for [webClientId] (the backend's `AUTH_GOOGLE_ID`).
 *
 * [activityContext] must be an Activity context so the picker can be shown.
 */
internal suspend fun requestGoogleIdToken(
    activityContext: Context,
    webClientId: String,
): GoogleCredentialResult {
    val request = GetCredentialRequest.Builder()
        .addCredentialOption(GetSignInWithGoogleOption.Builder(serverClientId = webClientId).build())
        .build()
    return try {
        val credential = CredentialManager.create(activityContext)
            .getCredential(activityContext, request)
            .credential
        if (credential is CustomCredential &&
            credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
        ) {
            GoogleCredentialResult.Token(GoogleIdTokenCredential.createFrom(credential.data).idToken)
        } else {
            GoogleCredentialResult.Failed(GOOGLE_PICKER_FAILED)
        }
    } catch (_: GetCredentialCancellationException) {
        GoogleCredentialResult.Cancelled
    } catch (_: NoCredentialException) {
        GoogleCredentialResult.Failed("No Google account is available on this device.")
    } catch (e: GetCredentialException) {
        Log.w(TAG, "Google credential request failed: ${e.type}", e)
        GoogleCredentialResult.Failed(GOOGLE_PICKER_FAILED)
    } catch (e: GoogleIdTokenParsingException) {
        Log.w(TAG, "Unreadable Google ID token credential", e)
        GoogleCredentialResult.Failed(GOOGLE_PICKER_FAILED)
    }
}

private const val TAG = "GoogleSignIn"
private const val GOOGLE_PICKER_FAILED = "Couldn't sign in with Google. Try again or use your email and password."
