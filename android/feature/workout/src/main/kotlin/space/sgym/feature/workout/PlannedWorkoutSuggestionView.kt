package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.Exercise
import space.sgym.core.model.PlannedExercise
import space.sgym.core.model.PlannedSet
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.WorkoutPlan
import space.sgym.core.model.trimmed

/**
 * iOS `PlannedWorkoutSuggestionView`: a saved Coach plan under the body map. It previews up to six
 * exercises with their sets in the app's "8@135lb" style; tapping it starts the workout with the
 * plan (or adds it to the live one), Adjust asks Coach to change it, and close dismisses it.
 */
@Composable
internal fun PlanSuggestionCard(
    plan: WorkoutPlan,
    catalog: List<Exercise>,
    unit: WeightUnit,
    workoutHasExercises: Boolean,
    adding: Boolean,
    adjusting: Boolean,
    onStart: () -> Unit,
    onAdjust: () -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val accent = MaterialTheme.colorScheme.primary
    val busy = adding || adjusting
    val exercises = plan.exercises.size
    val sets = plan.exercises.sumOf { it.sets.size }
    val by = plan.plannedBy.trim().takeIf { it.isNotEmpty() && it != "AI agent" } ?: "SGym Coach"
    val counts = "$exercises ${if (exercises == 1) "exercise" else "exercises"}" +
        if (sets > 0) " · $sets ${if (sets == 1) "set" else "sets"}" else ""
    val pulse = rememberInfiniteTransition(label = "adjusting")
    val actionAlpha by pulse.animateFloat(1f, 0.45f, infiniteRepeatable(tween(800), RepeatMode.Reverse), label = "action")
    val action = when {
        adding -> "Adding…"
        adjusting -> "Adjusting…"
        workoutHasExercises -> "Add to current workout"
        else -> "Start with this plan"
    }

    Surface(
        onClick = onStart,
        enabled = !busy,
        shape = RoundedCornerShape(26.dp),
        color = accent.copy(alpha = 0.08f),
        modifier = modifier.fillMaxWidth().animateContentSize(spring(dampingRatio = 1f, stiffness = 500f)),
    ) {
        Column(Modifier.padding(18.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f)) {
                    Text("$by · $counts", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.height(2.dp))
                    Text(plan.title, fontSize = 20.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
                Surface(
                    onClick = onDismiss,
                    enabled = !busy,
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f),
                    modifier = Modifier.size(30.dp),
                ) {
                    Icon(FastIcons.Xmark, contentDescription = "Dismiss plan", modifier = Modifier.padding(8.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            plan.comments?.trim()?.takeIf { it.isNotEmpty() }?.let { note ->
                Spacer(Modifier.height(6.dp))
                Text(note, fontSize = 14.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 3, overflow = TextOverflow.Ellipsis)
            }
            Spacer(Modifier.height(14.dp))
            // Rows stagger in whenever the plan arrives or changes (Adjust, Undo).
            val revealKey = plan.id to plan.exercises.hashCode()
            Column(Modifier.alpha(if (adjusting) 0.45f else 1f), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                plan.exercises.take(MAX_ROWS).forEachIndexed { index, exercise ->
                    PlanRow(exercise, catalog, unit, Modifier.blurIn(revealKey, 120 + index * 60))
                }
                val hidden = plan.exercises.size - MAX_ROWS
                if (hidden > 0) {
                    Text(
                        "+ $hidden more",
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.7f),
                        modifier = Modifier.blurIn(revealKey, 120 + MAX_ROWS * 60),
                    )
                }
            }
            Spacer(Modifier.height(14.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    action,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = accent,
                    modifier = Modifier.alpha(if (adjusting) actionAlpha else 1f),
                )
                if (!busy) {
                    Spacer(Modifier.width(6.dp))
                    Icon(FastIcons.ArrowRight, contentDescription = null, tint = accent, modifier = Modifier.size(16.dp))
                }
                Spacer(Modifier.weight(1f))
                Surface(
                    onClick = onAdjust,
                    enabled = !busy,
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.06f),
                ) {
                    Row(Modifier.padding(start = 12.dp, end = 13.dp, top = 7.dp, bottom = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(painterResource(DesignR.drawable.ic_wand), contentDescription = null, tint = accent, modifier = Modifier.size(14.dp))
                        Spacer(Modifier.width(5.dp))
                        Text("Adjust", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = accent)
                    }
                }
            }
        }
    }
}

private const val MAX_ROWS = 6

/** The exercise icon, its name, and its sets in the app's "8@135lb" style. */
@Composable
private fun PlanRow(exercise: PlannedExercise, catalog: List<Exercise>, unit: WeightUnit, modifier: Modifier) {
    val entry = remember(exercise, catalog) {
        exercise.exerciseId?.let { id -> catalog.firstOrNull { it.id == id } }
            ?: catalog.firstOrNull { it.name.equals(exercise.exerciseName, ignoreCase = true) }
    }
    val sets = planSets(exercise.sets, unit, MaterialTheme.colorScheme.onSurface, MaterialTheme.colorScheme.onSurfaceVariant)
    Row(modifier.semantics(mergeDescendants = true) { contentDescription = "${entry?.name ?: exercise.exerciseName}, ${sets.text}" }, verticalAlignment = Alignment.CenterVertically) {
        ExerciseBadge(entry?.name ?: exercise.exerciseName, entry?.icon, type = entry?.type?.wire, size = 34.dp)
        Spacer(Modifier.width(12.dp))
        Column {
            Text(entry?.name ?: exercise.exerciseName, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(sets, fontSize = 14.sp)
        }
    }
}

/**
 * iOS `CoachCardViews.planSets`: repeated sets grouped as "3 × 8@135lb", separated by commas, with
 * the "@", unit and counts muted, e.g. "2 × 10@95lb, 3 × 8@135lb".
 */
internal fun planSets(sets: List<PlannedSet>, unit: WeightUnit, strong: Color, muted: Color): AnnotatedString = buildAnnotatedString {
    val soft = muted.copy(alpha = 0.75f)
    val groups = mutableListOf<Pair<PlannedSet, Int>>()
    sets.forEach { set ->
        val last = groups.lastOrNull()
        if (last != null && last.first.copy(notes = null) == set.copy(notes = null) && last.first.notes == set.notes) groups[groups.lastIndex] = last.first to last.second + 1
        else groups += set to 1
    }
    groups.forEachIndexed { index, (set, count) ->
        if (index > 0) withStyle(SpanStyle(color = muted)) { append(", ") }
        if (count > 1) withStyle(SpanStyle(color = soft)) { append("$count × ") }
        val pieces = mutableListOf<AnnotatedString>()
        val reps = set.reps
        val weight = set.weightLb
        val repsText = reps?.let { r -> set.repsMax?.takeIf { it > r }?.let { "$r–$it" } ?: "$r" }
        when {
            repsText != null && weight != null -> pieces += buildAnnotatedString {
                withStyle(SpanStyle(color = strong)) { append(repsText) }
                withStyle(SpanStyle(color = soft)) { append("@") }
                withStyle(SpanStyle(color = strong)) { append(unit.fromLb(weight).let { (Math.rint(it * 10) / 10).trimmed() }) }
                withStyle(SpanStyle(color = soft)) { append(unit.symbol) }
            }
            repsText != null -> pieces += AnnotatedString("$repsText reps", SpanStyle(color = strong))
            weight != null -> pieces += AnnotatedString(unit.format(weight), SpanStyle(color = strong))
        }
        set.durationMinutes?.let { pieces += AnnotatedString("${it.trimmed()} min", SpanStyle(color = strong)) }
        set.distanceMiles?.let { pieces += AnnotatedString("${it.trimmed()} mi", SpanStyle(color = strong)) }
        set.durationSeconds?.let { pieces += AnnotatedString("${it.trimmed()} sec", SpanStyle(color = strong)) }
        set.notes?.takeIf { it.isNotBlank() }?.let { pieces += AnnotatedString(it, SpanStyle(color = muted)) }
        if (set.warmup) pieces += AnnotatedString("Warm-up", SpanStyle(color = muted))
        if (pieces.isEmpty()) pieces += AnnotatedString("Planned set", SpanStyle(color = strong))
        pieces.forEachIndexed { pieceIndex, piece ->
            if (pieceIndex > 0) withStyle(SpanStyle(color = muted)) { append(" · ") }
            append(piece)
        }
    }
}

/** "What should change? Coach keeps the rest." */
@Composable
internal fun AdjustPlanDialog(onDismiss: () -> Unit, onAdjust: (String) -> Unit) {
    var text by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Adjust plan") },
        text = {
            Column {
                Text("What should change? Coach keeps the rest.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(12.dp))
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it.take(500) },
                    placeholder = { Text("Swap squats for leg press, shorter…") },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        },
        confirmButton = {
            TextButton(enabled = text.isNotBlank(), onClick = { onAdjust(text.trim()) }) { Text("Adjust") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}
