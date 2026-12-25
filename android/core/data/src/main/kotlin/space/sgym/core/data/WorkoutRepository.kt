package space.sgym.core.data

import dev.convex.android.ConvexClientWithAuth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import space.sgym.core.convex.AuthSession
import space.sgym.core.data.wire.PaginatedSummaries
import space.sgym.core.data.wire.PlannedWorkoutDetailDto
import space.sgym.core.data.wire.PlannedWorkoutPageDto
import space.sgym.core.data.wire.SessionDto
import space.sgym.core.model.WorkoutPlan
import space.sgym.core.model.WorkoutPlanSummary
import space.sgym.core.model.WorkoutSession
import space.sgym.core.model.WorkoutSummary

@Serializable
data class WorkoutImportPreview(val unit: String, val workouts: List<Workout>) {
    @Serializable
    data class Workout(
        val title: String,
        val startedAt: Double,
        val setCount: Int,
        val duplicate: Boolean,
        val exercises: List<Exercise>,
        val payload: String?,
    )

    @Serializable
    data class Exercise(val name: String, val match: String?)
}

/** Finished workouts: the history list and session details, plus saved plans. */
interface WorkoutRepository {
    data class Page(val sessions: List<WorkoutSummary>, val isDone: Boolean)

    /** Newest first. Raise [limit] to load more; the query stays live. */
    fun observeHistory(limit: Int): Flow<Result<Page>>
    fun observeRecentHistory(limit: Int): Flow<Result<Page>> = observeHistory(limit)
    suspend fun yearHistory(year: Int, zone: java.time.ZoneId): Result<space.sgym.core.model.YearHistory> =
        Result.failure(UnsupportedOperationException("Year history unavailable"))
    fun observeSession(id: String): Flow<Result<WorkoutSession?>>
    suspend fun deleteSession(id: String): Result<Unit>

    fun observePlans(limit: Int): Flow<Result<List<WorkoutPlanSummary>>>
    fun observeUpcomingPlans(limit: Int = 5, today: String = java.time.LocalDate.now().toString()): Flow<Result<List<WorkoutPlanSummary>>> =
        kotlinx.coroutines.flow.flowOf(Result.success(emptyList()))
    suspend fun getPlan(planId: String): Result<WorkoutPlan?>

    suspend fun savePlanFromLibrary(
        plannedWorkoutId: String? = null,
        expectedVersion: Int? = null,
        title: String,
        comments: String,
        exercises: List<space.sgym.core.model.PlannedExercise>,
    ): Result<String> = Result.failure(UnsupportedOperationException("Plan saving unavailable"))

    suspend fun updatePlanExercises(
        plannedWorkoutId: String,
        exercises: List<space.sgym.core.model.PlannedExercise>,
    ): Result<Unit> = Result.failure(UnsupportedOperationException("Plan editing unavailable"))

    suspend fun exportAllSessions(): Result<List<WorkoutSession>> =
        Result.failure(UnsupportedOperationException("Export unavailable"))

    suspend fun previewWorkoutImport(text: String, csvTimeZone: String): WorkoutImportPreview =
        throw UnsupportedOperationException("Workout import unavailable")

    suspend fun saveWorkoutImport(payload: String): Boolean =
        throw UnsupportedOperationException("Workout import unavailable")

    /** The newest saved plan from the last few days that hasn't been started or dismissed (iOS plan card). */
    suspend fun suggestedPlan(): Result<WorkoutPlan?> = Result.success(null)

    /** "Plan this session": Coach plans from goals, weekly targets and recent workouts, and saves it. */
    suspend fun generateSessionPlan(timeZone: String): Result<WorkoutPlan> =
        Result.failure(UnsupportedOperationException("Planning unavailable"))

    /** "Adjust" on the plan card: Coach revises the plan in place from a short request. */
    suspend fun adjustPlan(planId: String, request: String, timeZone: String): Result<WorkoutPlan> =
        Result.failure(UnsupportedOperationException("Planning unavailable"))

    /** Stops suggesting the plan on the workout screen; it stays in the plan library. */
    suspend fun archivePlan(planId: String): Result<Unit> = Result.success(Unit)

    suspend fun deletePlan(planId: String, deletionToken: String): Result<Unit> =
        Result.failure(UnsupportedOperationException("Plan deletion unavailable"))

    suspend fun restorePlan(planId: String, deletionToken: String): Result<Unit> =
        Result.failure(UnsupportedOperationException("Plan restoration unavailable"))
}

@Singleton
internal class ConvexWorkoutRepository @Inject constructor(
    private val client: ConvexClientWithAuth<AuthSession>,
    private val cache: HomeReadCache,
) : WorkoutRepository {

    override suspend fun previewWorkoutImport(text: String, csvTimeZone: String): WorkoutImportPreview =
        client.queryOnce("workoutImport:preview", mapOf("text" to text, "csvTimeZone" to csvTimeZone))

    override suspend fun saveWorkoutImport(payload: String): Boolean =
        client.mutation<Boolean>("workoutImport:save", mapOf("payload" to payload))

    override fun observeHistory(limit: Int): Flow<Result<WorkoutRepository.Page>> =
        observeHistory(limit, cached = false)

    override fun observeRecentHistory(limit: Int): Flow<Result<WorkoutRepository.Page>> =
        observeHistory(limit, cached = true)

    private fun observeHistory(limit: Int, cached: Boolean): Flow<Result<WorkoutRepository.Page>> {
        val name = "sessions:listMineSummaries"
        val args = mapOf("paginationOpts" to mapOf("numItems" to limit.toDouble(), "cursor" to null))
        val pages = if (cached) cache.observe<PaginatedSummaries>(name, args)
        else client.subscribe<PaginatedSummaries>(name, args)
        return pages.map { result ->
            result.map { page -> WorkoutRepository.Page(page.page.map { it.toModel() }, page.isDone) }
        }
    }

    override suspend fun yearHistory(year: Int, zone: java.time.ZoneId): Result<space.sgym.core.model.YearHistory> = runCatching {
        val start = java.time.LocalDate.of(year, 1, 1).atStartOfDay(zone).toInstant()
        val end = java.time.LocalDate.of(year + 1, 1, 1).atStartOfDay(zone).toInstant()
        val rows = mutableListOf<WorkoutSummary>()
        var cursor: String? = null
        var complete = false
        for (pageIndex in 0 until 8) {
            val page = client.queryOnce<PaginatedSummaries>("sessions:listMineSummaries", mapOf(
                "paginationOpts" to mapOf("numItems" to 100.0, "cursor" to cursor),
            ))
            val sessions = page.page.map { it.toModel() }
            rows += sessions.filter { !it.startedAt.isBefore(start) && it.startedAt.isBefore(end) }
            if (page.isDone || sessions.any { it.startedAt.isBefore(start) }) {
                complete = true
                break
            }
            val next = page.continueCursor
            if (next == null || next == cursor) break
            cursor = next
        }
        space.sgym.core.model.YearHistory(rows.distinctBy { it.id }, complete)
    }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }

    override fun observeSession(id: String): Flow<Result<WorkoutSession?>> =
        client.subscribe<SessionDto?>("sessions:getMineByIdWithSets", mapOf("sessionId" to id))
            .map { result -> result.map { it?.toModel() } }

    override suspend fun deleteSession(id: String): Result<Unit> = runCatching {
        client.mutation<JsonElement?>("sessions:deleteSession", mapOf("sessionId" to id))
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't delete the workout."), it) }

    override fun observePlans(limit: Int): Flow<Result<List<WorkoutPlanSummary>>> =
        client.subscribe<PlannedWorkoutPageDto>(
            "plannedWorkouts:listMine",
            mapOf("paginationOpts" to mapOf("numItems" to limit.toDouble(), "cursor" to null)),
        ).map { result ->
            result.map { page -> page.page.map { it.toModel() } }
        }

    override fun observeUpcomingPlans(limit: Int, today: String): Flow<Result<List<WorkoutPlanSummary>>> =
        cache.observe<List<space.sgym.core.data.wire.PlannedWorkoutSummaryDto>>(
            "plannedWorkouts:upcomingForHome",
            mapOf("limit" to limit.toDouble(), "today" to today),
            slot = "upcomingPlans:$limit",
            period = today,
        ).map { result ->
            result.map { list -> list.map { it.toModel() } }
        }

    override suspend fun getPlan(planId: String): Result<WorkoutPlan?> = runCatching {
        client.queryOnce<PlannedWorkoutDetailDto?>("plannedWorkouts:getForLink", mapOf("plannedWorkoutId" to planId))?.toModel()
    }

    override suspend fun savePlanFromLibrary(
        plannedWorkoutId: String?,
        expectedVersion: Int?,
        title: String,
        comments: String,
        exercises: List<space.sgym.core.model.PlannedExercise>,
    ): Result<String> = runCatching {
        val args = buildMap<String, Any> {
            plannedWorkoutId?.let { put("plannedWorkoutId", it) }
            expectedVersion?.let { put("expectedVersion", it.toDouble()) }
            put("title", title)
            put("comments", comments)
            put("exercises", exercises.toPlannedExerciseArgs())
        }
        client.mutation<String>("plannedWorkouts:saveFromLibrary", args)
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't save the workout plan."), it) }

    override suspend fun updatePlanExercises(
        plannedWorkoutId: String,
        exercises: List<space.sgym.core.model.PlannedExercise>,
    ): Result<Unit> = runCatching {
        client.mutation<JsonElement?>(
            "plannedWorkouts:updateMine",
            mapOf("plannedWorkoutId" to plannedWorkoutId, "exercises" to exercises.toPlannedExerciseArgs()),
        )
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't update the workout plan."), it) }

    override suspend fun exportAllSessions(): Result<List<WorkoutSession>> = runCatching {
        val ids = mutableListOf<String>()
        var cursor: String? = null
        while (true) {
            val page = client.queryOnce<PaginatedSummaries>(
                "sessions:listMineSummaries",
                mapOf("paginationOpts" to mapOf("numItems" to 100.0, "cursor" to cursor)),
            )
            ids += page.page.map { it.id }
            if (page.isDone || page.page.isEmpty()) break
            val next = page.continueCursor
            if (next.isNullOrBlank() || next == cursor) break
            cursor = next
        }
        val sessions = mutableListOf<WorkoutSession>()
        for (id in ids) {
            val session = runCatching {
                client.queryOnce<SessionDto?>("sessions:getMineByIdWithSets", mapOf("sessionId" to id))?.toModel()
            }.getOrNull()
            if (session != null) sessions += session
        }
        sessions.sortedByDescending { it.startedAt }
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't export workouts."), it) }

    private fun List<space.sgym.core.model.PlannedExercise>.toPlannedExerciseArgs(): List<Map<String, Any>> = map { ex ->
        buildMap {
            put("exerciseName", ex.exerciseName)
            ex.exerciseId?.let { put("exerciseId", it) }
            ex.planExerciseId?.let { put("planExerciseId", it) }
            ex.notes?.trim()?.takeIf { it.isNotEmpty() }?.let { put("notes", it) }
            put("sets", ex.sets.map { set ->
                buildMap<String, Any> {
                    set.reps?.let { put("reps", it.toDouble()) }
                    set.repsMax?.let { put("repsMax", it.toDouble()) }
                    set.weightLb?.let { put("weightLb", it) }
                    set.durationMinutes?.let { put("durationMinutes", it) }
                    set.durationSeconds?.let { put("durationSeconds", it) }
                    set.distanceMiles?.let { put("distanceMiles", it) }
                    set.notes?.trim()?.takeIf { it.isNotEmpty() }?.let { put("notes", it) }
                    if (set.warmup) put("role", "warmup")
                    set.targetId?.let { put("targetId", it) }
                }
            })
        }
    }

    override suspend fun suggestedPlan(): Result<WorkoutPlan?> = runCatching {
        client.queryOnce<PlannedWorkoutDetailDto?>("plannedWorkouts:suggestedForSession", emptyMap())?.toModel()
    }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }

    override suspend fun generateSessionPlan(timeZone: String): Result<WorkoutPlan> = runCatching {
        client.action<PlannedWorkoutDetailDto>("sessionPlanner:generateForSession", mapOf("timeZone" to timeZone)).toModel()
    }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }
        .recoverCatching { throw IllegalStateException(it.userMessage("Couldn't plan this session. Try again."), it) }

    override suspend fun adjustPlan(planId: String, request: String, timeZone: String): Result<WorkoutPlan> = runCatching {
        client.action<PlannedWorkoutDetailDto>(
            "sessionPlanner:adjustPlan",
            mapOf("plannedWorkoutId" to planId, "request" to request, "timeZone" to timeZone),
        ).toModel()
    }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }
        .recoverCatching { throw IllegalStateException(it.userMessage("Couldn't adjust the plan. Try again."), it) }

    override suspend fun archivePlan(planId: String): Result<Unit> = runCatching {
        client.mutation<JsonElement?>("plannedWorkouts:archiveMine", mapOf("plannedWorkoutId" to planId))
        Unit
    }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }
        .recoverCatching { throw IllegalStateException(it.userMessage("Couldn't dismiss the plan."), it) }

    override suspend fun deletePlan(planId: String, deletionToken: String): Result<Unit> =
        changePlanDeletion("plannedWorkouts:deleteMine", planId, deletionToken)

    override suspend fun restorePlan(planId: String, deletionToken: String): Result<Unit> =
        changePlanDeletion("plannedWorkouts:restoreMine", planId, deletionToken)

    private suspend fun changePlanDeletion(path: String, planId: String, deletionToken: String): Result<Unit> = runCatching {
        client.mutation<JsonElement?>(path, mapOf("plannedWorkoutId" to planId, "deletionToken" to deletionToken))
        Unit
    }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }
}
