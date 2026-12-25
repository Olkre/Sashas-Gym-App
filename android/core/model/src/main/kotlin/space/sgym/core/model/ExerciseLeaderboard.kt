package space.sgym.core.model

import java.time.Instant

/**
 * One of an exercise's best performances, from `sessions:getExerciseOverview`'s `topPerformers`
 * (iOS `ExerciseOverview.Performer`, SGym's `ExerciseLeaderboardCard`).
 */
data class LeaderboardPerformer(
    val rank: Int,
    val userId: String,
    val userName: String,
    val userImageUrl: String?,
    /** The server's own wording, used for anything that isn't reps at a weight. */
    val label: String,
    val kind: String?,
    val weightLb: Double?,
    val reps: Double?,
    val performedAt: Instant,
    val isSelf: Boolean,
) {
    /** "8 @ 100 kg" for weighted strength sets, otherwise the server label. */
    fun performance(unit: WeightUnit): String {
        if (kind == "strength" && reps != null && weightLb != null) {
            return "${reps.trimmed()} @ ${unit.format(weightLb)}"
        }
        return label
    }

    /** Podium colors for the first three ranks; null means the plain badge. */
    val podium: Podium?
        get() = when (rank) {
            1 -> Podium.GOLD
            2 -> Podium.SILVER
            3 -> Podium.BRONZE
            else -> null
        }

    enum class Podium { GOLD, SILVER, BRONZE }

    companion object {
        /** Up to ten rows, as on iOS. A missing rank falls back to the row's position. */
        const val LIMIT = 10
    }
}
