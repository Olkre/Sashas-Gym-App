package space.sgym.core.convex

import kotlinx.serialization.Serializable

/**
 * Tokens issued by Convex Auth (`auth:signIn`). [token] is a short-lived JWT sent
 * with every request; [refreshToken] rotates on each refresh.
 */
@Serializable
data class AuthSession(
    val token: String,
    val refreshToken: String,
)
