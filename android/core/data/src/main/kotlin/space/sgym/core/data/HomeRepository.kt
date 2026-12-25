package space.sgym.core.data

import dev.convex.android.ConvexClientWithAuth
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters
import java.time.ZoneId
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.JsonElement
import space.sgym.core.convex.AuthSession
import space.sgym.core.data.wire.BodyWeightProgressDto
import space.sgym.core.data.wire.CalendarDto
import space.sgym.core.data.wire.CommunityActivityDto
import space.sgym.core.data.wire.LeaderboardEntryDto
import space.sgym.core.data.wire.MuscleUsageItemDto
import space.sgym.core.data.wire.OthersExerciseDto
import space.sgym.core.data.wire.RecentExerciseDto
import space.sgym.core.data.wire.UserProfileOverviewDto
import space.sgym.core.data.wire.WeeklyTargetDto
import space.sgym.core.model.BodyWeightEntry
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.CommunityActivity
import space.sgym.core.model.LeaderboardEntry
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.OthersExercise
import space.sgym.core.model.RecentExercise
import space.sgym.core.model.UserProfileOverview
import space.sgym.core.model.WeeklyTarget

interface HomeRepository {
    /** Workout days over the last [days] days (iOS loads 180 for the month calendar). */
    fun observeCalendar(days: Int = 180): Flow<Result<CalendarSummary>>
    fun observeRecentExercises(limit: Int = 8): Flow<Result<List<RecentExercise>>>

    /** Every exercise done in the last [days] days, for the catalog's "today" / "3d" badges and recent-first order. */
    fun observeRecentExercisesWithin(days: Int): Flow<Result<List<RecentExercise>>> = observeRecentExercises(20)
    suspend fun reminderCalendar(): Result<Pair<CalendarSummary, Instant?>> = Result.failure(UnsupportedOperationException())
    suspend fun reminderTargets(): Result<List<WeeklyTarget>> = Result.failure(UnsupportedOperationException())
    fun observeWeeklyTargets(): Flow<Result<List<WeeklyTarget>>>
    fun observeMuscleUsageSummary(): Flow<Result<List<MuscleUsageItem>>>
    fun observeMuscleUsageForWeek(week: LocalDate): Flow<Result<List<MuscleUsageItem>>> = observeMuscleUsageSummary()
    fun observeActivityFeed(limit: Int = 20): Flow<Result<List<CommunityActivity>>>
    fun observeLeaderboard(): Flow<Result<List<LeaderboardEntry>>>
    fun observeUserProfile(userId: String): Flow<Result<UserProfileOverview>>

    /** Exercises in other people's live workouts started in the last [hours] hours (iOS "Others are doing"). */
    fun observeOthersDoing(hours: Int = 12, limit: Int = 12): Flow<Result<List<OthersExercise>>> =
        flowOf(Result.success(emptyList()))

    /** The account's latest [limit] body-weight measurements, oldest first (the server caps this at 180). */
    fun observeBodyWeight(limit: Int = 180): Flow<Result<List<BodyWeightEntry>>> = flowOf(Result.success(emptyList()))
    suspend fun addBodyWeight(weightLb: Double, recordedAt: Instant): Result<Unit> =
        Result.failure(UnsupportedOperationException())
    suspend fun deleteBodyWeight(entryId: String): Result<Unit> = Result.failure(UnsupportedOperationException())
    suspend fun setFollowing(userId: String, follow: Boolean): Result<Unit>
    suspend fun blockUser(userId: String): Result<Unit>
    suspend fun unblockUser(userId: String): Result<Unit>

    suspend fun nextExercises(
        sessionId: String? = null,
        workoutExerciseIds: List<String> = emptyList(),
        afterExerciseId: String? = null,
        excludeExerciseIds: List<String> = emptyList(),
        utcOffsetMinutes: Int = java.time.ZonedDateTime.now().offset.totalSeconds / 60,
        limit: Int = 4,
    ): Result<space.sgym.core.model.NextExercises> = Result.success(space.sgym.core.model.NextExercises())

    suspend fun weeklyCategoryActivity(categoryName: String): Result<space.sgym.core.model.WeeklyCategoryActivity?> =
        Result.success(null)
}

@Singleton
internal class ConvexHomeRepository @Inject constructor(
    private val client: ConvexClientWithAuth<AuthSession>,
    private val cache: HomeReadCache,
) : HomeRepository {

    private val timeZone: String get() = ZoneId.systemDefault().id
    private val currentWeek: String get() = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.SUNDAY)).toString()

    override fun observeCalendar(days: Int): Flow<Result<CalendarSummary>> =
        cache.observe<CalendarDto>(
            "home:calendarSummary",
            mapOf("days" to days.toDouble(), "timeZone" to timeZone),
        ).map { it.map(CalendarDto::toModel) }

    override fun observeRecentExercises(limit: Int): Flow<Result<List<RecentExercise>>> =
        cache.observe<List<RecentExerciseDto>>("home:recentExercises", mapOf("limit" to limit.toDouble()))
            .map { result -> result.map { list -> list.map { it.toModel() } } }

    override fun observeRecentExercisesWithin(days: Int): Flow<Result<List<RecentExercise>>> =
        client.subscribe<List<RecentExerciseDto>>("home:recentExercises", mapOf("days" to days.toDouble()))
            .map { result -> result.map { list -> list.map { it.toModel() } } }

    override suspend fun reminderCalendar(): Result<Pair<CalendarSummary, Instant?>> = runCatching {
        val calendar = client.queryOnce<CalendarDto>(
            "home:calendarSummary", mapOf("days" to 180.0, "timeZone" to timeZone),
        ).toModel()
        val unfinished = client.queryOnce<space.sgym.core.data.wire.UnfinishedDto>("home:unfinishedSession")
        calendar to unfinished.session?.startedAt?.let { Instant.ofEpochMilli(it.toLong()) }
    }

    override suspend fun reminderTargets(): Result<List<WeeklyTarget>> = runCatching {
        client.queryOnce<List<WeeklyTargetDto>>("home:recommendedToTrain", mapOf("timeZone" to timeZone))
            .map { it.toModel() }
    }

    override fun observeWeeklyTargets(): Flow<Result<List<WeeklyTarget>>> =
        cache.observe<List<WeeklyTargetDto>>("home:recommendedToTrain", mapOf("timeZone" to timeZone), period = currentWeek)
            .map { result -> result.map { list -> list.map { it.toModel() } } }

    override fun observeMuscleUsageSummary(): Flow<Result<List<MuscleUsageItem>>> =
        cache.observe<List<MuscleUsageItemDto>>("home:muscleUsageSummary", mapOf("timeZone" to timeZone), period = currentWeek)
            .map { result -> result.map { list -> list.map { it.toModel() } } }

    override fun observeMuscleUsageForWeek(week: LocalDate): Flow<Result<List<MuscleUsageItem>>> {
        val zone = ZoneId.systemDefault()
        return client.subscribe<List<MuscleUsageItemDto>>(
            "home:muscleUsageSummary",
            mapOf("timeZone" to zone.id, "weekAnchor" to week.atStartOfDay(zone).toInstant().toEpochMilli().toDouble()),
        ).map { result -> result.map { list -> list.map { it.toModel() } } }
    }

    override fun observeActivityFeed(limit: Int): Flow<Result<List<CommunityActivity>>> =
        client.subscribe<List<CommunityActivityDto>>(
            "home:activityFeed",
            mapOf("limit" to limit.toDouble(), "timeZone" to timeZone),
        ).map { result -> result.map { list -> list.map { it.toModel() } } }

    override fun observeLeaderboard(): Flow<Result<List<LeaderboardEntry>>> =
        client.subscribe<List<LeaderboardEntryDto>>("home:leaderboard")
            .map { result -> result.map { list -> list.map { it.toModel() } } }

    override fun observeUserProfile(userId: String): Flow<Result<UserProfileOverview>> =
        client.subscribe<UserProfileOverviewDto>(
            "home:userProfileOverview",
            mapOf("userId" to userId, "timeZone" to timeZone),
        ).map { result -> result.map { it.toModel() } }

    override fun observeOthersDoing(hours: Int, limit: Int): Flow<Result<List<OthersExercise>>> =
        client.subscribe<List<OthersExerciseDto>>(
            "sessions:recentExercisesFromOthers",
            mapOf("hours" to hours.toDouble(), "limit" to limit.toDouble()),
        ).map { result -> result.map { list -> list.map { it.toModel() } } }

    override fun observeBodyWeight(limit: Int): Flow<Result<List<BodyWeightEntry>>> =
        cache.observe<BodyWeightProgressDto>("home:weightProgress", mapOf("limit" to limit.toDouble()))
            .map { result -> result.map { it.toModel() } }

    override suspend fun addBodyWeight(weightLb: Double, recordedAt: Instant): Result<Unit> = runCatching {
        client.mutation<JsonElement?>(
            "home:addWeightEntry",
            mapOf("weightLb" to weightLb, "recordedAt" to recordedAt.toEpochMilli().toDouble()),
        )
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't save the measurement."), it) }

    override suspend fun deleteBodyWeight(entryId: String): Result<Unit> = runCatching {
        client.mutation<JsonElement?>("home:deleteWeightEntry", mapOf("entryId" to entryId))
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't delete the measurement."), it) }

    override suspend fun setFollowing(userId: String, follow: Boolean): Result<Unit> = runCatching {
        client.mutation<JsonElement?>(if (follow) "users:followUser" else "users:unfollowUser", mapOf("userId" to userId))
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't update who you follow."), it) }

    override suspend fun blockUser(userId: String): Result<Unit> = runCatching {
        client.mutation<JsonElement?>("users:blockUser", mapOf("userId" to userId))
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't block user."), it) }

    override suspend fun unblockUser(userId: String): Result<Unit> = runCatching {
        client.mutation<JsonElement?>("users:unblockUser", mapOf("userId" to userId))
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't unblock user."), it) }

    override suspend fun nextExercises(
        sessionId: String?,
        workoutExerciseIds: List<String>,
        afterExerciseId: String?,
        excludeExerciseIds: List<String>,
        utcOffsetMinutes: Int,
        limit: Int,
    ): Result<space.sgym.core.model.NextExercises> = runCatching {
        val args = buildMap<String, Any> {
            sessionId?.let { put("sessionId", it) }
            put("workoutExerciseIds", workoutExerciseIds)
            afterExerciseId?.let { put("afterExerciseId", it) }
            if (excludeExerciseIds.isNotEmpty()) put("excludeExerciseIds", excludeExerciseIds)
            put("utcOffsetMinutes", utcOffsetMinutes.toDouble())
            put("limit", limit.toDouble())
        }
        client.queryOnce<space.sgym.core.data.wire.NextExercisesDto>("sessionCoach:nextExercise", args).toModel()
    }

    override suspend fun weeklyCategoryActivity(categoryName: String): Result<space.sgym.core.model.WeeklyCategoryActivity?> = runCatching {
        client.queryOnce<space.sgym.core.data.wire.WeeklyCategoryActivityDto?>(
            "home:weeklyCategoryActivity",
            mapOf("categoryName" to categoryName, "timeZone" to timeZone),
        )?.toModel()
    }
}
