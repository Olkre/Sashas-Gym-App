package space.sgym.core.model

import java.time.Instant

/** A personal MCP access token active for connecting AI tools (Gemini, Claude, Cursor, Antigravity). */
data class MCPAccessToken(
    val id: String,
    val label: String,
    val createdAt: Instant,
    val expiresAt: Instant,
)

/** The result of creating a new MCP personal access token. The raw token is returned only once. */
data class CreatedMCPAccessToken(
    val tokenId: String,
    val token: String,
    val expiresAt: Instant,
)
