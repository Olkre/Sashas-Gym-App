package space.sgym.core.model

import kotlinx.serialization.Serializable

@Serializable
data class WorkoutPlanSummary(
    val id: String,
    val title: String,
    val scheduledFor: String? = null,
    val createdAt: Long,
    val exerciseCount: Int,
    val targetCount: Int = 0,
    val plannedBy: String? = null,
    val createdInLibrary: Boolean = false,
    val exerciseNames: List<String> = emptyList(),
    val exercises: List<PlannedExercise> = emptyList(),
) {
    val isGenerated: Boolean get() = !createdInLibrary && plannedBy != null
}

@Serializable
data class WorkoutPlan(
    val id: String,
    val title: String,
    val plannedBy: String = "AI agent",
    val userQuestion: String = "Plan a workout",
    val scheduledFor: String? = null,
    val comments: String? = null,
    val exercises: List<PlannedExercise> = emptyList(),
    val createdAt: Long,
    val editVersion: Int = 0,
    val coverage: List<MuscleCoverage> = emptyList(),
) {
    @Serializable
    data class MuscleCoverage(
        val muscleId: String,
        val name: String,
        val directSets: Double,
    )
}

@Serializable
data class PlannedExercise(
    val exerciseName: String,
    val notes: String? = null,
    val sets: List<PlannedSet> = emptyList(),
    /** Set when the exercise was picked from the library, so no name match is needed. */
    val exerciseId: String? = null,
    val planExerciseId: String? = null,
)

@Serializable
data class PlannedSet(
    val reps: Int? = null,
    val weightLb: Double? = null,
    val durationMinutes: Double? = null,
    val distanceMiles: Double? = null,
    val durationSeconds: Double? = null,
    val notes: String? = null,
    val repsMax: Int? = null,
    val warmup: Boolean = false,
    val targetId: String? = null,
) {
    fun formattedTarget(unit: WeightUnit = WeightUnit.LB): String {
        val parts = mutableListOf<String>()
        val repLabel = if (reps != null && repsMax != null && repsMax > reps) "$reps–$repsMax" else reps?.toString()
        if (repLabel != null && weightLb != null) {
            parts.add("$repLabel reps @ ${unit.format(weightLb)}")
        } else if (repLabel != null) {
            parts.add("$repLabel reps")
        } else if (weightLb != null) {
            parts.add(unit.format(weightLb))
        }

        if (durationSeconds != null) {
            val s = durationSeconds.toInt()
            parts.add("${s / 60}:${"%02d".format(s % 60)}")
        } else if (durationMinutes != null) {
            parts.add("${durationMinutes.trimmed()}m")
        }

        if (distanceMiles != null) {
            parts.add("${distanceMiles.trimmed()} mi")
        }

        return parts.joinToString(" · ")
    }
}
