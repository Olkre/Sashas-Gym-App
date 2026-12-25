package space.sgym.core.data

import dev.convex.android.ConvexClientWithAuth
import javax.inject.Inject
import kotlinx.coroutines.flow.first
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import space.sgym.core.convex.AuthSession

@Serializable
enum class WorkoutReaction {
    @SerialName("like") LIKE,
    @SerialName("strong") STRONG,
    @SerialName("fire") FIRE,
}

@Serializable
data class CommunityFeedRecord(val exerciseName: String, val weightLb: Double, val reps: Double, val kind: String)

@Serializable
data class CommunityFeedPost(
    val id: String,
    val userId: String,
    val userName: String,
    val userImageUrl: String? = null,
    val title: String? = null,
    val startedAt: Double,
    val durationMinutes: Double? = null,
    val setsCount: Double,
    val exercisesCount: Double,
    val exerciseNames: List<String>,
    val records: List<CommunityFeedRecord>,
    val recentRecords: Boolean,
    val counts: Map<String, Double>,
    val myReaction: WorkoutReaction? = null,
    val canReact: Boolean,
)

@Serializable
data class CommunityFeedPage(val page: List<CommunityFeedPost>, val isDone: Boolean, val continueCursor: String)

@Serializable
data class CommunityFeedReaction(val counts: Map<String, Double>, val myReaction: WorkoutReaction? = null)

class CommunityFeedRepository @Inject constructor(private val client: ConvexClientWithAuth<AuthSession>) {
    suspend fun load(cursor: String?): CommunityFeedPage =
        client.subscribe<CommunityFeedPage>(
            "communityFeed:list",
            mapOf("paginationOpts" to mapOf("numItems" to 6.0, "cursor" to cursor)),
        ).first().getOrThrow()

    suspend fun react(sessionId: String, reaction: WorkoutReaction?): CommunityFeedReaction =
        client.mutation<CommunityFeedReaction>("communityFeed:setReaction", buildMap {
            put("sessionId", sessionId)
            if (reaction != null) put("reaction", reaction.name.lowercase())
        })
}
