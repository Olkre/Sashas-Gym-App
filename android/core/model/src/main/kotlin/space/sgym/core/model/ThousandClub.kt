package space.sgym.core.model

import kotlinx.serialization.Serializable

@Serializable
enum class ThousandClubLift(val wire: String, val title: String) {
    SQUAT("squat", "Squat"),
    BENCH("bench", "Bench Press"),
    DEADLIFT("deadlift", "Deadlift");

    companion object {
        fun fromWire(value: String): ThousandClubLift? = entries.firstOrNull { it.wire == value }
    }
}

@Serializable
data class ThousandClubLiftStats(
    val lift: String,
    val exerciseId: String? = null,
    val exerciseName: String? = null,
    val recordedLb: Double? = null,
    val recordedReps: Int? = null,
    val estimatedLb: Double? = null,
    val volumeWeightLb: Double? = null,
    val volumeReps: Int? = null,
)

@Serializable
data class ThousandClubData(
    val goalLb: Double = 1000.0,
    val lifts: List<ThousandClubLiftStats> = emptyList(),
    val recordedTotalLb: Double? = null,
    val estimatedTotalLb: Double? = null,
)

@Serializable
data class ThousandClubRanking(val userId: String, val name: String, val totalLb: Double, val isSelf: Boolean)
