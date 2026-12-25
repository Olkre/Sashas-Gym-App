package space.sgym.core.data.wire

import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import space.sgym.core.model.BestSet
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseLog
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.LoggedSet
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.MuscleActivation
import space.sgym.core.model.MuscleCategory
import space.sgym.core.model.MuscleGroup
import space.sgym.core.model.ProgressEntry
import space.sgym.core.model.RecentExercise
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.User
import space.sgym.core.model.WorkoutSession
import space.sgym.core.model.WorkoutSummary

// Wire shapes of the Convex functions this app reads. Keep them in step with
// convex/*.ts. Unknown fields are ignored, so the server can add fields
// without breaking older builds. Convex numbers are float64, hence Double.

private fun millis(value: Double) = Instant.ofEpochMilli(value.toLong())

// exercises:listAllExercisesWithCategoriesAndActivations
@Serializable
internal data class UkrainianTranslationDto(
    val name: String? = null,
    val description: String? = null,
)

@Serializable
internal data class CatalogExerciseDto(
    val id: String,
    val name: String,
    val exerciseType: String? = null,
    val description: String? = null,
    val ukrainian: UkrainianTranslationDto? = null,
    val icon: String? = null,
    val isArchived: Boolean = false,
    val categories: List<String> = emptyList(),
    val muscleActivations: List<CatalogActivationDto> = emptyList(),
) {
    fun toModel() = Exercise(
        id = id,
        name = name,
        type = ExerciseType.fromWire(exerciseType),
        description = description,
        icon = icon,
        categories = categories,
        muscles = muscleActivations.map { MuscleActivation(it.muscleGroupId, it.muscleName, it.activationPercent) },
        isArchived = isArchived,
        ukName = ukrainian?.name,
        ukDescription = ukrainian?.description,
    )
}

@Serializable
internal data class CatalogActivationDto(
    val muscleGroupId: String,
    val muscleName: String,
    val activationPercent: Double = 0.0,
)

// exercises:listMuscleGroupsForPicker
@Serializable
internal data class MuscleCategoryDto(val id: String, val name: String, val muscles: List<MuscleGroupDto> = emptyList()) {
    fun toModel() = MuscleCategory(id, name, muscles.map { MuscleGroup(it.id, it.name) })
}

@Serializable
internal data class MuscleGroupDto(val id: String, val name: String)

// exercises:createExercise returns the exercise document.
@Serializable
internal data class ExerciseDocDto(@SerialName("_id") val id: String)

// sessions:listMineSummaries
@Serializable
internal data class PaginatedSummaries(val page: List<SummaryDto> = emptyList(), val isDone: Boolean = true, val continueCursor: String? = null)

@Serializable
internal data class SummaryDto(
    val id: String,
    val title: String? = null,
    val startedAt: Double,
    val totalSets: Double = 0.0,
    val endedAt: Double? = null,
    val exercises: List<SummaryExerciseDto> = emptyList(),
    val topCategoryNames: List<String> = emptyList(),
) {
    fun toModel() = WorkoutSummary(
        id = id,
        title = title,
        startedAt = millis(startedAt),
        setCount = totalSets.toInt(),
        exerciseNames = exercises.map { it.exerciseName },
        endedAt = endedAt?.let(::millis),
        topCategoryNames = topCategoryNames,
        exercises = exercises.map { space.sgym.core.model.WorkoutSummaryExercise(it.exerciseName, it.exerciseType, it.icon, it.setCount.toInt()) },
        exerciseSetCounts = exercises.groupBy { it.exerciseName }.mapValues { (_, rows) -> rows.sumOf { it.setCount.toInt() } },
    )
}

@Serializable
internal data class SummaryExerciseDto(
    val exerciseName: String,
    val setCount: Double = 0.0,
    val exerciseType: String? = null,
    val icon: String? = null,
)

// sessions:getMineByIdWithSets
@Serializable
internal data class SessionDto(
    @SerialName("_id") val id: String,
    val title: String? = null,
    val status: String = "completed",
    val startedAt: Double,
    val endedAt: Double? = null,
    val imageUrl: String? = null,
    val exercises: List<SessionExerciseDto> = emptyList(),
) {
    fun toModel() = WorkoutSession(
        id = id,
        title = title,
        status = status,
        startedAt = millis(startedAt),
        endedAt = endedAt?.let(::millis),
        exercises = exercises.map { it.toModel() },
        imageUrl = imageUrl,
    )
}

@Serializable
internal data class SessionSetSuggestionDto(
    val suggestionId: String? = null,
    val reps: Double? = null,
    val weightLb: Double? = null,
    val durationMinutes: Double? = null,
    val distanceMiles: Double? = null,
    val durationSeconds: Double? = null,
    val effort: Double? = null,
    val quality: Double? = null,
    val source: String? = null,
) {
    fun toModel(kind: MetricsKind): space.sgym.core.model.LiveSetSuggestion? {
        val id = suggestionId ?: return null
        val metrics = SetMetrics(
            kind = kind,
            reps = reps?.toInt(),
            weightLb = weightLb,
            durationMinutes = durationMinutes,
            distanceMiles = distanceMiles,
            durationSeconds = durationSeconds?.toInt(),
            effort = effort,
            quality = quality,
        )
        return space.sgym.core.model.LiveSetSuggestion(id = id, metrics = metrics, source = source)
    }
}

@Serializable
internal data class SessionExerciseDto(
    @SerialName("_id") val id: String,
    val exerciseId: String,
    val exerciseName: String,
    val exerciseType: String? = null,
    val sets: List<SetDto> = emptyList(),
    val setSuggestions: List<SessionSetSuggestionDto> = emptyList(),
) {
    fun toModel(): ExerciseLog {
        val type = ExerciseType.fromWire(exerciseType)
        return ExerciseLog(
            sessionExerciseId = id,
            exerciseId = exerciseId,
            name = exerciseName,
            type = type,
            sets = sets.mapNotNull { set -> set.metrics.toModel()?.let { LoggedSet(set.id, set.clientSetId, it, set.notes) } },
            liveSetSuggestions = setSuggestions.mapNotNull { it.toModel(type.metricsKind) },
        )
    }
}

@Serializable
internal data class SetDto(
    @SerialName("_id") val id: String,
    val clientSetId: String? = null,
    val metrics: MetricsDto,
    val notes: String? = null,
)

/** Flattened `setMetricsValidator` union. */
@Serializable
internal data class MetricsDto(
    val kind: String,
    val reps: Double? = null,
    val weightLb: Double? = null,
    val durationMinutes: Double? = null,
    val distanceMiles: Double? = null,
    val durationSeconds: Double? = null,
    val effort: Double? = null,
    val quality: Double? = null,
) {
    fun toModel(): SetMetrics? {
        val kind = MetricsKind.fromWire(kind) ?: return null
        return SetMetrics(
            kind = kind,
            reps = reps?.toInt(),
            weightLb = weightLb,
            durationMinutes = durationMinutes,
            distanceMiles = distanceMiles,
            durationSeconds = durationSeconds?.toInt(),
            effort = effort,
            quality = quality,
        )
    }
}

// home:unfinishedSession
@Serializable
internal data class UnfinishedDto(val hasUnfinished: Boolean, val session: UnfinishedSessionDto? = null)

@Serializable
internal data class UnfinishedSessionDto(val id: String, val startedAt: Double)

// sessions:commitWorkoutSnapshot
@Serializable
internal data class CommitResultDto(val sessionId: String, val status: String)

// sessions:getExerciseProgress
@Serializable
internal data class ProgressDto(
    @SerialName("highest_weight") val highestWeight: BestDto? = null,
    val stats: StatsDto = StatsDto(),
    @SerialName("rep_history") val repHistory: List<HistoryEntryDto> = emptyList(),
    @SerialName("has_more_history") val hasMoreHistory: Boolean = false,
) {
    fun toModel() = ExerciseProgress(
        totalSessions = stats.totalSessions.toInt(),
        totalSets = stats.totalSets.toInt(),
        totalReps = stats.totalReps.toInt(),
        best = highestWeight?.toModel(),
        history = repHistory.map { entry ->
            ProgressEntry(entry.sessionId, Instant.parse(entry.date), entry.sets.mapNotNull { it.toMetrics() })
        },
        hasMoreHistory = hasMoreHistory,
    )
}

@Serializable
internal data class StatsDto(
    @SerialName("total_sessions") val totalSessions: Double = 0.0,
    @SerialName("total_sets") val totalSets: Double = 0.0,
    @SerialName("total_reps") val totalReps: Double = 0.0,
)

@Serializable
internal data class BestDto(
    val weight: Double = 0.0,
    val reps: Double = 0.0,
    val date: String,
    @SerialName("session_id") val sessionId: String,
    val metrics: MetricsDto? = null,
) {
    fun toModel() = BestSet(
        metrics = metrics?.toModel() ?: SetMetrics(MetricsKind.STRENGTH, reps = reps.toInt(), weightLb = weight),
        date = Instant.parse(date),
        sessionId = sessionId,
    )
}

@Serializable
internal data class HistoryEntryDto(
    @SerialName("session_id") val sessionId: String,
    val date: String,
    val sets: List<HistorySetDto> = emptyList(),
)

@Serializable
internal data class HistorySetDto(
    val reps: Double = 0.0,
    val weight: Double = 0.0,
    val metrics: MetricsDto? = null,
) {
    fun toMetrics(): SetMetrics? =
        metrics?.toModel() ?: SetMetrics(MetricsKind.STRENGTH, reps = reps.toInt(), weightLb = weight)
}

// home:calendarSummary
@Serializable
internal data class CalendarDto(
    val sessions: List<CalendarDayDto> = emptyList(),
    val streak: Double = 0.0,
    val totalSessions: Double = 0.0,
) {
    fun toModel() = CalendarSummary(
        workoutDays = sessions.associate { LocalDate.parse(it.date) to it.count.toInt() },
        streak = streak.toInt(),
        totalSessions = totalSessions.toInt(),
        sessionIds = sessions.filter { it.sessionIds.isNotEmpty() }.associate { LocalDate.parse(it.date) to it.sessionIds },
    )
}

@Serializable
internal data class CalendarDayDto(val date: String, val count: Double, val sessionIds: List<String> = emptyList())

// home:recentExercises
@Serializable
internal data class RecentExerciseDto(
    val id: String,
    val name: String,
    val icon: String? = null,
    val exerciseType: String? = null,
    val lastUsedAt: Double,
) {
    fun toModel() = RecentExercise(id, name, ExerciseType.fromWire(exerciseType), icon, millis(lastUsedAt))
}

// users:me
@Serializable
internal data class UserDto(
    @SerialName("_id") val id: String,
    val name: String? = null,
    val email: String? = null,
    val image: String? = null,
    val profileImageUrl: String? = null,
    val gender: String? = null,
    val isPrivate: Boolean = false,
) {
    fun toModel() = User(
        id = id,
        name = name,
        email = email,
        image = profileImageUrl ?: image,
        gender = gender,
        isPrivate = isPrivate,
    )
}

// home:recommendedToTrain
@Serializable
internal data class WeeklyTargetDto(
    val id: String,
    val name: String,
    val currentSets: Double = 0.0,
    val targetSets: Double = 0.0,
    val lastTrainedAt: Double? = null,
) {
    fun toModel() = space.sgym.core.model.WeeklyTarget(
        id = id,
        name = name,
        currentSets = currentSets.toInt(),
        targetSets = targetSets.toInt(),
        lastTrainedAt = lastTrainedAt?.let(::millis),
    )
}

// home:activityFeed
@Serializable
internal data class CommunityActivityDto(
    val id: String,
    val userId: String,
    val userName: String = "Someone",
    val userImageUrl: String? = null,
    val startedAt: Double,
    val durationMinutes: Double = 0.0,
    val exercisesCount: Double = 0.0,
    val setsCount: Double = 0.0,
    val streak: Double? = null,
    val isFriend: Boolean = false,
) {
    fun toModel() = space.sgym.core.model.CommunityActivity(
        id = id,
        userId = userId,
        userName = userName,
        userImageUrl = userImageUrl,
        startedAt = millis(startedAt),
        durationMinutes = durationMinutes.toInt(),
        exercisesCount = exercisesCount.toInt(),
        setsCount = setsCount.toInt(),
        streak = streak?.toInt(),
        isFriend = isFriend,
    )
}

// home:leaderboard
@Serializable
internal data class LeaderboardEntryDto(
    val userId: String,
    val userName: String = "Someone",
    val userImageUrl: String? = null,
    val sessionsCount: Double = 0.0,
    val setsCount: Double = 0.0,
    val streak: Double? = null,
    val rank: Double? = null,
    val isSelf: Boolean = false,
    val isFollowing: Boolean = false,
    val isFollowedBy: Boolean = false,
    val isFriend: Boolean = false,
) {
    fun toModel() = space.sgym.core.model.LeaderboardEntry(
        userId = userId,
        userName = userName,
        userImageUrl = userImageUrl,
        sessionsCount = sessionsCount.toInt(),
        setsCount = setsCount.toInt(),
        streak = streak?.toInt(),
        rank = rank?.toInt(),
        isSelf = isSelf,
        isFollowing = isFollowing,
        isFollowedBy = isFollowedBy,
        isFriend = isFriend,
    )
}

// home:muscleUsageSummary
@Serializable
internal data class MuscleUsageItemDto(
    val muscleGroupId: String? = null,
    val name: String,
    val sets: Double = 0.0,
    val activationWeightedSets: Double = sets,
    val exercises: List<MuscleUsageExerciseDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.MuscleUsageItem(
        name = name,
        sets = sets.toInt(),
        activationWeightedSets = activationWeightedSets,
        exercises = exercises.map { it.toModel() },
    )
}

@Serializable
internal data class MuscleUsageExerciseDto(
    val name: String,
    val sets: Double = 0.0,
) {
    fun toModel() = space.sgym.core.model.MuscleUsageExercise(
        name = name,
        sets = sets,
    )
}

// home:userProfileOverview
@Serializable
internal data class UserProfileOverviewDto(
    val userId: String,
    val name: String = "Someone",
    val email: String? = null,
    val imageUrl: String? = null,
    val gender: String? = null,
    val isSelf: Boolean = false,
    val isPrivate: Boolean = false,
    val isBlocked: Boolean = false,
    val isFollowing: Boolean = false,
    val isFollowedBy: Boolean = false,
    val isFriend: Boolean = false,
    val weeklySummary: CalendarDto = CalendarDto(),
    val weeklyMuscleUsage: List<MuscleUsageItemDto> = emptyList(),
    val recentSessions: List<MemberRecentSessionDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.UserProfileOverview(
        userId = userId,
        name = name,
        email = email,
        imageUrl = imageUrl,
        gender = gender,
        isSelf = isSelf,
        isPrivate = isPrivate,
        isBlocked = isBlocked,
        isFollowing = isFollowing,
        isFollowedBy = isFollowedBy,
        isFriend = isFriend,
        streak = weeklySummary.streak.toInt(),
        totalSessions = weeklySummary.totalSessions.toInt(),
        weeklyMuscleUsage = weeklyMuscleUsage.map { it.toModel() },
        recentSessions = recentSessions.map { it.toModel() },
    )
}

@Serializable
internal data class MemberRecentSessionDto(
    val id: String,
    val title: String? = null,
    val startedAt: Double,
    val totalSets: Double = 0.0,
    val exercises: List<MemberRecentSessionExerciseDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.MemberRecentSession(
        id = id,
        title = title,
        startedAt = millis(startedAt),
        totalSets = totalSets.toInt(),
        exerciseNames = exercises.map { it.name },
    )
}

@Serializable
internal data class MemberRecentSessionExerciseDto(
    val name: String,
    val setCount: Double = 0.0,
)

// mcp:listAccessTokens
@Serializable
internal data class MCPAccessTokenDto(
    @SerialName("_id") val id: String,
    val label: String = "MCP connection",
    val createdAt: Double,
    val expiresAt: Double,
) {
    fun toModel() = space.sgym.core.model.MCPAccessToken(
        id = id,
        label = label,
        createdAt = millis(createdAt),
        expiresAt = millis(expiresAt),
    )
}

// mcp:createAccessToken
@Serializable
internal data class CreatedMCPAccessTokenDto(
    val tokenId: String,
    val token: String,
    val expiresAt: Double,
) {
    fun toModel() = space.sgym.core.model.CreatedMCPAccessToken(
        tokenId = tokenId,
        token = token,
        expiresAt = millis(expiresAt),
    )
}

// Upload response from Convex storage POST
@Serializable
internal data class StorageUploadResponseDto(val storageId: String)

// thousandClub:getMine
@Serializable
internal data class ThousandClubDto(
    val goalLb: Double = 1000.0,
    val lifts: List<ThousandClubLiftStatsDto> = emptyList(),
    val recordedTotalLb: Double? = null,
    val estimatedTotalLb: Double? = null,
) {
    fun toModel() = space.sgym.core.model.ThousandClubData(
        goalLb = goalLb,
        lifts = lifts.map { it.toModel() },
        recordedTotalLb = recordedTotalLb,
        estimatedTotalLb = estimatedTotalLb,
    )
}

@Serializable
internal data class ThousandClubLiftStatsDto(
    val lift: String,
    val exerciseId: String? = null,
    val exerciseName: String? = null,
    val recordedLb: Double? = null,
    val recordedReps: Double? = null,
    val estimatedLb: Double? = null,
    val volumeWeightLb: Double? = null,
    val volumeReps: Double? = null,
) {
    fun toModel() = space.sgym.core.model.ThousandClubLiftStats(
        lift = lift,
        exerciseId = exerciseId,
        exerciseName = exerciseName,
        recordedLb = recordedLb,
        recordedReps = recordedReps?.toInt(),
        estimatedLb = estimatedLb,
        volumeWeightLb = volumeWeightLb,
        volumeReps = volumeReps?.toInt(),
    )
}

// users:listConnections
@Serializable
internal data class ConnectionsPageDto(
    val page: List<ConnectionUserDto> = emptyList(),
    val isDone: Boolean = true,
    val continueCursor: String? = null,
) {
    fun toModel() = space.sgym.core.model.ConnectionsPage(
        page = page.map { it.toModel() },
        isDone = isDone,
        continueCursor = continueCursor,
    )
}

@Serializable
internal data class ConnectionUserDto(
    val userId: String,
    val name: String,
    val imageUrl: String? = null,
    val isFollowing: Boolean = false,
    val isFollowedBy: Boolean = false,
) {
    fun toModel() = space.sgym.core.model.ConnectionUser(
        userId = userId,
        name = name,
        imageUrl = imageUrl,
        isFollowing = isFollowing,
        isFollowedBy = isFollowedBy,
    )
}

// plannedWorkouts:listMine & plannedWorkouts:upcomingForHome
@Serializable
internal data class PlannedExercisePreviewDto(
    val exerciseId: String? = null,
    val exerciseName: String,
    val sets: List<PlannedSetDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.PlannedExercise(
        exerciseName = exerciseName,
        sets = sets.map { it.toModel() },
        exerciseId = exerciseId,
    )
}

@Serializable
internal data class PlannedWorkoutSummaryDto(
    val id: String,
    val title: String,
    val scheduledFor: String? = null,
    val createdAt: Double,
    val exerciseCount: Double = 0.0,
    val targetCount: Double = 0.0,
    val plannedBy: String? = null,
    val createdInLibrary: Boolean = false,
    val exerciseNames: List<String> = emptyList(),
    val exercises: List<PlannedExercisePreviewDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.WorkoutPlanSummary(
        id = id,
        title = title,
        scheduledFor = scheduledFor,
        createdAt = createdAt.toLong(),
        exerciseCount = exerciseCount.toInt(),
        targetCount = targetCount.toInt(),
        plannedBy = plannedBy,
        createdInLibrary = createdInLibrary,
        exerciseNames = exerciseNames,
        exercises = exercises.map { it.toModel() },
    )
}

@Serializable
internal data class PlannedWorkoutPageDto(
    val page: List<PlannedWorkoutSummaryDto> = emptyList(),
    val isDone: Boolean = true,
    val continueCursor: String? = null,
)

@Serializable
internal data class PlanCoverageDto(
    val muscleId: String,
    val name: String,
    val directSets: Double = 0.0,
) {
    fun toModel() = space.sgym.core.model.WorkoutPlan.MuscleCoverage(muscleId, name, directSets)
}

// plannedWorkouts:getForLink
@Serializable
internal data class PlannedWorkoutDetailDto(
    val id: String,
    val title: String,
    val plannedBy: String = "AI agent",
    val userQuestion: String = "Plan a workout",
    val scheduledFor: String? = null,
    val comments: String? = null,
    val exercises: List<PlannedExerciseDto> = emptyList(),
    val createdAt: Double,
    val editVersion: Double = 0.0,
    val coverage: List<PlanCoverageDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.WorkoutPlan(
        id = id,
        title = title,
        plannedBy = plannedBy,
        userQuestion = userQuestion,
        scheduledFor = scheduledFor,
        comments = comments,
        exercises = exercises.map { it.toModel() },
        createdAt = createdAt.toLong(),
        editVersion = editVersion.toInt(),
        coverage = coverage.map { it.toModel() },
    )
}

@Serializable
internal data class PlannedExerciseDto(
    val exerciseName: String,
    val notes: String? = null,
    val sets: List<PlannedSetDto> = emptyList(),
    val exerciseId: String? = null,
    val planExerciseId: String? = null,
) {
    fun toModel() = space.sgym.core.model.PlannedExercise(
        exerciseName = exerciseName,
        notes = notes,
        sets = sets.map { it.toModel() },
        exerciseId = exerciseId,
        planExerciseId = planExerciseId,
    )
}

@Serializable
internal data class PlannedSetDto(
    val reps: Double? = null,
    val weightLb: Double? = null,
    val durationMinutes: Double? = null,
    val distanceMiles: Double? = null,
    val durationSeconds: Double? = null,
    val notes: String? = null,
    val repsMax: Double? = null,
    val role: String? = null,
    val targetId: String? = null,
) {
    fun toModel() = space.sgym.core.model.PlannedSet(
        reps = reps?.toInt(),
        weightLb = weightLb,
        durationMinutes = durationMinutes,
        distanceMiles = distanceMiles,
        durationSeconds = durationSeconds,
        notes = notes,
        repsMax = repsMax?.toInt(),
        warmup = role == "warmup",
        targetId = targetId,
    )
}

@Serializable
internal data class BlockedUserDto(
    val userId: String,
    val name: String,
    val email: String? = null,
    val imageUrl: String? = null,
    val blockedAt: Double = 0.0,
) {
    fun toModel() = space.sgym.core.model.BlockedUser(
        userId = userId,
        name = name,
        email = email,
        imageUrl = imageUrl,
        blockedAtMillis = blockedAt.toLong(),
    )
}

// sessions:recentExercisesFromOthers
@Serializable
internal data class OthersExerciseDto(
    val id: String,
    val name: String,
    val lastStartedAt: Double,
    val activeUserCount: Double = 0.0,
    val representativeUserName: String? = null,
    val activeUsers: List<OthersPersonDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.OthersExercise(
        id = id,
        name = name,
        lastStartedAt = millis(lastStartedAt),
        activeUserCount = activeUserCount.toInt(),
        representativeUserName = representativeUserName,
        activeUsers = activeUsers.map { space.sgym.core.model.OthersExercise.Person(it.name, it.imageUrl) },
    )
}

@Serializable
internal data class OthersPersonDto(val name: String = "", val imageUrl: String? = null)

// sessions:getExerciseOverview — only the leaderboard is read here; the
// catalog already carries the muscle activations.
@Serializable
internal data class ExerciseOverviewDto(val topPerformers: List<PerformerDto> = emptyList()) {
    fun leaderboard(): List<space.sgym.core.model.LeaderboardPerformer> =
        topPerformers.take(space.sgym.core.model.LeaderboardPerformer.LIMIT)
            .mapIndexed { index, performer -> performer.toModel(index + 1) }
}

@Serializable
internal data class PerformerDto(
    val rank: Double? = null,
    val userId: String,
    val userName: String = "",
    val userImageUrl: String? = null,
    val label: String = "",
    val kind: String? = null,
    val weightLb: Double? = null,
    val reps: Double? = null,
    val performedAt: Double,
    val isSelf: Boolean? = null,
) {
    fun toModel(position: Int) = space.sgym.core.model.LeaderboardPerformer(
        rank = rank?.toInt() ?: position,
        userId = userId,
        userName = userName,
        userImageUrl = userImageUrl,
        label = label,
        kind = kind,
        weightLb = weightLb,
        reps = reps,
        // Older rows stored seconds; iOS makes the same guess.
        performedAt = if (performedAt < 1_000_000_000_000.0) Instant.ofEpochSecond(performedAt.toLong()) else millis(performedAt),
        isSelf = isSelf == true,
    )
}

// home:weightProgress
@Serializable
internal data class BodyWeightProgressDto(val entries: List<BodyWeightEntryDto> = emptyList()) {
    fun toModel() = entries.map { space.sgym.core.model.BodyWeightEntry(it.id, it.weightLb, millis(it.recordedAt)) }
}

@Serializable
internal data class BodyWeightEntryDto(val id: String = "", val weightLb: Double, val recordedAt: Double)

// sessionCoach:nextExercise
@Serializable
internal data class NextExercisesDto(
    val anchorExerciseId: String? = null,
    val anchorUsualSets: Double = 3.0,
    val usualExerciseCount: Double? = null,
    val items: List<NextExerciseItemDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.NextExercises(
        anchorExerciseId = anchorExerciseId,
        anchorUsualSets = anchorUsualSets.toInt(),
        usualExerciseCount = usualExerciseCount?.toInt(),
        items = items.map { it.toModel() },
    )
}

@Serializable
internal data class NextExerciseItemDto(
    val exerciseId: String,
    val name: String,
    val exerciseType: String = "general",
    val icon: String? = null,
    val source: String = "habit",
    val isLive: Boolean = false,
    val afterExerciseId: String? = null,
    val afterExerciseName: String? = null,
    val weekday: Boolean = false,
    val muscleName: String? = null,
    val weekSets: Double? = null,
    val targetSets: Double? = null,
    val personName: String? = null,
    val performedAt: Double? = null,
    val athletes: Double? = null,
    val lastSets: String? = null,
) {
    fun toModel() = space.sgym.core.model.NextExercises.Item(
        exerciseId = exerciseId,
        name = name,
        exerciseType = exerciseType,
        icon = icon,
        source = source,
        isLive = isLive,
        afterExerciseId = afterExerciseId,
        afterExerciseName = afterExerciseName,
        weekday = weekday,
        muscleName = muscleName,
        weekSets = weekSets?.toInt(),
        targetSets = targetSets?.toInt(),
        personName = personName,
        performedAt = performedAt?.toLong(),
        athletes = athletes?.toInt(),
        lastSets = lastSets,
    )
}

// coachMemory:list
@Serializable
internal data class CoachMemoryEntryDto(
    val id: String,
    val kind: String,
    val text: String,
    val updatedAt: Double = 0.0,
) {
    fun toModel() = space.sgym.core.model.CoachMemoryEntry(
        id = id,
        kind = space.sgym.core.model.CoachMemoryKind.fromWire(kind),
        text = text,
        updatedAt = updatedAt.toLong(),
    )
}

@Serializable
internal data class CoachMemorySnapshotDto(
    val revision: Double = 0.0,
    val entries: List<CoachMemoryEntryDto> = emptyList(),
)

// coachMemory:trainingSetup
@Serializable
internal data class TrainingSetupSnapshotDto(
    val pending: Boolean = false,
    val answers: Map<String, String> = emptyMap(),
) {
    fun toModel() = space.sgym.core.model.TrainingSetupSnapshot(pending = pending, answers = answers)
}

// aiUsage:myWeeklyUsage
@Serializable
internal data class AIUsageDto(
    val periodStart: Double,
    val inputTokens: Double = 0.0,
    val outputTokens: Double = 0.0,
    val usedTokens: Double = 0.0,
    val requestCount: Double = 0.0,
    val weeklyLimit: Double = 10_000_000.0,
    val remainingTokens: Double = 10_000_000.0,
) {
    fun toModel() = space.sgym.core.model.AIUsageSummary(
        periodStartMillis = periodStart.toLong(),
        inputTokens = inputTokens.toLong(),
        outputTokens = outputTokens.toLong(),
        usedTokens = usedTokens.toLong(),
        requestCount = requestCount.toInt(),
        weeklyLimit = weeklyLimit.toLong(),
        remainingTokens = remainingTokens.toLong(),
    )
}

// users:getLinkedSignInOptions
@Serializable
internal data class LinkedSignInOptionsDto(
    val userEmail: String? = null,
    val passwordEmail: String? = null,
    val linkedEmail: String? = null,
    val supportsPasswordSignIn: Boolean = false,
    val supportsAppleSignIn: Boolean = false,
    val supportsGoogleSignIn: Boolean = false,
) {
    fun toModel() = space.sgym.core.model.LinkedSignInOptions(
        userEmail = userEmail,
        passwordEmail = passwordEmail,
        linkedEmail = linkedEmail,
        supportsPasswordSignIn = supportsPasswordSignIn,
        supportsAppleSignIn = supportsAppleSignIn,
        supportsGoogleSignIn = supportsGoogleSignIn,
    )
}

// home:weeklyCategoryActivity
@Serializable
internal data class WeeklyCategoryActivityDto(
    val categoryName: String = "",
    val sessions: List<WeeklyActivitySessionDto> = emptyList(),
    val lastExercise: WeeklyActivityLastExerciseDto? = null,
) {
    fun toModel() = space.sgym.core.model.WeeklyCategoryActivity(
        categoryName = categoryName,
        sessions = sessions.map { it.toModel() },
        lastExercise = lastExercise?.toModel(),
    )
}

@Serializable
internal data class WeeklyActivitySessionDto(
    val sessionId: String,
    val startedAt: Double,
    val title: String? = null,
    val exercises: List<WeeklyActivityExerciseDto> = emptyList(),
) {
    fun toModel() = space.sgym.core.model.WeeklyCategoryActivity.Session(
        sessionId = sessionId,
        startedAt = millis(startedAt),
        title = title,
        exercises = exercises.map { it.toModel() },
    )
}

@Serializable
internal data class WeeklyActivityExerciseDto(
    val exerciseName: String,
    val setCount: Double = 0.0,
    val exerciseType: String? = null,
    val icon: String? = null,
    val sets: List<MetricsDto> = emptyList(),
    val groupName: String? = null,
) {
    fun toModel() = space.sgym.core.model.WeeklyCategoryActivity.ExerciseRow(
        exerciseName = exerciseName,
        setCount = setCount.toInt(),
        exerciseType = ExerciseType.fromWire(exerciseType),
        icon = icon,
        sets = sets.mapNotNull { it.toModel() },
        groupName = groupName,
    )
}

@Serializable
internal data class WeeklyActivityLastExerciseDto(
    val exerciseName: String,
    val trainedAt: Double,
    val setCount: Double = 0.0,
) {
    fun toModel() = space.sgym.core.model.WeeklyCategoryActivity.LastExercise(
        exerciseName = exerciseName,
        trainedAt = millis(trainedAt),
        setCount = setCount.toInt(),
    )
}
