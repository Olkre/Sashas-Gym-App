package space.sgym.core.designsystem

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.util.Locale
import space.sgym.core.model.AppLanguage
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseType

val LocalAppLanguage = staticCompositionLocalOf { AppLanguage.SYSTEM }

@Composable
fun isUkrainianLocale(): Boolean {
    val lang = LocalAppLanguage.current
    return when (lang) {
        AppLanguage.UKRAINIAN -> true
        AppLanguage.ENGLISH -> false
        AppLanguage.SYSTEM -> Locale.getDefault().language.equals("uk", ignoreCase = true)
    }
}

/** Full-area message for loading, empty and error states. */
@Composable
fun StateMessage(
    text: String,
    modifier: Modifier = Modifier,
    padding: PaddingValues = PaddingValues(),
    isError: Boolean = false,
    actionLabel: String? = null,
    onAction: () -> Unit = {},
) {
    Box(modifier.fillMaxSize().padding(padding).padding(24.dp), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                text,
                textAlign = TextAlign.Center,
                color = if (isError) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (actionLabel != null) TextButton(onClick = onAction) { Text(actionLabel) }
        }
    }
}

@Composable
fun LoadingState(modifier: Modifier = Modifier, padding: PaddingValues = PaddingValues()) {
    Box(modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
}

/**
 * Round badge with the exercise's icon: the bundled iOS icon set, an
 * AI-generated icon, or an emoji, falling back to one picked from its name.
 */
@Composable
fun ExerciseBadge(
    name: String,
    icon: String?,
    modifier: Modifier = Modifier,
    type: String? = null,
    size: Dp = 40.dp,
    /** False draws only the tinted icon at full [size], like Fast Gym's catalog cards. */
    showsBackground: Boolean = true,
    tint: Color = ExerciseIcons.tint(name),
) {
    val source = remember(icon, name, type) { ExerciseIcons.source(icon, name, type) }
    val iconSize = if (showsBackground) (size.value * 0.65f).dp else size
    Box(
        modifier
            .size(size)
            .then(if (showsBackground) Modifier.background(tint.copy(alpha = 0.14f), CircleShape) else Modifier),
        contentAlignment = Alignment.Center,
    ) {
        when (source) {
            is ExerciseIconSource.Emoji -> Text(
                source.text,
                style = if (size.value >= 56f) MaterialTheme.typography.headlineMedium else MaterialTheme.typography.titleMedium,
            )
            is ExerciseIconSource.Bundled ->
                Icon(painterResource(source.res), contentDescription = null, tint = tint, modifier = Modifier.size(iconSize))
            is ExerciseIconSource.Generated -> {
                val image = rememberGeneratedIcon(source.jobId)
                if (image != null) {
                    Icon(image, contentDescription = null, tint = tint, modifier = Modifier.size(iconSize))
                } else {
                    val fallback = remember(name, type) { ExerciseIcons.source(null, name, type) as ExerciseIconSource.Bundled }
                    Icon(painterResource(fallback.res), contentDescription = null, tint = tint, modifier = Modifier.size(iconSize))
                }
            }
        }
    }
}

@Composable
fun ExerciseRow(
    exercise: Exercise,
    modifier: Modifier = Modifier,
    trailing: @Composable (() -> Unit)? = null,
) {
    val uk = isUkrainianLocale()
    val displayName = exercise.displayName(uk)
    ListItem(
        modifier = modifier.fillMaxWidth(),
        leadingContent = { ExerciseBadge(exercise.name, exercise.icon, type = exercise.type.wire) },
        headlineContent = { Text(displayName) },
        supportingContent = { Text(exercise.subtitle(), maxLines = 1) },
        trailingContent = trailing,
    )
}

fun Exercise.subtitle(): String =
    (listOf(type.label) + categories.take(2)).joinToString(" · ")

fun ExerciseType.unitHint(): String = when (metricsKind) {
    space.sgym.core.model.MetricsKind.STRENGTH -> "reps × weight"
    space.sgym.core.model.MetricsKind.CARDIO -> "minutes · miles"
    space.sgym.core.model.MetricsKind.ACTIVITY -> "minutes"
    space.sgym.core.model.MetricsKind.HOLDS -> "seconds"
}
