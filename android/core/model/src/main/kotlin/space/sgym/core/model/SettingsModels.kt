package space.sgym.core.model

import java.time.Instant

enum class AppLanguage(val wire: String, val label: String, val tag: String?) {
    SYSTEM("system", "System default", null),
    ENGLISH("english", "English", "en"),
    UKRAINIAN("ukrainian", "Українська", "uk");

    companion object {
        fun fromWire(value: String?): AppLanguage =
            entries.firstOrNull { it.wire == value } ?: SYSTEM
    }
}

enum class DataEnvironment(val wire: String, val title: String) {
    PRODUCTION("production", "Production"),
    TEST("test", "Test");

    companion object {
        fun fromWire(value: String?): DataEnvironment =
            entries.firstOrNull { it.wire == value } ?: PRODUCTION
    }
}

enum class CoachMemoryKind(val wire: String, val label: String) {
    REASON("reason", "Training reason"),
    PREFERENCE("preference", "Preference"),
    CONSTRAINT("constraint", "Training constraint");

    companion object {
        fun fromWire(value: String?): CoachMemoryKind =
            entries.firstOrNull { it.wire == value } ?: PREFERENCE
    }
}

data class CoachMemoryEntry(
    val id: String,
    val kind: CoachMemoryKind,
    val text: String,
    val updatedAt: Long = 0L,
)

data class TrainingSetupSnapshot(
    val pending: Boolean = false,
    val answers: Map<String, String> = emptyMap(),
)

data class AIUsageSummary(
    val periodStartMillis: Long,
    val inputTokens: Long,
    val outputTokens: Long,
    val usedTokens: Long,
    val requestCount: Int,
    val weeklyLimit: Long,
    val remainingTokens: Long,
)

data class LinkedSignInOptions(
    val userEmail: String?,
    val passwordEmail: String?,
    val linkedEmail: String?,
    val supportsPasswordSignIn: Boolean,
    val supportsAppleSignIn: Boolean,
    val supportsGoogleSignIn: Boolean,
)

data class WeeklyCategoryActivity(
    val categoryName: String,
    val sessions: List<Session>,
    val lastExercise: LastExercise? = null,
) {
    data class Session(
        val sessionId: String,
        val startedAt: Instant,
        val title: String?,
        val exercises: List<ExerciseRow>,
    )

    data class ExerciseRow(
        val exerciseName: String,
        val setCount: Int,
        val exerciseType: ExerciseType = ExerciseType.GENERAL,
        val icon: String? = null,
        val sets: List<SetMetrics> = emptyList(),
        val groupName: String? = null,
    )

    data class LastExercise(
        val exerciseName: String,
        val trainedAt: Instant,
        val setCount: Int,
    )
}
