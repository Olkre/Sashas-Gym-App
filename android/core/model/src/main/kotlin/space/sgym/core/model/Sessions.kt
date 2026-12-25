package space.sgym.core.model

import java.time.Instant

/** Row in the history list (`sessions:listMineSummaries`). */
data class WorkoutSummary(
    val id: String,
    val title: String?,
    val startedAt: Instant,
    val setCount: Int,
    val exerciseNames: List<String>,
    val endedAt: Instant? = null,
    val exerciseSetCounts: Map<String, Int> = emptyMap(),
    val topCategoryNames: List<String> = emptyList(),
    val exercises: List<WorkoutSummaryExercise> = emptyList(),
) {
    val representativeExercise: WorkoutSummaryExercise?
        get() = exercises.maxByOrNull { it.setCount }

    fun displayTitle(ukrainian: Boolean = false): String {
        title?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
        val names = exerciseNames.map(String::trim).filter(String::isNotEmpty)
        if (names.size in 1..2) return names.joinToString()
        return SessionTitle.text(topCategoryNames, ukrainian)
            ?: names.take(3).joinToString().ifEmpty { if (ukrainian) "Тренування" else "Workout" }
    }
}

data class WorkoutSummaryExercise(
    val name: String,
    val type: String?,
    val icon: String?,
    val setCount: Int,
)

/** Bounded year history; incomplete results must never be presented as full totals. */
data class YearHistory(val sessions: List<WorkoutSummary>, val complete: Boolean)

/** A saved session with its sets (`sessions:getMineByIdWithSets`). */
data class WorkoutSession(
    val id: String,
    val title: String?,
    val status: String,
    val startedAt: Instant,
    val endedAt: Instant?,
    val exercises: List<ExerciseLog>,
    val imageUrl: String? = null,
) {
    val setCount: Int get() = exercises.sumOf { it.sets.size }

    /**
     * What history and workout detail list. A finished workout shows only exercises with a
     * logged set, so planned rows that never got one stay hidden (not deleted). A live
     * workout keeps its planned rows.
     */
    val historyExercises: List<ExerciseLog>
        get() = if (status == "active") exercises else exercises.filter { log -> log.sets.any { it.metrics.hasWork } }

    val totalVolumeLb: Double
        get() = exercises.sumOf { log ->
            log.sets.sumOf { (it.metrics.weightLb ?: 0.0) * (it.metrics.reps ?: 0) }
        }
}

data class ExerciseLog(
    val sessionExerciseId: String,
    val exerciseId: String,
    val name: String,
    val type: ExerciseType,
    val sets: List<LoggedSet>,
    val liveSetSuggestions: List<LiveSetSuggestion> = emptyList(),
)

data class LoggedSet(
    val id: String,
    val clientSetId: String?,
    val metrics: SetMetrics,
    val notes: String? = null,
)

data class User(
    val id: String,
    val name: String?,
    val email: String?,
    val image: String? = null,
    val gender: String? = null,
    val isPrivate: Boolean = false,
)

/** `home:calendarSummary`: workout days in the window plus the current streak. */
data class CalendarSummary(
    val workoutDays: Map<java.time.LocalDate, Int>,
    val streak: Int,
    val totalSessions: Int,
    /** That day's workout ids, for opening one from the calendar. */
    val sessionIds: Map<java.time.LocalDate, List<String>> = emptyMap(),
)

data class RecentExercise(
    val id: String,
    val name: String,
    val type: ExerciseType,
    val icon: String?,
    val lastUsedAt: Instant,
)

/** `sessions:getExerciseProgress` for the signed-in user. */
data class ExerciseProgress(
    val totalSessions: Int,
    val totalSets: Int,
    val totalReps: Int,
    val best: BestSet?,
    val history: List<ProgressEntry>,
    val hasMoreHistory: Boolean,
) {
    /** Heaviest strength set per session, oldest first, for the progress chart. */
    val topWeightBySession: List<Pair<Instant, Double>>
        get() = history.mapNotNull { entry ->
            entry.sets.filter { it.kind == MetricsKind.STRENGTH }.maxOfOrNull { it.weightLb ?: 0.0 }
                ?.takeIf { it > 0 }
                ?.let { entry.date to it }
        }.sortedBy { it.first }
}

data class BestSet(val metrics: SetMetrics, val date: Instant, val sessionId: String)

data class ProgressEntry(val sessionId: String, val date: Instant, val sets: List<SetMetrics>)
