package space.sgym.core.model

import java.time.Instant

/** `home:recommendedToTrain`: this week's sets per muscle group against its goal. */
data class WeeklyTarget(
    val id: String,
    val name: String,
    val currentSets: Int,
    val targetSets: Int,
    val lastTrainedAt: Instant?,
) {
    val progress: Float get() = if (targetSets > 0) (currentSets.toFloat() / targetSets).coerceIn(0f, 1f) else 0f
    val isMet: Boolean get() = targetSets in 1..currentSets
}

/** `home:activityFeed`: a recent workout by someone you follow (or who follows you). */
data class CommunityActivity(
    val id: String,
    val userId: String,
    val userName: String,
    val userImageUrl: String?,
    val startedAt: Instant,
    val durationMinutes: Int,
    val exercisesCount: Int,
    val setsCount: Int,
    val streak: Int?,
    val isFriend: Boolean,
)

/** `home:leaderboard`: this week's ranking among you and the people you follow. */
data class LeaderboardEntry(
    val userId: String,
    val userName: String,
    val userImageUrl: String?,
    val sessionsCount: Int,
    val setsCount: Int,
    val streak: Int?,
    val rank: Int?,
    val isSelf: Boolean,
    val isFollowing: Boolean,
    val isFollowedBy: Boolean,
    val isFriend: Boolean,
)

/** `home:userProfileOverview`: public overview of a member's profile, streak, muscle usage, and workouts. */
data class UserProfileOverview(
    val userId: String,
    val name: String,
    val email: String?,
    val imageUrl: String?,
    val gender: String?,
    val isSelf: Boolean,
    val isPrivate: Boolean,
    val isBlocked: Boolean,
    val isFollowing: Boolean,
    val isFollowedBy: Boolean,
    val isFriend: Boolean,
    val streak: Int,
    val totalSessions: Int,
    val weeklyMuscleUsage: List<MuscleUsageItem>,
    val recentSessions: List<MemberRecentSession>,
)

data class MemberRecentSession(
    val id: String,
    val title: String?,
    val startedAt: Instant,
    val totalSets: Int,
    val exerciseNames: List<String>,
)
