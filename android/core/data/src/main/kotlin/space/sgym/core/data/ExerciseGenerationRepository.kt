package space.sgym.core.data

import dev.convex.android.ConvexClientWithAuth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import space.sgym.core.convex.AuthSession
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.MuscleGroup

@Serializable
data class ExerciseIconJob(
    val id: String = "",
    val exerciseId: String? = null,
    val name: String = "Exercise",
    val status: String,
    val icon: String? = null,
    val error: String? = null,
) {
    val running: Boolean get() = status == "queued" || status == "generating"
}

@Serializable
private data class EstimatedActivation(val muscleGroupId: String, val activationPercent: Double)
@Serializable
private data class MuscleEstimate(val activations: List<EstimatedActivation> = emptyList(), val diagnostic: String? = null)
@Serializable
private data class GeneratedDescription(val description: String)
@Serializable
private data class DraftMetadataSuggestionDto(
    val exerciseType: String = "general",
    val icon: String? = null,
    val activations: List<EstimatedActivation> = emptyList(),
)

data class DraftMetadataSuggestion(
    val type: ExerciseType,
    val icon: String?,
    val activations: Map<String, Int>,
)

/** Generation stays on the authenticated server; draft jobs don't create exercises. */
interface ExerciseGenerationRepository {
    suspend fun estimate(name: String, muscles: List<MuscleGroup>): Map<String, Int>
    suspend fun description(name: String, type: ExerciseType): String
    suspend fun suggestDraftMetadata(
        name: String,
        muscles: List<MuscleGroup>,
        icons: List<Pair<String, String>>,
    ): DraftMetadataSuggestion = throw UnsupportedOperationException("Draft suggestions unavailable")
    suspend fun startIcon(exerciseId: String?, name: String, type: ExerciseType, description: String): String
    fun draftIcon(jobId: String): Flow<Result<ExerciseIconJob?>>
    fun iconJobs(): Flow<Result<List<ExerciseIconJob>>>
    suspend fun acknowledge(jobId: String)
}

@Singleton
internal class ConvexExerciseGenerationRepository @Inject constructor(private val client: ConvexClientWithAuth<AuthSession>) : ExerciseGenerationRepository {
    override suspend fun estimate(name: String, muscles: List<MuscleGroup>): Map<String, Int> {
        val result = client.action<MuscleEstimate>("exerciseEstimation:estimateMuscleActivations", mapOf(
            "name" to name,
            "muscles" to muscles.map { mapOf("id" to it.id, "name" to it.name) },
        ))
        result.diagnostic?.let { throw IllegalStateException(it) }
        val known = muscles.map { it.id }.toSet()
        return result.activations.filter { it.muscleGroupId in known && it.activationPercent.isFinite() }
            .associate { it.muscleGroupId to it.activationPercent.toInt().coerceIn(0, 100) }
    }

    override suspend fun description(name: String, type: ExerciseType): String = client.action<GeneratedDescription>(
        "exerciseDescriptions:generate", mapOf("name" to name, "exerciseType" to type.wire),
    ).description

    override suspend fun suggestDraftMetadata(
        name: String,
        muscles: List<MuscleGroup>,
        icons: List<Pair<String, String>>,
    ): DraftMetadataSuggestion {
        val result = client.action<DraftMetadataSuggestionDto>(
            "exerciseDraftSuggestions:suggest",
            mapOf(
                "name" to name,
                "muscles" to muscles.map { mapOf("id" to it.id, "name" to it.name) },
                "icons" to icons.map { (iconName, label) -> mapOf("name" to iconName, "label" to label) },
            ),
        )
        val known = muscles.map { it.id }.toSet()
        return DraftMetadataSuggestion(
            type = ExerciseType.fromWire(result.exerciseType),
            icon = result.icon,
            activations = result.activations
                .filter { it.muscleGroupId in known && it.activationPercent.isFinite() }
                .associate { it.muscleGroupId to it.activationPercent.toInt().coerceIn(0, 100) },
        )
    }

    override suspend fun startIcon(exerciseId: String?, name: String, type: ExerciseType, description: String): String =
        if (exerciseId == null) client.mutation<String>("exerciseIcons:startDraft", mapOf("name" to name, "exerciseType" to type.wire, "description" to description))
        else client.mutation<String>("exerciseIcons:start", mapOf("exerciseId" to exerciseId, "description" to description))

    override fun draftIcon(jobId: String): Flow<Result<ExerciseIconJob?>> = client.subscribe<ExerciseIconJob?>(
        "exerciseIcons:draftState", mapOf("jobId" to jobId),
    )
    override fun iconJobs(): Flow<Result<List<ExerciseIconJob>>> = client.subscribe("exerciseIcons:list")
    override suspend fun acknowledge(jobId: String) { client.mutation<JsonElement?>("exerciseIcons:acknowledge", mapOf("jobId" to jobId)) }
}
