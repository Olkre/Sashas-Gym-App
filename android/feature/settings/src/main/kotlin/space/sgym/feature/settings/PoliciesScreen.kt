package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** Same text as iOS `PoliciesViewController`; keep the two in sync. */
private val PolicySections = listOf(
    "1. Data We Collect" to "We collect account and app usage data needed to run the app, including email, display name, profile image, and your workout records.",
    "2. Analytics" to "We use PostHog to understand how the app is used and to monitor AI feature performance. Analytics may include your app account identifier, sign-in and feature-use events, and limited event details such as exercise or workout counts, model names, token counts, response timing, and service logs. We do not send workout contents, AI prompts, or AI responses to PostHog. We do not send your email address or display name to PostHog.",
    "3. Cloud Storage" to "Your account details and workout records are stored in cloud infrastructure so your account and workouts sync across sessions and devices.",
    "4. Potential Visibility" to "Some of your data, such as profile details and workout-related information, may potentially be visible to other users where app features allow it.",
    "5. Your Deletion Rights" to "You can delete your account and related training data at any time from profile settings. Deletion is permanent.",
    "6. Consent" to "By creating an account, you confirm that you understand and agree to this data collection, storage, and visibility policy.",
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PoliciesScreen(onBack: () -> Unit) {
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Data & Privacy") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
            )
        },
    ) { padding ->
        Column(
            Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 12.dp)
                .testTag("policies"),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            PolicySections.forEach { (title, body) ->
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(title, style = MaterialTheme.typography.titleMedium, modifier = Modifier.semantics { heading() })
                    Text(body, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}
