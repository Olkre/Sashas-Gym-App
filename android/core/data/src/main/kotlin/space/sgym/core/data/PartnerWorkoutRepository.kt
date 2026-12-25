package space.sgym.core.data

import dev.convex.android.ConvexClientWithAuth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import space.sgym.core.convex.AuthSession
import space.sgym.core.data.wire.MetricsDto
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.DraftSet
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.SetMetrics

@Serializable
@OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
data class WorkoutPartner(
    @SerialName("userId") @kotlinx.serialization.json.JsonNames("id") val id: String,
    val name: String,
    val imageUrl: String? = null,
) {
    val firstName: String get() = name.substringBefore(' ').ifBlank { name }
}

@Serializable
data class WorkoutLink(val id: String, val person: WorkoutPartner)

@Serializable
data class QuickLinkPerson(
    val userId: String,
    val name: String,
    val imageUrl: String? = null,
    val status: String = "online",
    val since: Double = 0.0,
) {
    fun asPartner() = WorkoutPartner(id = userId, name = name, imageUrl = imageUrl)
}

@Serializable
data class PartnerExercise(
    @SerialName("_id") val id: String,
    val exerciseId: String,
    val exerciseName: String,
    val exerciseType: String,
    val icon: String? = null,
    val sets: List<PartnerSet> = emptyList(),
) {
    fun asDraft(clientKeys: Map<String, String> = emptyMap()) = DraftExercise(
        exerciseId,
        exerciseName,
        ExerciseType.fromWire(exerciseType),
        sets.mapNotNull { it.asDraft(clientKeys[it.id]) },
        icon = icon,
    )
}

@Serializable
data class PartnerSet(
    @SerialName("_id") val id: String,
    val metrics: kotlinx.serialization.json.JsonObject,
    val notes: String? = null,
) {
    fun asDraft(clientKey: String? = null): DraftSet? = partnerJson.decodeFromJsonElement(MetricsDto.serializer(), metrics).toModel()?.let {
        DraftSet(clientKey ?: "partner:$id", it, id, notes)
    }
}

@Serializable
private data class SavedPartnerSets(val sets: List<SavedPartnerSet>)

@Serializable
private data class SavedPartnerSet(val clientSetId: String, val setId: String)

private val partnerJson = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }

@Serializable
data class PartnerParticipant(
    val person: WorkoutPartner,
    val sessionId: String? = null,
    val sessionStatus: String = "completed",
    val isHost: Boolean = false,
    val exercises: List<PartnerExercise> = emptyList(),
) {
    val isActive: Boolean get() = sessionStatus == "active"
}

@Serializable
data class PartnerWorkoutState(
    val sessionId: String? = null,
    val me: WorkoutPartner? = null,
    val invitation: WorkoutLink? = null,
    val ownExercises: List<PartnerExercise> = emptyList(),
    val friendExercises: List<PartnerExercise> = emptyList(),
    val friendSessionStatus: String? = null,
    val partners: List<PartnerParticipant>? = null,
    val isHost: Boolean = false,
    val maxParticipants: Int = 4,
    val canInvite: Boolean = true,
) {
    val allPartners: List<PartnerParticipant>
        get() = partners ?: invitation?.let {
            listOf(
                PartnerParticipant(
                    person = it.person,
                    sessionStatus = friendSessionStatus ?: "completed",
                    isHost = false,
                    exercises = friendExercises,
                ),
            )
        }.orEmpty()

    val roomForMore: Boolean get() = canInvite && (allPartners.size + 1 < maxParticipants)
    // Convex checks the caller's session, then resolves the partner from the exercise row.
    fun writeTarget(userId: String, exerciseId: String): PartnerWriteTarget? {
        val ownSession = sessionId ?: return null
        val participant = partner(userId)?.takeIf { it.isActive } ?: return null
        val row = participant.exercises.firstOrNull { it.exerciseId == exerciseId } ?: return null
        return PartnerWriteTarget(ownSession, row.id)
    }

    fun partner(userId: String): PartnerParticipant? = allPartners.firstOrNull { it.person.id == userId }
}

data class PartnerWriteTarget(val ownSessionId: String, val partnerRowId: String)

/** Partner writes never enter the owned workout's Room draft or offline queue. */
@Singleton
class PartnerWorkoutRepository @Inject constructor(private val client: ConvexClientWithAuth<AuthSession>) {
    fun state(sessionId: String): Flow<Result<PartnerWorkoutState>> = client.subscribe("sessionInvites:state", mapOf("sessionId" to sessionId))
    fun candidates(): Flow<Result<List<WorkoutPartner>>> = client.subscribe("sessionInvites:candidates")
    suspend fun quickLinks(minute: Double): List<QuickLinkPerson> = runCatching {
        client.queryOnce<List<QuickLinkPerson>>("sessionInvites:quickLinks", mapOf("minute" to minute))
    }.getOrDefault(emptyList())
    suspend fun ping() {
        runCatching { client.mutation<JsonElement?>("sessionInvites:ping", emptyMap()) }
    }
    suspend fun invite(sessionId: String, userId: String): String =
        client.mutation<String>("sessionInvites:invite", mapOf("sessionId" to sessionId, "friendUserId" to userId))
    suspend fun unlink(id: String, partnerUserId: String? = null) {
        val args = buildMap<String, Any> {
            put("invitationId", id)
            partnerUserId?.let { put("userId", it) }
        }
        client.mutation<JsonElement?>("sessionInvites:remove", args)
    }
    suspend fun ensureExercise(sessionId: String, exerciseId: String) {
        client.mutation<JsonElement?>("sessionInvites:ensureLinkedExercise", mapOf("sessionId" to sessionId, "exerciseId" to exerciseId))
    }
    suspend fun save(sessionId: String, exerciseRowId: String, key: String, metrics: SetMetrics, base: DraftSet? = null, notes: String? = base?.notes): String {
        val saved = client.mutation<SavedPartnerSets>(
            "sessionInvites:savePartnerSets",
            partnerSetArgs(sessionId, exerciseRowId, key, metrics, base, notes),
        )
        return saved.sets.single { it.clientSetId == key }.setId
    }
    suspend fun remove(sessionId: String, exerciseRowId: String, setId: String) {
        client.mutation<JsonElement?>(
            "sessionInvites:savePartnerSets",
            mapOf(
                "sessionId" to sessionId,
                "sessionExerciseId" to exerciseRowId,
                "sets" to emptyList<Any>(),
                "removedSetIds" to listOf(setId),
            ),
        )
    }
    suspend fun progress(sessionId: String, exerciseId: String, linkedUserId: String? = null): space.sgym.core.model.ExerciseProgress? {
        val args = buildMap<String, Any> {
            put("exerciseId", exerciseId)
            put("linkedSessionId", sessionId)
            linkedUserId?.let { put("linkedUserId", it) }
            put("historyLimit", 24.0)
        }
        return client.queryOnce<space.sgym.core.data.wire.ProgressDto?>("sessions:getExerciseProgress", args)?.toModel()
    }
}

internal fun partnerSetArgs(sessionId: String, rowId: String, key: String, metrics: SetMetrics, base: DraftSet?, notes: String?): Map<String, Any> = mapOf(
    "sessionId" to sessionId,
    "sessionExerciseId" to rowId,
    "removedSetIds" to emptyList<String>(),
    "sets" to listOf(
        buildMap<String, Any> {
            put("clientSetId", key)
            base?.serverSetId?.let { put("setId", it) }
            put("metrics", metrics.toConvexArgs())
            base?.let { put("baseMetrics", it.metrics.toConvexArgs()); it.notes?.let { value -> put("baseNotes", value) } }
            put("notes", notes.orEmpty())
        },
    ),
)
