package space.sgym.feature.workout

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.snapping.SnapPosition
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.filled.Clear
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.BaselineShift
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import space.sgym.core.designsystem.Avatar
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.NetworkImage
import space.sgym.core.model.CatalogSection
import space.sgym.core.model.Exercise
import space.sgym.core.model.OthersExercise

private const val CARD_COLUMNS = 3

private val CARD_SPACING = 6.dp

private val CARD_HEIGHT = 90.dp

internal val PAGE_GUTTER = 16.dp

/**
 * A category heading (iOS `CatalogHeaderView`): the title, with a dot when the category holds
 * an exercise already in the workout. Tapping the title filters by the category, or clears the
 * filter when it is already selected; a selected one also shows "Clear filter".
 */
@Composable
internal fun CatalogHeader(
    section: CatalogSection,
    selected: Boolean,
    onToggle: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val accent = MaterialTheme.colorScheme.primary
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, label = "press")
    Row(
        modifier
            .fillMaxWidth()
            .height(40.dp)
            .padding(horizontal = PAGE_GUTTER + 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val title = buildAnnotatedString {
            append(section.group.title)
            if (section.hasAdded) {
                append(" ")
                withStyle(SpanStyle(color = accent, fontSize = 9.sp, baselineShift = BaselineShift(0.6f))) { append("●") }
            }
        }
        Text(
            title,
            fontSize = 20.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier
                .scale(scale)
                .graphicsLayer { alpha = if (pressed) 0.65f else 1f }
                .clickable(interactionSource = interaction, indication = null, onClickLabel = if (selected) "Clear filter" else "Filter by ${section.group.title}", onClick = onToggle)
                .semantics {
                    heading()
                    this.selected = selected
                },
        )
        Spacer(Modifier.weight(1f))
        if (selected) {
            Surface(
                onClick = onToggle,
                shape = CircleShape,
                color = MaterialTheme.colorScheme.surfaceContainerHighest,
                modifier = Modifier.semantics { contentDescription = "Clear ${section.group.title} filter" },
            ) {
                Text(
                    "Clear filter",
                    style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
        }
    }
}

/** One category's cards in a sideways row that snaps card by card (iOS `ExerciseCardRowCell`). */
@Composable
internal fun CatalogCardRow(
    exercises: List<Exercise>,
    state: LazyListState,
    addedIds: Set<String>,
    lastUsed: Map<String, Long>,
    highlight: String,
    onTap: (Exercise) -> Unit,
) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val cardWidth = (maxWidth - PAGE_GUTTER * 2 - CARD_SPACING * (CARD_COLUMNS - 1)) / CARD_COLUMNS
        LazyRow(
            state = state,
            contentPadding = PaddingValues(horizontal = PAGE_GUTTER),
            horizontalArrangement = Arrangement.spacedBy(CARD_SPACING),
            flingBehavior = rememberSnapFlingBehavior(state, SnapPosition.Start),
            modifier = Modifier.height(CARD_HEIGHT + 6.dp),
        ) {
            items(exercises, key = { it.id }) { exercise ->
                CatalogCard(
                    exercise,
                    exercise.id in addedIds,
                    lastUsed[exercise.id],
                    highlight,
                    Modifier.width(cardWidth),
                ) { onTap(exercise) }
            }
        }
    }
}

/** The "Others are doing" title above that row: same look as a category heading, but not a filter. */
@Composable
internal fun OthersDoingHeader(modifier: Modifier = Modifier) {
    Row(
        modifier
            .fillMaxWidth()
            .height(40.dp)
            .padding(horizontal = PAGE_GUTTER + 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            "Others are doing",
            fontSize = 20.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.semantics { heading() },
        )
    }
}

/** Wider cards give the exercise title and the people doing it separate lines. */
@Composable
internal fun OthersDoingRow(
    exercises: List<Exercise>,
    state: LazyListState,
    activity: Map<String, OthersExercise>,
    onTap: (Exercise) -> Unit,
) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val cardWidth = ((maxWidth - PAGE_GUTTER * 2 - 26.dp) / 2).coerceIn(136.dp, 220.dp)
        LazyRow(
            state = state,
            contentPadding = PaddingValues(horizontal = PAGE_GUTTER),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            flingBehavior = rememberSnapFlingBehavior(state, SnapPosition.Start),
        ) {
            items(exercises, key = { it.id }) { exercise ->
                val other = activity[exercise.id] ?: return@items
                Surface(
                    onClick = { onTap(exercise) },
                    modifier = Modifier.width(cardWidth),
                    shape = RoundedCornerShape(16.dp),
                    color = MaterialTheme.colorScheme.surface,
                ) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            ExerciseBadge(
                                exercise.name,
                                exercise.icon,
                                type = exercise.type.wire,
                                size = 28.dp,
                                showsBackground = false,
                            )
                            Row(
                                modifier = Modifier.clearAndSetSemantics { },
                                horizontalArrangement = Arrangement.spacedBy(3.dp),
                            ) {
                                other.activeUsers.take(2).forEach { person ->
                                    NetworkImage(
                                        url = person.imageUrl,
                                        contentDescription = null,
                                        modifier = Modifier.size(22.dp),
                                        shape = CircleShape,
                                        placeholder = { Avatar(person.name, size = 22.dp) },
                                    )
                                }
                            }
                        }
                        Text(
                            exercise.name,
                            style = MaterialTheme.typography.titleSmall,
                            minLines = 2,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            other.label(),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

/** With one category selected, or only one or two categories, cards sit in a 3-column grid. */
@Composable
internal fun CatalogGridRow(
    exercises: List<Exercise>,
    addedIds: Set<String>,
    lastUsed: Map<String, Long>,
    highlight: String,
    onTap: (Exercise) -> Unit,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = PAGE_GUTTER, vertical = 3.dp),
        horizontalArrangement = Arrangement.spacedBy(CARD_SPACING),
    ) {
        repeat(CARD_COLUMNS) { index ->
            val exercise = exercises.getOrNull(index)
            if (exercise == null) {
                Spacer(Modifier.weight(1f))
            } else {
                CatalogCard(exercise, exercise.id in addedIds, lastUsed[exercise.id], highlight, Modifier.weight(1f)) { onTap(exercise) }
            }
        }
    }
}

/** iOS `ExerciseCardView`: icon and recency on top, the name at the bottom; added ones get an accent border. */
@Composable
private fun CatalogCard(
    exercise: Exercise,
    added: Boolean,
    lastUsed: Long?,
    highlight: String,
    modifier: Modifier,
    onClick: () -> Unit,
) {
    val accent = MaterialTheme.colorScheme.primary
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, spring(stiffness = 900f), label = "press")
    val recency = lastUsed?.let { space.sgym.core.model.SessionCatalog.recencyLabel(it) }
    Surface(
        onClick = onClick,
        interactionSource = interaction,
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surface,
        border = if (added) BorderStroke(2.dp, accent) else null,
        modifier = modifier
            .height(CARD_HEIGHT)
            .scale(scale)
            .semantics {
                contentDescription = listOfNotNull(
                    exercise.name,
                    if (added) "In workout" else null,
                    recency?.let { "Last done $it" },
                ).joinToString(", ")
            },
    ) {
        Column(Modifier.padding(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ExerciseBadge(exercise.name, exercise.icon, type = exercise.type.wire, size = 24.dp, showsBackground = false)
                Spacer(Modifier.weight(1f))
                if (recency != null && !added) {
                    Text(
                        recency,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(start = 4.dp),
                    )
                }
            }
            Spacer(Modifier.weight(1f))
            Text(
                highlighted(exercise.name, highlight, accent),
                fontSize = 14.sp,
                lineHeight = 16.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** Tints the parts of [name] that match the search words. */
private fun highlighted(name: String, query: String, color: Color): AnnotatedString {
    val words = query.trim().lowercase().split(Regex("\\s+")).filter { it.isNotEmpty() }
    if (words.isEmpty()) return AnnotatedString(name)
    val lower = name.lowercase()
    return buildAnnotatedString {
        append(name)
        words.forEach { word ->
            var index = lower.indexOf(word)
            while (index >= 0) {
                addStyle(SpanStyle(color = color), index, index + word.length)
                index = lower.indexOf(word, index + word.length)
            }
        }
    }
}
