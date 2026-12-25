package space.sgym.core.model

import kotlinx.serialization.Serializable

@Serializable
data class ConnectionUser(
    val userId: String,
    val name: String,
    val imageUrl: String? = null,
    val isFollowing: Boolean,
    val isFollowedBy: Boolean,
)

@Serializable
data class ConnectionsPage(
    val page: List<ConnectionUser>,
    val isDone: Boolean,
    val continueCursor: String? = null,
)

@Serializable
data class BlockedUser(
    val userId: String,
    val name: String,
    val email: String? = null,
    val imageUrl: String? = null,
    val blockedAtMillis: Long = 0L,
)
