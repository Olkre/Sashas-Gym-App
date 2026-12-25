package space.sgym.core.data

import dev.convex.android.AuthState
import dev.convex.android.ConvexClientWithAuth
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import space.sgym.core.convex.AuthSession
import space.sgym.core.model.BadgeCelebrationOrder
import space.sgym.core.model.BadgeList
import space.sgym.core.model.BadgeStatus
import space.sgym.core.model.EarnedBadge

/**
 * Badges and achievements (`convex/badges.ts`), plus the congratulation queue: after a workout is
 * saved or Badges opens, newly earned badges are fetched once and shown by the app-level overlay.
 */
interface BadgeRepository {
    /** Awards anything newly earned from past workouts, then lists the catalog with progress. */
    suspend fun load(timeZone: String): Result<BadgeList>

    /** Badges waiting for a congratulation, strength milestones first; empty while none. */
    val celebrations: StateFlow<List<EarnedBadge>>

    /** Looks for uncelebrated badges. Finishing a workout can still be syncing, so it can look a few times. */
    fun checkPending(initialDelayMillis: Long = 0, attempts: Int = 1)

    /** The congratulation was seen: it won't show again. */
    fun markCelebrated()
}

@Singleton
internal class ConvexBadgeRepository @Inject constructor(
    private val client: ConvexClientWithAuth<AuthSession>,
) : BadgeRepository {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val _celebrations = MutableStateFlow<List<EarnedBadge>>(emptyList())
    override val celebrations: StateFlow<List<EarnedBadge>> = _celebrations
    private var pendingJob: Job? = null

    init {
        scope.launch {
            client.authState.collect {
                pendingJob?.cancel()
                _celebrations.value = emptyList()
            }
        }
    }

    override suspend fun load(timeZone: String): Result<BadgeList> = runCatching {
        runCatching { client.mutation<EvaluateDto>("badges:evaluateMine", mapOf("timeZone" to timeZone)) }
            .onFailure { if (it is CancellationException) throw it }
        client.queryOnce<BadgeListDto>("badges:listMine", mapOf("timeZone" to timeZone)).toModel()
    }.onFailure { if (it is CancellationException) throw it }
        .recoverCatching { throw IllegalStateException(it.userMessage("Couldn’t load badges."), it) }

    override fun checkPending(initialDelayMillis: Long, attempts: Int) {
        val account = client.authState.value
        if (account !is AuthState.Authenticated) return
        if (_celebrations.value.isNotEmpty()) return
        pendingJob?.cancel()
        pendingJob = scope.launch {
            var wait = initialDelayMillis
            repeat(attempts.coerceAtLeast(1)) {
                if (wait > 0) delay(wait)
                if (client.authState.value != account) return@launch
                val badges = runCatching { client.queryOnce<List<EarnedBadgeDto>>("badges:pendingCelebrations", emptyMap()) }
                    .onFailure { if (it is CancellationException) throw it }
                    .getOrNull().orEmpty()
                if (client.authState.value != account) return@launch
                if (badges.isNotEmpty()) {
                    _celebrations.value = BadgeCelebrationOrder.ordered(badges.map { it.toModel() })
                    return@launch
                }
                wait = 1_600
            }
        }
    }

    override fun markCelebrated() {
        val account = client.authState.value
        val shown = _celebrations.value
        _celebrations.value = emptyList()
        if (shown.isEmpty() || account !is AuthState.Authenticated) return
        scope.launch {
            if (client.authState.value != account) return@launch
            runCatching { client.mutation<ClearedDto>("badges:markCelebrated", mapOf("badgeIds" to shown.map { it.id })) }
        }
    }
}

@Serializable
private data class EvaluateDto(val awarded: List<String> = emptyList(), val earnedCount: Double = 0.0)

@Serializable
private data class ClearedDto(val cleared: Double = 0.0)

@Serializable
private data class BadgeProgressDto(val current: Double = 0.0, val target: Double = 0.0, val met: Boolean = false)

@Serializable
private data class BadgeStatusDto(
    val id: String,
    val name: String,
    val description: String,
    val category: String,
    val icon: String,
    val lift: String? = null,
    val earned: Boolean = false,
    val earnedAt: Double? = null,
    val progress: BadgeProgressDto = BadgeProgressDto(),
) {
    fun toModel() = BadgeStatus(
        id = id, name = name, description = description, category = category, icon = icon, lift = lift,
        earned = earned, earnedAtMillis = earnedAt?.toLong(), current = progress.current, target = progress.target,
    )
}

@Serializable
private data class BadgeListDto(
    val badges: List<BadgeStatusDto> = emptyList(),
    val earnedCount: Double = 0.0,
    val totalCount: Double = 0.0,
) {
    fun toModel() = BadgeList(badges.map { it.toModel() }, earnedCount.toInt(), totalCount.toInt())
}

@Serializable
private data class EarnedBadgeDto(
    val id: String,
    val name: String,
    val description: String,
    val category: String,
    val icon: String,
    val lift: String? = null,
    val target: Double = 0.0,
    val earnedAt: Double = 0.0,
) {
    fun toModel() = EarnedBadge(id, name, description, category, icon, lift, target, earnedAt.toLong())
}
