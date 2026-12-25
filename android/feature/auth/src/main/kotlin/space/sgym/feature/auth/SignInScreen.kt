package space.sgym.feature.auth

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.SGymTheme

@Composable
fun SignInScreen(onPrivacy: () -> Unit, viewModel: SignInViewModel = hiltViewModel()) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var showingForm by rememberSaveable { mutableStateOf(false) }
    val state = viewModel.state
    fun showWelcome() {
        viewModel.clearError()
        showingForm = false
    }
    fun openForm(signUp: Boolean) {
        viewModel.selectMode(signUp)
        showingForm = true
    }
    val launchOAuth: (String) -> Unit = { url ->
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    BackHandler(enabled = showingForm) {
        if (!state.isBusy) showWelcome()
    }
    if (showingForm) {
        SignInContent(
            state = state,
            onNameChange = viewModel::onNameChange,
            onEmailChange = viewModel::onEmailChange,
            onPasswordChange = viewModel::onPasswordChange,
            onSubmit = viewModel::submit,
            onToggleMode = viewModel::toggleMode,
            onBack = ::showWelcome,
            onPrivacy = onPrivacy,
        )
    } else {
        WelcomeScreen(
            state = state,
            onApple = { viewModel.startAppleSignIn(launchOAuth) },
            onGoogle = {
                val clientId = viewModel.googleWebClientId
                if (clientId == null) {
                    viewModel.startGoogleOAuth(launchOAuth)
                } else if (viewModel.onGoogleStarted()) {
                    scope.launch {
                        // If the screen goes away mid-picker, still clear the spinner.
                        var result: GoogleCredentialResult = GoogleCredentialResult.Cancelled
                        try {
                            result = requestGoogleIdToken(context, clientId)
                        } finally {
                            if (result is GoogleCredentialResult.Failed) {
                                viewModel.onGoogleResult(GoogleCredentialResult.Cancelled)
                                viewModel.startGoogleOAuth(launchOAuth)
                            } else {
                                viewModel.onGoogleResult(result)
                            }
                        }
                    }
                }
            },
            onEmail = { openForm(signUp = true) },
            onLogIn = { openForm(signUp = false) },
            onGuest = viewModel::signInAsGuest,
            onPrivacy = onPrivacy,
        )
    }
}

@Composable
internal fun SignInContent(
    state: SignInUiState,
    onNameChange: (String) -> Unit,
    onEmailChange: (String) -> Unit,
    onPasswordChange: (String) -> Unit,
    onSubmit: () -> Unit,
    onToggleMode: () -> Unit,
    onBack: () -> Unit,
    onPrivacy: () -> Unit,
) {
    Surface(Modifier.fillMaxSize()) {
        Column(
            modifier = Modifier
                .safeDrawingPadding()
                .imePadding()
                .verticalScroll(rememberScrollState())
                // Animate height changes (sign-up toggle, error text) instead of jumping.
                .animateContentSize()
                .padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            TextButton(onClick = onBack, enabled = !state.isBusy, modifier = Modifier.align(Alignment.Start)) {
                Text("Back")
            }
            Text(
                text = if (state.isSignUp) "Create your account" else "Sign in to SGym",
                style = MaterialTheme.typography.headlineMedium,
                modifier = Modifier.padding(bottom = 12.dp),
            )
            val fieldModifier = Modifier.widthIn(max = 480.dp).fillMaxWidth()
            AnimatedVisibility(visible = state.isSignUp, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
                OutlinedTextField(
                    value = state.name,
                    onValueChange = onNameChange,
                    label = { Text("Display name") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next),
                    modifier = fieldModifier.semantics { contentType = ContentType.PersonFullName },
                )
            }
            OutlinedTextField(
                value = state.email,
                onValueChange = onEmailChange,
                label = { Text("Email") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next),
                modifier = fieldModifier
                    .testTag("email")
                    .semantics { contentType = ContentType.EmailAddress + ContentType.Username },
            )
            OutlinedTextField(
                value = state.password,
                onValueChange = onPasswordChange,
                label = { Text("Password") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                supportingText = if (state.isSignUp) {
                    { Text("At least ${SignInUiState.MIN_PASSWORD} characters") }
                } else {
                    null
                },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { onSubmit() }),
                modifier = fieldModifier
                    .testTag("password")
                    .semantics {
                        contentType = if (state.isSignUp) ContentType.NewPassword else ContentType.Password
                    },
            )
            state.error?.let {
                Text(it, color = MaterialTheme.colorScheme.error, modifier = fieldModifier)
            }
            Button(onClick = onSubmit, enabled = state.canSubmit, modifier = fieldModifier.testTag("submit")) {
                if (state.isSubmitting) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                } else {
                    Text(if (state.isSignUp) "Create account" else "Sign in")
                }
            }
            TextButton(onClick = onToggleMode, enabled = !state.isBusy) {
                Text(if (state.isSignUp) "I already have an account" else "Create an account")
            }
            if (state.isSignUp) {
                TextButton(onClick = onPrivacy) { Text("Data & Privacy Policy") }
            }
        }
    }
}

@Preview
@Composable
private fun SignInPreview() = SGymTheme {
    SignInContent(SignInUiState(email = "you@example.com", isGoogleAvailable = true, isAppleAvailable = true), {}, {}, {}, {}, {}, {}, {})
}
