package space.sgym.feature.auth

import android.animation.ValueAnimator
import android.content.Context
import android.view.accessibility.AccessibilityManager
import androidx.annotation.DrawableRes
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.SignInMethod

private data class Slide(val title: String, val description: String, @DrawableRes val icon: Int)

private val slides = listOf(
    Slide("Hundreds of exercises", "Browse exercises with descriptions and see which muscles they work.", DesignR.drawable.exercise_icon_benchpress),
    Slide("Log a set in a swipe", "Slide the rulers to enter your weight and reps.", DesignR.drawable.exercise_icon_barbell),
    Slide("A coach that knows your training", "Ask what to train next and get suggestions based on your workout history.", DesignR.drawable.ic_chat_bubble_outline),
    Slide("Train together", "Start a session with a friend and log your sets side by side, live.", DesignR.drawable.ic_training_deadlift),
    Slide("Build a streak", "Keep track of the weeks you train.", DesignR.drawable.ic_training_flame),
    Slide("See every muscle you hit", "Your muscle map shows what you trained this week.", DesignR.drawable.ic_training_flag),
    Slide("PRs and 1RM, automatically", "See your personal records and estimated one-rep max as you train.", DesignR.drawable.ic_trophy),
)

@Composable
internal fun WelcomeScreen(
    state: SignInUiState,
    onApple: () -> Unit,
    onGoogle: () -> Unit,
    onEmail: () -> Unit,
    onLogIn: () -> Unit,
    onGuest: () -> Unit,
    onPrivacy: () -> Unit,
) {
    val pager = rememberPagerState { slides.size }
    val dragging by pager.interactionSource.collectIsDraggedAsState()
    var manual by rememberSaveable { mutableStateOf(false) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val accessibility = LocalContext.current.getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
    LaunchedEffect(dragging) { if (dragging) manual = true }
    LaunchedEffect(lifecycle, manual, dragging, state.isBusy, state.error) {
        if (!manual && !dragging && !state.isBusy && state.error == null) {
            lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                while (true) {
                    delay(5_000)
                    if (!accessibility.isEnabled && ValueAnimator.areAnimatorsEnabled()) {
                        pager.animateScrollToPage((pager.currentPage + 1) % slides.size)
                    }
                }
            }
        }
    }

    Surface(Modifier.fillMaxSize()) {
        Column(
            Modifier.safeDrawingPadding().verticalScroll(rememberScrollState()).padding(vertical = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text("SGym", style = MaterialTheme.typography.titleLarge)
            HorizontalPager(
                state = pager,
                // Fit the tallest slide at the current font scale so buttons stay put.
                beyondViewportPageCount = slides.lastIndex,
                modifier = Modifier.fillMaxWidth().testTag("welcome_carousel"),
                verticalAlignment = Alignment.Top,
            ) { index ->
                val slide = slides[index]
                Column(
                    Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 12.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Icon(
                        painterResource(slide.icon),
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(104.dp),
                    )
                    Text(
                        slide.title,
                        style = MaterialTheme.typography.headlineMedium,
                        textAlign = TextAlign.Center,
                        modifier = Modifier.semantics { heading() },
                    )
                    Text(
                        slide.description,
                        style = MaterialTheme.typography.bodyLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        textAlign = TextAlign.Center,
                    )
                }
            }
            Row(
                Modifier.semantics { stateDescription = "Page ${pager.currentPage + 1} of ${slides.size}" },
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                repeat(slides.size) { index ->
                    Surface(
                        modifier = Modifier.size(7.dp),
                        shape = MaterialTheme.shapes.extraSmall,
                        color = if (index == pager.currentPage) MaterialTheme.colorScheme.primary
                        else MaterialTheme.colorScheme.outlineVariant,
                    ) {}
                }
            }
            Column(
                Modifier.widthIn(max = 480.dp).fillMaxWidth().padding(horizontal = 24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                state.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                if (state.isGoogleAvailable) {
                    ProviderButton("Continue with Google", DesignR.drawable.ic_google, Color.Unspecified, state.isGoogleSubmitting, !state.isBusy, onGoogle, "google", SignInMethod.GOOGLE, lastUsed = state.lastSignIn == SignInMethod.GOOGLE)
                }
                if (state.isAppleAvailable) {
                    ProviderButton("Continue with Apple", DesignR.drawable.ic_apple, MaterialTheme.colorScheme.onSurface, state.isAppleSubmitting, !state.isBusy, onApple, "apple", SignInMethod.APPLE, lastUsed = state.lastSignIn == SignInMethod.APPLE)
                }
                Button(onClick = onEmail, enabled = !state.isBusy, modifier = Modifier.fillMaxWidth()) {
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        Text("Continue with email")
                        if (state.lastSignIn == SignInMethod.EMAIL) {
                            LastUsedBadge(SignInMethod.EMAIL, Modifier.align(Alignment.CenterEnd))
                        }
                    }
                }
                TextButton(onClick = onLogIn, enabled = !state.isBusy) { Text("Log in") }
                TextButton(onClick = onGuest, enabled = !state.isBusy, modifier = Modifier.testTag("guest_signin")) {
                    if (state.isSubmitting) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    else Text("Try as guest")
                }
                TextButton(onClick = onPrivacy) { Text("Privacy") }
            }
        }
    }
}

@Composable
private fun ProviderButton(
    label: String,
    @DrawableRes icon: Int,
    tint: Color,
    submitting: Boolean,
    enabled: Boolean,
    onClick: () -> Unit,
    tag: String,
    method: SignInMethod,
    lastUsed: Boolean,
) {
    OutlinedButton(onClick = onClick, enabled = enabled, modifier = Modifier.fillMaxWidth().testTag(tag)) {
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            if (submitting) {
                CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(icon), contentDescription = null, tint = tint, modifier = Modifier.size(18.dp))
                    Text(label)
                }
                if (lastUsed) {
                    LastUsedBadge(method, Modifier.align(Alignment.CenterEnd))
                }
            }
        }
    }
}

/** Marks the option this device signed in with last. Screen readers hear "Last signed in with Google". */
@Composable
private fun LastUsedBadge(method: SignInMethod, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier.clearAndSetSemantics { contentDescription = method.accessibilityLabel }.testTag("last_used_${method.id}"),
        shape = MaterialTheme.shapes.small,
        color = MaterialTheme.colorScheme.secondaryContainer,
        contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
    ) {
        Text("Last used", style = MaterialTheme.typography.labelSmall, modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp))
    }
}
