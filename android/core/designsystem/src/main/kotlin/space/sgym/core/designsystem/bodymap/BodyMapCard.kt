package space.sgym.core.designsystem.bodymap

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import space.sgym.core.designsystem.R
import space.sgym.core.model.BodyMapGender
import space.sgym.core.model.MuscleMapResolver
import space.sgym.core.model.MuscleUsageDisplay
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.WeeklyTarget

/** The signed-in user's body map figure, chosen in Settings and provided at the app root. */
val LocalBodyMapGender = staticCompositionLocalOf { BodyMapGender.MALE }

/** Weekly body map. The figure follows [gender] (Settings by default); there is no toggle here, as on iOS. */
@Composable
fun BodyMapCard(
    rawItems: List<MuscleUsageItem>,
    modifier: Modifier = Modifier,
    weeklyTargets: List<WeeklyTarget>? = null,
    periodLabel: String = "This week",
    gender: BodyMapGender = LocalBodyMapGender.current,
    containerColor: Color = MaterialTheme.colorScheme.surfaceContainerHigh,
    headerAction: (@Composable () -> Unit)? = null,
    zoomable: Boolean = false,
    showSummary: Boolean = true,
    compactWorkout: Boolean = false,
    revealKey: String? = null,
) {
    val targets = weeklyTargets?.takeIf { it.isNotEmpty() }
    val displayItems = remember(rawItems, gender) {
        val items = MuscleMapResolver.resolveDisplayItems(rawItems)
        if (gender != BodyMapGender.FEMALE) items else {
            val chest = items.filter { it.id in 1..2 }
            if (chest.isEmpty()) items else items.filterNot { it.id in 1..2 } + chest.first().copy(
                id = 1,
                sets = chest.sumOf { it.sets },
                activity = chest.sumOf { it.activity },
                exercises = chest.flatMap { it.exercises }.distinctBy { it.name },
            )
        }
    }
    var selectedMuscleId by rememberSaveable(gender, periodLabel) { mutableStateOf<Int?>(null) }
    val hasHeader = showSummary || headerAction != null
    val viewport = remember(gender, periodLabel, zoomable) { if (zoomable) BodyMapViewport() else null }

    val totalSets = remember(rawItems) { rawItems.sumOf { it.sets } }
    val trainedMusclesCount = displayItems.size

    val subtitle = remember(selectedMuscleId, displayItems, totalSets, periodLabel) {
        if (selectedMuscleId != null) {
            periodLabel
        } else if (displayItems.isEmpty()) {
            "$periodLabel • No muscles trained"
        } else {
            val muscleWord = if (trainedMusclesCount == 1) "muscle" else "muscles"
            val setWord = if (totalSets == 1) "set" else "sets"
            "$periodLabel • $trainedMusclesCount $muscleWord, $totalSets $setWord"
        }
    }

    if (compactWorkout) {
        Card(
            modifier = modifier.fillMaxWidth().animateContentSize(),
            shape = RoundedCornerShape(24.dp),
            colors = CardDefaults.cardColors(containerColor = containerColor),
        ) {
            Column {
                Box(Modifier.fillMaxWidth().height(218.dp)) {
                    BodyMap(
                        items = displayItems,
                        modifier = Modifier.padding(horizontal = 46.dp, vertical = 22.dp),
                        gender = gender,
                        weeklyTargets = targets,
                        selectedMuscleId = selectedMuscleId,
                        viewport = null,
                        revealKey = revealKey,
                        onMuscleClick = { selectedMuscleId = it },
                    )
                    Box(Modifier.align(Alignment.TopStart).padding(10.dp)) { headerAction?.invoke() }
                }
                selectedMuscleId?.let { id ->
                    MuscleDetailDrawer(
                        muscleId = id,
                        item = displayItems.firstOrNull { it.id == id },
                        periodLabel = periodLabel,
                        onDismiss = { selectedMuscleId = null },
                    )
                }
            }
        }
        return
    }

    Card(
        modifier = modifier
            .fillMaxWidth()
            .animateContentSize(),
        shape = RoundedCornerShape(24.dp),
        colors = CardDefaults.cardColors(
            containerColor = containerColor,
        ),
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (hasHeader) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = if (showSummary) "Body map" else periodLabel,
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.Bold,
                        )
                        if (showSummary) {
                            Text(
                                text = subtitle,
                                style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    headerAction?.invoke()
                    if (viewport != null) MapZoomButton(viewport)
                }
            }

            // Body Map Canvas View
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(if (showSummary) 240.dp else 218.dp),
                contentAlignment = Alignment.Center,
            ) {
                BodyMap(
                    items = displayItems,
                    gender = gender,
                    weeklyTargets = targets,
                    selectedMuscleId = selectedMuscleId,
                    viewport = viewport,
                    revealKey = revealKey,
                    onMuscleClick = { selectedMuscleId = it },
                )
                if (!hasHeader && viewport != null) {
                    MapZoomButton(viewport, Modifier.align(Alignment.TopEnd))
                }
            }

            // Selected Muscle Detail Drawer
            AnimatedVisibility(
                visible = selectedMuscleId != null,
                enter = fadeIn(),
                exit = fadeOut(),
            ) {
                selectedMuscleId?.let { id ->
                    val selectedItem = displayItems.firstOrNull { it.id == id }
                    MuscleDetailDrawer(
                        muscleId = id,
                        item = selectedItem,
                        periodLabel = periodLabel,
                        onDismiss = { selectedMuscleId = null },
                    )
                }
            }
        }
    }
}

@Composable
private fun MapZoomButton(viewport: BodyMapViewport, modifier: Modifier = Modifier) {
    val zoomed = viewport.zoom > 1f
    IconButton(onClick = { viewport.toggle() }, modifier = modifier) {
        Icon(
            painterResource(if (zoomed) R.drawable.ic_map_zoom_out else R.drawable.ic_map_zoom_in),
            contentDescription = if (zoomed) "Reset body map zoom" else "Zoom in on body map",
        )
    }
}

@Composable
private fun MuscleDetailDrawer(
    muscleId: Int,
    item: MuscleUsageDisplay?,
    periodLabel: String,
    onDismiss: () -> Unit,
) {
    val muscleName = MuscleMapResolver.name(muscleId)

    Surface(
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHighest,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier.padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            // Title & Close Button
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = muscleName,
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.weight(1f),
                )
                IconButton(
                    onClick = onDismiss,
                    modifier = Modifier
                        .size(28.dp)
                        .clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                ) {
                    Icon(
                        imageVector = FastIcons.Xmark,
                        contentDescription = "Close",
                        modifier = Modifier.size(16.dp),
                    )
                }
            }

            if (item != null && item.sets > 0) {
                // Metric pills
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    MetricBadge(
                        title = "${item.exercises.size}",
                        caption = if (item.exercises.size == 1) "Exercise" else "Exercises",
                        modifier = Modifier.weight(1f),
                    )
                    MetricBadge(
                        title = "${item.sets}",
                        caption = if (item.sets == 1) "Set" else "Sets",
                        modifier = Modifier.weight(1f),
                    )
                }

                // Exercise list
                if (item.exercises.isNotEmpty()) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        item.exercises.forEach { exercise ->
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .background(
                                        color = MaterialTheme.colorScheme.surface,
                                        shape = RoundedCornerShape(10.dp),
                                    )
                                    .padding(horizontal = 12.dp, vertical = 8.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    text = exercise.name,
                                    style = MaterialTheme.typography.bodyMedium,
                                    modifier = Modifier.weight(1f),
                                )
                                Text(
                                    text = "${formatSets(exercise.sets)} sets",
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }
                }
            } else {
                Text(
                    text = "No exercises logged for this muscle in $periodLabel.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(vertical = 4.dp),
                )
            }
        }
    }
}

@Composable
private fun MetricBadge(
    title: String,
    caption: String,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(12.dp),
        color = MaterialTheme.colorScheme.surface,
    ) {
        Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp)) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
            )
            Text(
                text = caption,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

private fun formatSets(sets: Double): String {
    return if (sets % 1.0 == 0.0) {
        sets.toInt().toString()
    } else {
        String.format(java.util.Locale.US, "%.1f", sets)
    }
}
