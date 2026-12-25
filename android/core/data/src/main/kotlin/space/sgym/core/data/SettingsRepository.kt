package space.sgym.core.data

import android.content.Context
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import dev.convex.android.ConvexClientWithAuth
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import space.sgym.core.convex.AuthSession
import space.sgym.core.convex.ConvexConfig
import space.sgym.core.convex.ConvexEnvironment
import space.sgym.core.data.wire.AIUsageDto
import space.sgym.core.data.wire.BlockedUserDto
import space.sgym.core.data.wire.CoachMemorySnapshotDto
import space.sgym.core.data.wire.ConnectionUserDto
import space.sgym.core.data.wire.ConnectionsPageDto
import space.sgym.core.data.wire.CreatedMCPAccessTokenDto
import space.sgym.core.data.wire.LinkedSignInOptionsDto
import space.sgym.core.data.wire.MCPAccessTokenDto
import space.sgym.core.data.wire.MuscleCategoryDto
import space.sgym.core.data.wire.StorageUploadResponseDto
import space.sgym.core.data.wire.ThousandClubDto
import space.sgym.core.data.wire.TrainingSetupSnapshotDto
import space.sgym.core.database.WorkoutDraftDao
import space.sgym.core.model.AIUsageSummary
import space.sgym.core.model.AppLanguage
import space.sgym.core.model.BlockedUser
import space.sgym.core.model.BodyWeightGoal
import space.sgym.core.model.CoachMemoryEntry
import space.sgym.core.model.CoachMemoryKind
import space.sgym.core.model.ConnectionUser
import space.sgym.core.model.CreatedMCPAccessToken
import space.sgym.core.model.DataEnvironment
import space.sgym.core.model.LinkedSignInOptions
import space.sgym.core.model.MCPAccessToken
import space.sgym.core.model.MuscleCategory
import space.sgym.core.model.ThousandClubData
import space.sgym.core.model.TrainingSetupSnapshot
import space.sgym.core.model.WeightUnit

interface SettingsRepository {
    val weightUnit: Flow<WeightUnit>
    suspend fun setWeightUnit(unit: WeightUnit)
    val aiEnabled: Flow<Boolean> get() = kotlinx.coroutines.flow.flowOf(true)
    suspend fun setAiEnabled(enabled: Boolean) {}
    val appLanguage: Flow<AppLanguage> get() = kotlinx.coroutines.flow.flowOf(AppLanguage.SYSTEM)
    suspend fun setAppLanguage(language: AppLanguage) {}
    val breakDurationSeconds: Flow<Int> get() = kotlinx.coroutines.flow.flowOf(180)
    suspend fun setBreakDurationSeconds(seconds: Int) {}
    val restNotificationEnabled: Flow<Boolean> get() = kotlinx.coroutines.flow.flowOf(true)
    suspend fun setRestNotificationEnabled(enabled: Boolean) {}
    val streakNotificationEnabled: Flow<Boolean> get() = kotlinx.coroutines.flow.flowOf(false)
    suspend fun setStreakNotificationEnabled(enabled: Boolean) {}
    val weeklyTargetNotificationEnabled: Flow<Boolean> get() = kotlinx.coroutines.flow.flowOf(false)
    suspend fun setWeeklyTargetNotificationEnabled(enabled: Boolean) {}
    val homeSectionOrder: Flow<List<String>> get() = kotlinx.coroutines.flow.flowOf(emptyList())
    suspend fun setHomeSectionOrder(order: List<String>) {}
    val inputScrubFamiliar: Flow<Boolean> get() = kotlinx.coroutines.flow.flowOf(false)
    suspend fun markInputScrubFamiliar() {}
    fun bodyWeightGoal(accountKey: String?): Flow<BodyWeightGoal?> = kotlinx.coroutines.flow.flowOf(null)
    suspend fun setBodyWeightGoal(accountKey: String?, goal: BodyWeightGoal?) {}

    fun currentEnvironment(): DataEnvironment = DataEnvironment.PRODUCTION
    suspend fun setEnvironment(environment: DataEnvironment) {}
    suspend fun hasPendingWorkoutDraft(): Boolean = false

    suspend fun updateDisplayName(name: String): Result<Unit>
    suspend fun setProfilePrivate(isPrivate: Boolean): Result<Unit>
    suspend fun setBodyMapGender(gender: String): Result<Unit>
    suspend fun uploadProfilePhoto(bytes: ByteArray, mimeType: String = "image/jpeg"): Result<Unit>
    suspend fun clearLocalSessionCache(): Result<Unit>
    suspend fun listMCPAccessTokens(): Result<List<MCPAccessToken>>
    suspend fun createMCPAccessToken(label: String? = null): Result<CreatedMCPAccessToken>
    suspend fun revokeMCPAccessToken(tokenId: String): Result<Unit>
    suspend fun getThousandClubLeaderboard(estimated: Boolean): Result<List<space.sgym.core.model.ThousandClubRanking>> = Result.success(emptyList())
    suspend fun getThousandClub(): Result<ThousandClubData>
    suspend fun listConnections(direction: String): Result<List<ConnectionUser>>
    suspend fun unfollow(userId: String): Result<Unit>
    suspend fun removeFollower(userId: String): Result<Unit>
    suspend fun listMuscleCategories(): Result<List<MuscleCategory>>
    suspend fun setWeeklyTargets(goals: List<Pair<String, Int>>): Result<Unit>
    suspend fun listBlockedUsers(): Result<List<BlockedUser>>
    suspend fun unblockUser(userId: String): Result<Unit>
    suspend fun myWeeklyAIUsage(): Result<AIUsageSummary> = Result.failure(UnsupportedOperationException())
    suspend fun linkedSignInOptions(): Result<LinkedSignInOptions?> = Result.success(null)
    suspend fun listCoachMemory(): Result<List<CoachMemoryEntry>> = Result.success(emptyList())
    suspend fun saveCoachMemory(id: String?, kind: CoachMemoryKind, text: String): Result<Unit> = Result.success(Unit)
    suspend fun removeCoachMemory(id: String): Result<Unit> = Result.success(Unit)
    suspend fun clearCoachMemory(): Result<Unit> = Result.success(Unit)
    suspend fun trainingSetup(): Result<TrainingSetupSnapshot?> = Result.success(null)
    suspend fun saveTrainingSetup(answers: Map<String, String>): Result<Unit> = Result.success(Unit)
    suspend fun skipTrainingSetup(): Result<Unit> = Result.success(Unit)
    val activityColorHex: Flow<String>
    suspend fun setActivityColorHex(hex: String)
}

private val Context.settings by preferencesDataStore(name = "settings")

@Singleton
internal class DefaultSettingsRepository @Inject constructor(
    @ApplicationContext private val context: Context,
    private val client: ConvexClientWithAuth<AuthSession>,
    private val workoutDao: WorkoutDraftDao,
    private val convexConfig: ConvexConfig,
    private val json: Json,
) : SettingsRepository {

    private val unitKey = stringPreferencesKey("weight_unit")
    private val activityColorKey = stringPreferencesKey("activity_color_hex")
    private val aiEnabledKey = booleanPreferencesKey("ai_enabled")
    private val languageKey = stringPreferencesKey("app_language")
    private val breakDurationKey = intPreferencesKey("break_duration_seconds")
    private val restNotifKey = booleanPreferencesKey("notif_rest")
    private val streakNotifKey = booleanPreferencesKey("notif_streak")
    private val weeklyNotifKey = booleanPreferencesKey("notif_weekly_targets")
    private val homeOrderKey = stringPreferencesKey("home_section_order")
    private val scrubFamiliarKey = booleanPreferencesKey("input_scrub_familiar")
    private fun goalKey(accountKey: String?) = stringPreferencesKey("bw_goal_${accountKey ?: "local"}")

    override val weightUnit: Flow<WeightUnit> = context.settings.data.map { prefs ->
        if (prefs[unitKey] == WeightUnit.KG.symbol) WeightUnit.KG else WeightUnit.LB
    }

    override suspend fun setWeightUnit(unit: WeightUnit) {
        context.settings.edit { it[unitKey] = unit.symbol }
    }

    override val aiEnabled: Flow<Boolean> = context.settings.data.map { prefs ->
        prefs[aiEnabledKey] ?: true
    }

    override suspend fun setAiEnabled(enabled: Boolean) {
        context.settings.edit { it[aiEnabledKey] = enabled }
    }

    override val appLanguage: Flow<AppLanguage> = context.settings.data.map { prefs ->
        AppLanguage.fromWire(prefs[languageKey])
    }

    override suspend fun setAppLanguage(language: AppLanguage) {
        context.settings.edit { it[languageKey] = language.wire }
    }

    override val breakDurationSeconds: Flow<Int> = context.settings.data.map { it[breakDurationKey] ?: 180 }

    override suspend fun setBreakDurationSeconds(seconds: Int) {
        context.settings.edit { it[breakDurationKey] = seconds }
    }

    override val restNotificationEnabled: Flow<Boolean> = context.settings.data.map { prefs ->
        prefs[restNotifKey] ?: true
    }

    override suspend fun setRestNotificationEnabled(enabled: Boolean) {
        context.settings.edit { it[restNotifKey] = enabled }
    }

    override val streakNotificationEnabled: Flow<Boolean> = context.settings.data.map { prefs ->
        prefs[streakNotifKey] ?: false
    }

    override suspend fun setStreakNotificationEnabled(enabled: Boolean) {
        context.settings.edit { it[streakNotifKey] = enabled }
    }

    override val weeklyTargetNotificationEnabled: Flow<Boolean> = context.settings.data.map { prefs ->
        prefs[weeklyNotifKey] ?: false
    }

    override suspend fun setWeeklyTargetNotificationEnabled(enabled: Boolean) {
        context.settings.edit { it[weeklyNotifKey] = enabled }
    }

    override val homeSectionOrder: Flow<List<String>> = context.settings.data.map { prefs ->
        prefs[homeOrderKey]?.split(',')?.filter { it.isNotBlank() }.orEmpty()
    }

    override suspend fun setHomeSectionOrder(order: List<String>) {
        context.settings.edit { it[homeOrderKey] = order.joinToString(",") }
    }

    override val inputScrubFamiliar: Flow<Boolean> = context.settings.data.map { prefs ->
        prefs[scrubFamiliarKey] ?: false
    }

    override suspend fun markInputScrubFamiliar() {
        context.settings.edit { it[scrubFamiliarKey] = true }
    }

    override fun bodyWeightGoal(accountKey: String?): Flow<BodyWeightGoal?> = context.settings.data.map { prefs ->
        val raw = prefs[goalKey(accountKey)] ?: return@map null
        val parts = raw.split('|')
        if (parts.size != 2) return@map null
        val target = parts[0].toDoubleOrNull() ?: return@map null
        val start = parts[1].toDoubleOrNull() ?: return@map null
        BodyWeightGoal(targetLb = target, startLb = start)
    }

    override suspend fun setBodyWeightGoal(accountKey: String?, goal: BodyWeightGoal?) {
        val key = goalKey(accountKey)
        context.settings.edit { prefs ->
            if (goal == null) prefs.remove(key) else prefs[key] = "${goal.targetLb}|${goal.startLb}"
        }
    }

    override fun currentEnvironment(): DataEnvironment = when (convexConfig.environment) {
        ConvexEnvironment.PRODUCTION -> DataEnvironment.PRODUCTION
        ConvexEnvironment.TEST -> DataEnvironment.TEST
    }

    override suspend fun setEnvironment(environment: DataEnvironment) {
        convexConfig.setEnvironment(
            when (environment) {
                DataEnvironment.PRODUCTION -> ConvexEnvironment.PRODUCTION
                DataEnvironment.TEST -> ConvexEnvironment.TEST
            },
        )
    }

    override suspend fun hasPendingWorkoutDraft(): Boolean = workoutDao.get() != null

    override val activityColorHex: Flow<String> = context.settings.data.map { prefs ->
        prefs[activityColorKey] ?: "30A32E"
    }

    override suspend fun setActivityColorHex(hex: String) {
        context.settings.edit { it[activityColorKey] = hex.removePrefix("#").uppercase() }
    }

    override suspend fun updateDisplayName(name: String): Result<Unit> = call("Couldn't update your name.") {
        client.mutation<JsonElement?>("users:updateDisplayName", mapOf("name" to name.trim()))
    }

    override suspend fun setProfilePrivate(isPrivate: Boolean): Result<Unit> = call("Couldn't change privacy.") {
        client.mutation<JsonElement?>("users:setProfilePrivacy", mapOf("isPrivate" to isPrivate))
    }

    override suspend fun setBodyMapGender(gender: String): Result<Unit> = call("Couldn't update body map.") {
        client.mutation<JsonElement?>("users:setProfileGender", mapOf("gender" to gender))
    }

    override suspend fun uploadProfilePhoto(bytes: ByteArray, mimeType: String): Result<Unit> = call("Couldn't upload photo.") {
        val uploadUrl = client.mutation<String>("users:generateProfileImageUploadUrl")
        val storageId = withContext(Dispatchers.IO) {
            val conn = (URL(uploadUrl).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("Content-Type", mimeType)
                setFixedLengthStreamingMode(bytes.size)
                connectTimeout = 15_000
                readTimeout = 30_000
            }
            try {
                conn.outputStream.use { it.write(bytes) }
                val code = conn.responseCode
                if (code !in 200..299) {
                    throw IOException("Photo upload failed with HTTP $code")
                }
                val text = conn.inputStream.bufferedReader().use { it.readText() }
                json.decodeFromString(StorageUploadResponseDto.serializer(), text).storageId
            } finally {
                conn.disconnect()
            }
        }
        client.mutation<JsonElement?>("users:saveProfileImage", mapOf("storageId" to storageId))
    }

    override suspend fun clearLocalSessionCache(): Result<Unit> = runCatching {
        workoutDao.clear()
    }

    override suspend fun listMCPAccessTokens(): Result<List<MCPAccessToken>> = runCatching {
        client.queryOnce<List<MCPAccessTokenDto>>("mcp:listAccessTokens").map { it.toModel() }
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load MCP tokens."), it) }

    override suspend fun createMCPAccessToken(label: String?): Result<CreatedMCPAccessToken> = runCatching {
        val args = if (label.isNullOrBlank()) emptyMap() else mapOf("label" to label)
        client.mutation<CreatedMCPAccessTokenDto>("mcp:createAccessToken", args).toModel()
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't create MCP token."), it) }

    override suspend fun revokeMCPAccessToken(tokenId: String): Result<Unit> = call("Couldn't revoke token.") {
        client.mutation<JsonElement?>("mcp:revokeAccessToken", mapOf("tokenId" to tokenId))
    }

    override suspend fun getThousandClubLeaderboard(estimated: Boolean): Result<List<space.sgym.core.model.ThousandClubRanking>> = runCatching {
        client.queryOnce<List<space.sgym.core.model.ThousandClubRanking>>("thousandClub:leaderboard", mapOf("estimated" to estimated))
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load the leaderboard."), it) }

    override suspend fun getThousandClub(): Result<ThousandClubData> = runCatching {
        client.queryOnce<ThousandClubDto>("thousandClub:getMine").toModel()
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load 1000 club stats."), it) }

    override suspend fun listConnections(direction: String): Result<List<ConnectionUser>> = runCatching {
        client.queryOnce<ConnectionsPageDto>(
            "users:listConnections",
            mapOf(
                "direction" to direction,
                "paginationOpts" to mapOf("numItems" to 50.0, "cursor" to null),
            ),
        ).toModel().page
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load $direction."), it) }

    override suspend fun unfollow(userId: String): Result<Unit> = call("Couldn't unfollow user.") {
        client.mutation<JsonElement?>("users:unfollowUser", mapOf("userId" to userId))
    }

    override suspend fun removeFollower(userId: String): Result<Unit> = call("Couldn't remove follower.") {
        client.mutation<JsonElement?>("users:removeFollower", mapOf("userId" to userId))
    }

    override suspend fun listMuscleCategories(): Result<List<MuscleCategory>> = runCatching {
        client.queryOnce<List<MuscleCategoryDto>>("exercises:listMuscleGroupsForPicker").map { it.toModel() }
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load muscle categories."), it) }

    override suspend fun setWeeklyTargets(goals: List<Pair<String, Int>>): Result<Unit> = call("Couldn't update weekly targets.") {
        val payload = goals.map { (catId, sets) ->
            mapOf("categoryId" to catId, "targetSets" to sets.toDouble())
        }
        client.mutation<JsonElement?>("goals:setMuscleGoals", mapOf("goals" to payload))
    }

    override suspend fun listBlockedUsers(): Result<List<BlockedUser>> = runCatching {
        client.queryOnce<List<BlockedUserDto>>("users:listBlockedUsers").map { it.toModel() }
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load blocked people."), it) }

    override suspend fun unblockUser(userId: String): Result<Unit> = call("Couldn't unblock user.") {
        client.mutation<JsonElement?>("users:unblockUser", mapOf("userId" to userId))
    }

    override suspend fun myWeeklyAIUsage(): Result<AIUsageSummary> = runCatching {
        client.queryOnce<AIUsageDto>("aiUsage:myWeeklyUsage").toModel()
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load AI usage."), it) }

    override suspend fun linkedSignInOptions(): Result<LinkedSignInOptions?> = runCatching {
        client.queryOnce<LinkedSignInOptionsDto?>("users:getLinkedSignInOptions")?.toModel()
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load sign-in options."), it) }

    override suspend fun listCoachMemory(): Result<List<CoachMemoryEntry>> = runCatching {
        client.queryOnce<CoachMemorySnapshotDto>("coachMemory:list").entries.map { it.toModel() }
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load Coach memory."), it) }

    override suspend fun saveCoachMemory(id: String?, kind: CoachMemoryKind, text: String): Result<Unit> = call("Couldn't save Coach memory.") {
        val args = buildMap<String, Any> {
            id?.let { put("id", it) }
            put("kind", kind.wire)
            put("text", text)
        }
        client.mutation<JsonElement?>("coachMemory:save", args)
    }

    override suspend fun removeCoachMemory(id: String): Result<Unit> = call("Couldn't remove memory.") {
        client.mutation<JsonElement?>("coachMemory:remove", mapOf("id" to id))
    }

    override suspend fun clearCoachMemory(): Result<Unit> = call("Couldn't clear Coach memory.") {
        client.mutation<JsonElement?>("coachMemory:clear", emptyMap())
    }

    override suspend fun trainingSetup(): Result<TrainingSetupSnapshot?> = runCatching {
        client.queryOnce<TrainingSetupSnapshotDto?>("coachMemory:trainingSetup")?.toModel()
    }.recoverCatching { throw IllegalStateException(it.userMessage("Couldn't load training setup."), it) }

    override suspend fun saveTrainingSetup(answers: Map<String, String>): Result<Unit> = call("Couldn't save training setup.") {
        client.mutation<JsonElement?>("coachMemory:saveTrainingSetup", mapOf("answers" to answers))
    }

    override suspend fun skipTrainingSetup(): Result<Unit> = call("Couldn't skip training setup.") {
        client.mutation<JsonElement?>("coachMemory:skipTrainingSetup", emptyMap())
    }

    private suspend fun call(fallback: String, block: suspend () -> Unit): Result<Unit> =
        runCatching { block() }.recoverCatching { throw IllegalStateException(it.userMessage(fallback), it) }
}
