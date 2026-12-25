package space.sgym.core.data

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import space.sgym.core.model.WorkoutSession

/**
 * Exports completed workouts as pretty JSON (full detail) and CSV (one row per set),
 * matching `ios/FastGym/WorkoutDataExport.swift`.
 */
object WorkoutDataExport {
    @Serializable
    private data class ExportOutput(
        val app: String = "SGym",
        val version: Int = 1,
        val exportedAt: String,
        val weightUnit: String = "lb",
        val workouts: List<ExportWorkout>,
    )

    @Serializable
    private data class ExportWorkout(
        val id: String,
        val title: String? = null,
        val startedAt: String,
        val endedAt: String? = null,
        val exercises: List<ExportExercise>,
    )

    @Serializable
    private data class ExportExercise(
        val name: String,
        val type: String? = null,
        val sets: List<ExportSet>,
    )

    @Serializable
    private data class ExportSet(
        val kind: String,
        val reps: Int? = null,
        val weightLb: Double? = null,
        val durationMinutes: Double? = null,
        val durationSeconds: Int? = null,
        val distanceMiles: Double? = null,
        val effort: Double? = null,
        val quality: Double? = null,
        val notes: String? = null,
    )

    private val prettyJson = Json {
        prettyPrint = true
        encodeDefaults = true
        explicitNulls = false
    }

    private val csvHeader = listOf(
        "date", "workout", "workout_notes", "duration_minutes", "exercise", "exercise_type",
        "set", "reps", "weight_lb", "weight_kg", "duration_seconds", "distance_miles",
        "effort", "rest_seconds", "exercise_notes", "set_notes",
    )

    fun json(sessions: List<WorkoutSession>, now: Instant = Instant.now()): String {
        val workouts = sessions.map { session ->
            ExportWorkout(
                id = session.id,
                title = session.title,
                startedAt = session.startedAt.toString(),
                endedAt = session.endedAt?.toString(),
                exercises = session.historyExercises.map { ex ->
                    ExportExercise(
                        name = ex.name,
                        type = ex.type.wire,
                        sets = ex.sets.map { set ->
                            ExportSet(
                                kind = set.metrics.kind.wire,
                                reps = set.metrics.reps,
                                weightLb = set.metrics.weightLb,
                                durationMinutes = set.metrics.durationMinutes,
                                durationSeconds = set.metrics.durationSeconds,
                                distanceMiles = set.metrics.distanceMiles,
                                effort = set.metrics.effort,
                                quality = set.metrics.quality,
                                notes = set.notes,
                            )
                        },
                    )
                },
            )
        }
        return prettyJson.encodeToString(ExportOutput(exportedAt = now.toString(), workouts = workouts))
    }

    fun csv(sessions: List<WorkoutSession>, zone: ZoneId = ZoneId.systemDefault()): String {
        val dateFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss", Locale.US).withZone(zone)
        val lines = mutableListOf(csvHeader.joinToString(","))
        for (session in sessions) {
            val date = dateFormatter.format(session.startedAt)
            val duration = session.endedAt?.let {
                val mins = maxOf(0L, (it.toEpochMilli() - session.startedAt.toEpochMilli()) / 60_000L)
                mins.toString()
            }.orEmpty()
            for (exercise in session.historyExercises) {
                exercise.sets.forEachIndexed { index, set ->
                    val m = set.metrics
                    val seconds = m.durationSeconds?.takeIf { it > 0 }?.toDouble()
                        ?: m.durationMinutes?.takeIf { it > 0.0 }?.times(60.0)
                    val fields = listOf(
                        date,
                        session.title.orEmpty(),
                        "",
                        duration,
                        exercise.name,
                        exercise.type.wire,
                        (index + 1).toString(),
                        positive(m.reps?.toDouble(), 0),
                        positive(m.weightLb, 1),
                        positive(m.weightLb?.times(0.45359237), 2),
                        positive(seconds, 1),
                        positive(m.distanceMiles, 2),
                        positive(m.effort, 1),
                        "",
                        "",
                        set.notes.orEmpty(),
                    )
                    lines += fields.joinToString(",") { escape(it) }
                }
            }
        }
        return lines.joinToString("\r\n") + "\r\n"
    }

    private fun positive(value: Double?, digits: Int): String {
        if (value == null || value <= 0.0) return ""
        return if (digits == 0) value.toLong().toString()
        else String.format(Locale.US, "%.${digits}f", value).trimEnd('0').trimEnd('.')
    }

    fun escape(field: String): String {
        val needsQuotes = field.any { it == ',' || it == '"' || it == '\n' || it == '\r' }
        return if (!needsQuotes) field else "\"" + field.replace("\"", "\"\"") + "\""
    }
}
