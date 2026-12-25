package space.sgym.core.model

/**
 * `sessionCoach:nextExercise`: what to do next, from the user's habits, this week's gaps,
 * and followed people training now. Mirrors `ios/FastGym/NextExercises.swift`.
 */
data class NextExercises(
    val anchorExerciseId: String? = null,
    val anchorUsualSets: Int = 3,
    val usualExerciseCount: Int? = null,
    val items: List<Item> = emptyList(),
) {
    data class Item(
        val exerciseId: String,
        val name: String,
        val exerciseType: String,
        val icon: String? = null,
        val source: String,
        val isLive: Boolean = false,
        val afterExerciseId: String? = null,
        val afterExerciseName: String? = null,
        val weekday: Boolean = false,
        val muscleName: String? = null,
        val weekSets: Int? = null,
        val targetSets: Int? = null,
        val personName: String? = null,
        val performedAt: Long? = null,
        val athletes: Int? = null,
        val lastSets: String? = null,
    ) {
        fun reason(afterName: String? = null): String = when (source) {
            "habit" -> {
                val resolvedAfter = if (afterExerciseId != null) (afterName ?: afterExerciseName) else null
                if (resolvedAfter != null) "After $resolvedAfter" else "Your usual start"
            }
            "gap" -> "${muscleName.orEmpty()} · ${weekSets ?: 0} of ${targetSets ?: 0} sets"
            else -> if (!personName.isNullOrBlank()) "$personName · Training now" else "Training now"
        }
    }

    data class Strip(
        val items: List<Item>,
        val usualExerciseCount: Int? = null,
    )

    fun strip(
        exercises: List<Pair<String, Int>>,
        hidden: Set<String>,
        available: Set<String>,
        hasActiveSession: Boolean = false,
    ): Strip? {
        val inWorkout = exercises.map { it.first }.toSet()
        val shown = items.filter {
            (it.source != "others" || (hasActiveSession && it.isLive)) &&
                it.exerciseId !in inWorkout &&
                it.exerciseId !in hidden &&
                it.exerciseId in available
        }
        val last = exercises.lastOrNull()
            ?: return if (anchorExerciseId == null && shown.isNotEmpty()) Strip(shown, null) else null
        if (anchorExerciseId != last.first || last.second < anchorUsualSets) return null
        if (shown.isEmpty()) return null
        return Strip(
            items = shown,
            usualExerciseCount = usualExerciseCount?.takeIf { exercises.size >= it },
        )
    }
}
