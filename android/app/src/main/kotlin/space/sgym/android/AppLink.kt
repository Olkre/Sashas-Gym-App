package space.sgym.android

import java.net.URI
import java.net.URLDecoder
import java.nio.charset.StandardCharsets

internal sealed interface AppLink {
    data object Home : AppLink
    data object Coach : AppLink
    data object Workout : AppLink
    data object Exercises : AppLink
    data object Plans : AppLink
    data object Policies : AppLink
    data class Exercise(val nameOrId: String) : AppLink
    data class Session(val id: String) : AppLink
    data class Member(val id: String) : AppLink

    companion object {
        fun parse(value: String): AppLink? {
            val uri = runCatching { URI(value) }.getOrNull() ?: return null
            val scheme = uri.scheme?.lowercase()
            val host = uri.host?.lowercase()
            val web = scheme == "https"
            val path = uri.rawPath.orEmpty().split('/').filter(String::isNotEmpty)
            val parts = when {
                web && (host == "sgym.fyi" || host == "www.sgym.fyi") ->
                    if (path.firstOrNull() == "app") path.drop(1) else path
                scheme == "fastgym" || scheme == "sgymapp" -> {
                    // OAuth callbacks are handled by the auth flow.
                    if (uri.isOpaque || host == "auth" || (uri.rawAuthority != null && host == null)) return null
                    listOfNotNull(host) + path
                }
                else -> return null
            }
            val id = parts.getOrNull(1)?.let(::decodeId)
            return when (parts.firstOrNull()) {
                "workout" -> Workout
                "session-active" -> if (web) Workout else Home
                "coach", "chat" -> Coach
                "policies", "privacy", "terms" -> Policies
                "exercises" -> id?.let(::Exercise) ?: Exercises
                "sessions" -> id?.let(::Session) ?: if (web) Home else Workout
                "session" -> if (web) Home else id?.let(::Session) ?: Workout
                "planned-workouts", "plans" -> if (id == null) Coach else Plans
                "user", "users" -> id?.let(::Member) ?: Home
                "athletes" -> if (web && id != null) Member(id) else Home
                else -> Home
            }
        }

        private fun decodeId(raw: String): String? {
            val decoded = URLDecoder.decode(raw.replace("+", "%2B"), StandardCharsets.UTF_8.name()).trim()
            return decoded.takeIf { it.isNotEmpty() && it != "." && it != ".." && '/' !in it && it.none(Char::isISOControl) }
        }
    }
}
