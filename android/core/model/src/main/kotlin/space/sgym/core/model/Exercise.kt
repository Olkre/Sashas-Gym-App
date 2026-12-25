package space.sgym.core.model

import kotlinx.serialization.Serializable

/** Equipment/type values from `exerciseTypeValidator` in convex/exercises.ts. */
@Serializable
enum class ExerciseType(val wire: String, val label: String) {
    BARBELL("barbell", "Barbell"),
    DUMBBELL("dumbbell", "Dumbbell"),
    MACHINE("machine", "Machine"),
    CABLE("cable", "Cable"),
    SMITH("smith", "Smith machine"),
    CALISTHENICS("calisthenics", "Bodyweight"),
    HOLDS("holds", "Hold"),
    GENERAL("general", "General"),
    CARDIO("cardio", "Cardio"),
    ACTIVITY("activity", "Activity"),
    ;

    /** Which set metrics the server accepts for this type (`commitMetricsKind`). */
    val metricsKind: MetricsKind
        get() = when (this) {
            CARDIO -> MetricsKind.CARDIO
            ACTIVITY -> MetricsKind.ACTIVITY
            HOLDS -> MetricsKind.HOLDS
            else -> MetricsKind.STRENGTH
        }

    companion object {
        fun fromWire(value: String?): ExerciseType = entries.firstOrNull { it.wire == value } ?: GENERAL
    }
}

data class Exercise(
    val id: String,
    val name: String,
    val type: ExerciseType,
    val description: String?,
    /**
     * iOS asset name (`ExerciseIcons/...`), SF Symbol, emoji, or `generated:<job>`.
     * `ExerciseBadge` in core/designsystem resolves it the same way iOS does.
     */
    val icon: String?,
    val categories: List<String>,
    val muscles: List<MuscleActivation>,
    val isArchived: Boolean = false,
    val ukName: String? = null,
    val ukDescription: String? = null,
) {
    fun displayName(ukrainian: Boolean): String =
        if (ukrainian && !ukName.isNullOrBlank()) ukName else name

    fun displayDescription(ukrainian: Boolean): String? =
        if (ukrainian && !ukDescription.isNullOrBlank()) ukDescription else description
}

@Serializable
data class MuscleActivation(
    val muscleGroupId: String,
    val name: String,
    val percent: Double,
)

data class MuscleCategory(val id: String, val name: String, val muscles: List<MuscleGroup>)

data class MuscleGroup(val id: String, val name: String)

/** What the create/edit exercise form sends. */
data class ExerciseInput(
    val name: String,
    val type: ExerciseType,
    val description: String?,
    val muscleGroupIds: List<String>,
    val icon: String? = null,
    val activationPercents: Map<String, Int> = emptyMap(),
    /** Preserve server-applied generation results unless the icon was explicitly edited. */
    val preserveIcon: Boolean = false,
)
