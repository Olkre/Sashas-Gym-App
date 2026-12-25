package space.sgym.core.data

import dev.convex.android.ConvexClientWithAuth
import java.util.concurrent.atomic.AtomicBoolean
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import space.sgym.core.convex.AuthSession
import space.sgym.core.convex.di.ApplicationScope
import space.sgym.core.data.wire.CatalogExerciseDto
import space.sgym.core.data.wire.ExerciseDocDto
import space.sgym.core.data.wire.ExerciseOverviewDto
import space.sgym.core.data.wire.MuscleCategoryDto
import space.sgym.core.data.wire.ProgressDto
import space.sgym.core.database.ExerciseDao
import space.sgym.core.database.ExerciseEntity
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseInput
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.LeaderboardPerformer
import space.sgym.core.model.MuscleActivation
import space.sgym.core.model.MuscleCategory

interface ExerciseRepository {
    /** The full catalog from the on-device cache; kept fresh from Convex while the app runs. */
    fun observeExercises(): Flow<List<Exercise>>
    fun observeExercise(id: String): Flow<Exercise?>
    fun observeProgress(exerciseId: String, historyLimit: Int = 30): Flow<Result<ExerciseProgress?>>
    /** Up to ten best performances by anyone you can see (`sessions:getExerciseOverview`). */
    fun observeLeaderboard(exerciseId: String): Flow<Result<List<LeaderboardPerformer>>> =
        kotlinx.coroutines.flow.flowOf(Result.success(emptyList()))
    suspend fun lastSession(exerciseId: String): List<space.sgym.core.model.SetMetrics>
    suspend fun muscleCategories(): Result<List<MuscleCategory>>
    suspend fun create(input: ExerciseInput): Result<String>
    suspend fun update(id: String, input: ExerciseInput): Result<Unit>
}

@Singleton
internal class ConvexExerciseRepository @Inject constructor(
    private val client: ConvexClientWithAuth<AuthSession>,
    private val dao: ExerciseDao,
    private val json: Json,
    @ApplicationScope private val scope: CoroutineScope,
) : ExerciseRepository {

    private val syncing = AtomicBoolean(false)
    private val stringList = ListSerializer(String.serializer())
    private val muscleList = ListSerializer(MuscleActivation.serializer())

    override fun observeExercises(): Flow<List<Exercise>> =
        dao.observeAll().map { rows -> rows.map { it.toModel() } }.onStart { startCatalogSync() }

    override fun observeExercise(id: String): Flow<Exercise?> =
        dao.observe(id).map { it?.toModel() }.onStart { startCatalogSync() }

    override fun observeProgress(exerciseId: String, historyLimit: Int): Flow<Result<ExerciseProgress?>> =
        client.subscribe<ProgressDto?>(
            "sessions:getExerciseProgress",
            mapOf("exerciseId" to exerciseId, "historyLimit" to historyLimit.toDouble()),
        ).map { result -> result.map { it?.toModel() } }

    override fun observeLeaderboard(exerciseId: String): Flow<Result<List<LeaderboardPerformer>>> =
        client.subscribe<ExerciseOverviewDto?>("sessions:getExerciseOverview", mapOf("exerciseId" to exerciseId))
            .map { result -> result.map { it?.leaderboard().orEmpty() } }

    override suspend fun lastSession(exerciseId: String): List<space.sgym.core.model.SetMetrics> =
        runCatching {
            client.queryOnce<ProgressDto?>(
                "sessions:getExerciseProgress",
                mapOf("exerciseId" to exerciseId, "historyLimit" to 1.0),
                timeoutMs = 8_000,
            )?.toModel()?.history?.firstOrNull()?.sets.orEmpty()
        }.getOrDefault(emptyList())

    override suspend fun muscleCategories(): Result<List<MuscleCategory>> = runCatching {
        client.queryOnce<List<MuscleCategoryDto>>("exercises:listMuscleGroupsForPicker").map { it.toModel() }
    }

    override suspend fun create(input: ExerciseInput): Result<String> = runCatching {
        client.mutation<ExerciseDocDto>("exercises:createExercise", input.toExerciseArgs()).id
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't create the exercise."), it) }

    override suspend fun update(id: String, input: ExerciseInput): Result<Unit> = runCatching {
        client.mutation<kotlinx.serialization.json.JsonElement?>(
            "exercises:updateExercise",
            input.toExerciseArgs() + mapOf("exerciseId" to id, "preserveIcon" to input.preserveIcon),
        )
        Unit
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't save the exercise. The name may already exist."), it) }

    /** One live subscription for the process; the catalog query needs no sign-in. */
    private fun startCatalogSync() {
        if (!syncing.compareAndSet(false, true)) return
        scope.launch {
            client.subscribe<List<CatalogExerciseDto>>("exercises:listAllExercisesWithCategoriesAndActivations")
                .collect { result ->
                    result.getOrNull()?.let { list ->
                        dao.replaceAll(list.filterNot { it.isArchived }.map { it.toEntity() })
                    }
                }
            syncing.set(false)
        }
    }

    private fun CatalogExerciseDto.toEntity(): ExerciseEntity {
        val model = toModel()
        return ExerciseEntity(
            id = model.id,
            name = model.name,
            type = model.type.wire,
            description = model.description,
            icon = model.icon,
            categoriesJson = json.encodeToString(stringList, model.categories),
            musclesJson = json.encodeToString(muscleList, model.muscles),
            ukName = model.ukName,
            ukDescription = model.ukDescription,
        )
    }

    private fun ExerciseEntity.toModel() = Exercise(
        id = id,
        name = name,
        type = ExerciseType.fromWire(type),
        description = description,
        icon = icon,
        categories = json.decodeFromString(stringList, categoriesJson),
        muscles = json.decodeFromString(muscleList, musclesJson),
        ukName = ukName,
        ukDescription = ukDescription,
    )

    private companion object {
        const val HISTORY_LIMIT = 30.0
    }
}

internal fun ExerciseInput.toExerciseArgs(): Map<String, Any> = buildMap {
        put("name", name.trim())
        put("exerciseType", type.wire)
        description?.trim()?.takeIf { it.isNotEmpty() }?.let { put("description", it) }
        put("muscleActivations", muscleGroupIds.distinct().map { mapOf("muscleGroupId" to it, "activationPercent" to (activationPercents[it] ?: 100).coerceIn(0, 100).toDouble()) })
        icon?.trim()?.takeIf { it.isNotEmpty() }?.let {
            val formatted = if (it.startsWith("ExerciseIcons/") || it.startsWith("figure.") || it.startsWith("generated:")) it else "ExerciseIcons/$it"
            put("icon", formatted)
        }
    }
