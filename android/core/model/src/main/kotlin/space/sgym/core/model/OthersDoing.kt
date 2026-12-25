package space.sgym.core.model

import java.time.Instant

/**
 * An exercise in other people's live workouts, newest first
 * (`sessions:recentExercisesFromOthers`; iOS `OthersExercise`, SGym's "Others are doing").
 */
data class OthersExercise(
    val id: String,
    val name: String,
    val lastStartedAt: Instant,
    val activeUserCount: Int,
    val representativeUserName: String?,
    /** The first few people doing it, with their profile photos. */
    val activeUsers: List<Person>,
) {
    data class Person(val name: String, val imageUrl: String?)

    /** "Sam · 5m ago" or "3 people · now". */
    fun label(now: Instant = Instant.now()): String {
        val who = if (activeUserCount > 1) {
            "$activeUserCount people"
        } else {
            representativeUserName?.trim()?.split(" ")?.firstOrNull()?.takeIf { it.isNotEmpty() } ?: "1 person"
        }
        return "$who · ${timeLabel(now)}"
    }

    /** "now", "5m ago": the time alone, for cards whose faces already say who. */
    fun timeLabel(now: Instant = Instant.now()): String {
        val seconds = (now.epochSecond - lastStartedAt.epochSecond).coerceAtLeast(0)
        return when {
            seconds < 60 -> "now"
            seconds < 3_600 -> "${seconds / 60}m ago"
            seconds < 86_400 -> "${seconds / 3_600}h ago"
            else -> "${seconds / 86_400}d ago"
        }
    }
}

/**
 * The "Others are doing" catalog row (iOS `SessionViewController.othersDoing`): catalog exercises
 * in other people's live workouts that aren't in this one. It only shows while nothing is searched
 * or filtered, so it never pushes search results down.
 */
fun SessionCatalog.othersDoing(
    others: List<OthersExercise>,
    catalog: Map<String, Exercise>,
    addedIds: Set<String>,
    query: CatalogQuery,
): List<Exercise> {
    if (query.text.isNotBlank() || query.type != null || query.muscleGroup != null) return emptyList()
    return others.mapNotNull { catalog[it.id] }
        .filter { it.id !in addedIds }
        .distinctBy { it.id }
}
