package space.sgym.feature.coach

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import space.sgym.core.designsystem.ExerciseBadge
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.trimmed

/** Renders one `:::sgym-ui` card. Fields are read leniently, like the iOS decoders. */
@Composable
internal fun CoachCard(
    type: CardType,
    data: JsonObject,
    unit: WeightUnit,
    onOpenSession: (String) -> Unit,
    onOpenPlans: () -> Unit = {},
) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(18.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            when (type) {
                CardType.PROGRESS_CHART -> ProgressChartCard(data)
                CardType.EXERCISE_LIST -> ExerciseListCard(data)
                CardType.MUSCLE_USAGE -> MuscleUsageCard(data)
                CardType.BODY_MAP -> BodyMapCard(data)
                CardType.WEEKLY_TARGETS -> WeeklyTargetsCard(data)
                CardType.SESSION_OVERVIEW -> SessionOverviewCard(data, onOpenSession)
                CardType.PLANNED_WORKOUT -> PlannedWorkoutCard(data, unit, onOpenPlans)
            }
        }
    }
}

@Composable
private fun CardTitle(title: String?, subtitle: String? = null) {
    if (title.isNullOrBlank() && subtitle.isNullOrBlank()) return
    Column {
        if (!title.isNullOrBlank()) Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
        if (!subtitle.isNullOrBlank()) {
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun ProgressChartCard(data: JsonObject) {
    val unit = data.str("unit")
    val points = data.objects("points").mapNotNull { p -> p.num("value")?.let { p.str("label").orEmpty() to it } }
    val latest = points.lastOrNull()
    CardTitle(data.str("title"), data.str("metric"))
    if (latest != null) {
        Text(
            "${latest.second.trimmed()}${unit?.let { " $it" }.orEmpty()}",
            style = MaterialTheme.typography.headlineSmall,
            fontWeight = FontWeight.SemiBold,
        )
    }
    if (points.size >= 2) {
        val color = MaterialTheme.colorScheme.primary
        val grid = MaterialTheme.colorScheme.outlineVariant
        Canvas(Modifier.fillMaxWidth().height(120.dp)) {
            val min = points.minOf { it.second }
            val max = points.maxOf { it.second }
            val range = (max - min).takeIf { it > 0 } ?: 1.0
            val step = size.width / (points.size - 1)
            fun y(v: Double) = (size.height - 8f) - ((v - min) / range).toFloat() * (size.height - 16f)
            for (i in 0..2) {
                val gy = size.height * i / 2f
                drawLine(grid, Offset(0f, gy), Offset(size.width, gy), strokeWidth = 1f)
            }
            val path = Path()
            points.forEachIndexed { i, (_, v) ->
                val x = i * step
                if (i == 0) path.moveTo(x, y(v)) else path.lineTo(x, y(v))
            }
            drawPath(path, color, style = Stroke(width = 3.dp.toPx(), cap = StrokeCap.Round))
            points.forEachIndexed { i, (_, v) -> drawCircle(color, 3.5.dp.toPx(), Offset(i * step, y(v))) }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Caption(points.first().first)
            Caption(points.last().first)
        }
    }
}

@Composable
private fun ExerciseListCard(data: JsonObject) {
    CardTitle(data.str("title"), data.str("muscle"))
    data.objects("items").take(12).forEach { item ->
        val name = item.str("name") ?: "Exercise"
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ExerciseBadge(name, item.str("icon"), type = item.str("exerciseType"))
            Column(Modifier.weight(1f)) {
                Text(name, style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val detail = listOfNotNull(
                    item.str("bestPerformance"),
                    item.str("usageInfo"),
                    item.num("totalSets")?.let { "${it.toInt()} sets" },
                ).firstOrNull()
                if (detail != null) Caption(detail)
            }
            item.num("activationPercent")?.let { Caption("${it.toInt()}%") }
        }
    }
}

@Composable
private fun MuscleUsageCard(data: JsonObject) {
    CardTitle(data.str("title"), data.str("period"))
    val items = data.objects("items").ifEmpty { data.objects("muscles") }.map { m ->
        val sets = m.num("sets") ?: m.num("activationWeightedSets") ?: 0.0
        (m.str("name") ?: "") to sets
    }
    val max = items.maxOfOrNull { it.second }?.takeIf { it > 0 } ?: 1.0
    items.take(12).forEach { (name, sets) -> BarRow(name, (sets / max).toFloat(), "${sets.toInt()} sets") }
}

@Composable
private fun BodyMapCard(data: JsonObject) {
    CardTitle(data.str("title") ?: "Muscles worked", data.str("note"))
    val muscles = data.objects("muscles").map { (it.str("name") ?: "") to (it.num("activation") ?: 0.0) }
    val max = muscles.maxOfOrNull { it.second }?.takeIf { it > 0 } ?: 1.0
    muscles.sortedByDescending { it.second }.take(12).forEach { (name, value) ->
        val fraction = (value / max).toFloat()
        BarRow(name, fraction, if (max <= 1.0) "${(value * 100).toInt()}%" else value.trimmed())
    }
}

@Composable
private fun WeeklyTargetsCard(data: JsonObject) {
    CardTitle(data.str("title") ?: "Weekly targets")
    data.objects("items").forEach { item ->
        val current = item.num("currentSets") ?: 0.0
        val target = item.num("targetSets")?.takeIf { it > 0 } ?: 1.0
        BarRow(item.str("name") ?: "", (current / target).toFloat().coerceAtMost(1f), "${current.toInt()}/${target.toInt()}")
    }
}

@Composable
private fun SessionOverviewCard(data: JsonObject, onOpenSession: (String) -> Unit) {
    val sessionId = data.str("sessionId") ?: data.str("id")
    val exercises = data.objects("exercises")
    val totalSets = data.num("totalSets")?.toInt()?.takeIf { it > 0 } ?: exercises.sumOf { it.num("sets")?.toInt() ?: 1 }
    CardTitle(
        data.str("title") ?: "Workout",
        listOfNotNull(data.str("date"), data.str("duration"), "$totalSets sets".takeIf { totalSets > 0 }).joinToString(" · "),
    )
    exercises.take(10).forEach { ex ->
        val name = ex.str("name") ?: "Exercise"
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ExerciseBadge(name, ex.str("icon"), type = ex.str("exerciseType"))
            Column(Modifier.weight(1f)) {
                Text(name, style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                ex.str("details")?.let { Caption(it) }
            }
            ex.num("sets")?.let { Caption("${it.toInt()} sets") }
        }
    }
    val muscles = data.objects("topMuscles").mapNotNull { it.str("name") }
    if (muscles.isNotEmpty()) Caption("Top muscles: ${muscles.take(4).joinToString(", ")}")
    if (sessionId != null) {
        androidx.compose.material3.TextButton(onClick = { onOpenSession(sessionId) }, contentPadding = androidx.compose.foundation.layout.PaddingValues(0.dp)) {
            Text("Open workout")
        }
    }
}

@Composable
private fun PlannedWorkoutCard(data: JsonObject, unit: WeightUnit, onOpenPlans: () -> Unit) {
    CardTitle(data.str("title") ?: "Planned workout", data.str("scheduledFor") ?: data.str("comments"))
    data.objects("exercises").forEach { ex ->
        val name = ex.str("exerciseName") ?: ex.str("name") ?: "Exercise"
        val sets = ex.objects("sets")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            ExerciseBadge(name, null)
            Column(Modifier.weight(1f)) {
                Text(name, style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val summary = sets.map { it.setSummary(unit) }.filter { it.isNotEmpty() }
                Caption(if (summary.isEmpty()) "${sets.size} sets" else summary.joinToString(" · "))
            }
        }
    }
    androidx.compose.material3.TextButton(
        onClick = onOpenPlans,
        contentPadding = androidx.compose.foundation.layout.PaddingValues(0.dp),
    ) {
        Text("Open in Plans")
    }
}

private fun JsonObject.setSummary(unit: WeightUnit): String {
    val reps = num("reps")
    val weight = num("weightLb")
    return when {
        reps != null && weight != null && weight > 0 -> "${reps.toInt()} × ${unit.format(weight)}"
        reps != null -> "${reps.toInt()} reps"
        num("durationMinutes") != null -> "${num("durationMinutes")!!.trimmed()} min" +
            (num("distanceMiles")?.let { " · ${it.trimmed()} mi" } ?: "")
        num("durationSeconds") != null -> "${num("durationSeconds")!!.toInt()} s"
        else -> ""
    }
}

@Composable
private fun BarRow(label: String, fraction: Float, value: String) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(Modifier.fillMaxWidth()) {
            Text(label, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.width(8.dp))
            Caption(value)
        }
        LinearProgressIndicator(
            progress = { fraction.coerceIn(0f, 1f) },
            modifier = Modifier.fillMaxWidth().height(6.dp),
            strokeCap = StrokeCap.Round,
            drawStopIndicator = {},
            gapSize = 0.dp,
        )
    }
}

@Composable
private fun Caption(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis)
}

internal fun JsonObject.str(key: String): String? = (get(key) as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }

/** Numbers may arrive as numbers or numeric strings. */
internal fun JsonObject.num(key: String): Double? = (get(key) as? JsonPrimitive)?.let { it.doubleOrNull ?: it.contentOrNull?.toDoubleOrNull() }

internal fun JsonObject.objects(key: String): List<JsonObject> = (get(key) as? JsonArray)?.filterIsInstance<JsonObject>().orEmpty()
