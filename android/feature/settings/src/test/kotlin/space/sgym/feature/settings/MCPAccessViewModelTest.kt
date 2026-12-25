package space.sgym.feature.settings

import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.CreatedMCPAccessToken
import space.sgym.core.model.MCPAccessToken
import space.sgym.core.model.WeightUnit

@OptIn(ExperimentalCoroutinesApi::class)
class MCPAccessViewModelTest {

    @Before
    fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())

    @After
    fun tearDown() = Dispatchers.resetMain()

    private class FakeSettings : SettingsRepository {
        var tokenList = listOf(
            MCPAccessToken("tok-1", "Cursor", Instant.EPOCH, Instant.EPOCH.plusSeconds(86400)),
        )
        var revokedId: String? = null
        var createdLabel: String? = null

        override val weightUnit: Flow<WeightUnit> = emptyFlow()
        override suspend fun setWeightUnit(unit: WeightUnit) = Unit
        override suspend fun updateDisplayName(name: String) = Result.success(Unit)
        override suspend fun setProfilePrivate(isPrivate: Boolean) = Result.success(Unit)
        override suspend fun setBodyMapGender(gender: String) = Result.success(Unit)
        override suspend fun uploadProfilePhoto(bytes: ByteArray, mimeType: String) = Result.success(Unit)
        override suspend fun clearLocalSessionCache() = Result.success(Unit)

        override suspend fun listMCPAccessTokens(): Result<List<MCPAccessToken>> = Result.success(tokenList)

        override suspend fun createMCPAccessToken(label: String?): Result<CreatedMCPAccessToken> {
            createdLabel = label
            val created = CreatedMCPAccessToken("tok-2", "sgym_mcp_test_token_secret", Instant.EPOCH.plusSeconds(86400))
            tokenList = tokenList + MCPAccessToken(created.tokenId, label ?: "MCP connection", Instant.EPOCH, created.expiresAt)
            return Result.success(created)
        }

        override suspend fun revokeMCPAccessToken(tokenId: String): Result<Unit> {
            revokedId = tokenId
            tokenList = tokenList.filterNot { it.id == tokenId }
            return Result.success(Unit)
        }

        override suspend fun getThousandClub(): Result<space.sgym.core.model.ThousandClubData> = Result.success(space.sgym.core.model.ThousandClubData())
        override suspend fun listConnections(direction: String): Result<List<space.sgym.core.model.ConnectionUser>> = Result.success(emptyList())
        override suspend fun unfollow(userId: String): Result<Unit> = Result.success(Unit)
        override suspend fun removeFollower(userId: String): Result<Unit> = Result.success(Unit)
        override suspend fun listMuscleCategories(): Result<List<space.sgym.core.model.MuscleCategory>> = Result.success(emptyList())
        override suspend fun setWeeklyTargets(goals: List<Pair<String, Int>>): Result<Unit> = Result.success(Unit)
        override suspend fun listBlockedUsers(): Result<List<space.sgym.core.model.BlockedUser>> = Result.success(emptyList())
        override suspend fun unblockUser(userId: String): Result<Unit> = Result.success(Unit)
        override val activityColorHex: Flow<String> = emptyFlow()
        override suspend fun setActivityColorHex(hex: String) = Unit
    }

    @Test
    fun loadsTokensOnInit() = runTest {
        val fake = FakeSettings()
        val vm = MCPAccessViewModel(fake)

        val state = vm.uiState.first()
        assertEquals(1, state.tokens.size)
        assertEquals("Cursor", state.tokens[0].label)
    }

    @Test
    fun createTokenUpdatesStateAndList() = runTest {
        val fake = FakeSettings()
        val vm = MCPAccessViewModel(fake)

        vm.createToken("Claude")

        val state = vm.uiState.first()
        assertNotNull(state.newlyCreatedToken)
        assertEquals("sgym_mcp_test_token_secret", state.newlyCreatedToken?.token)
        assertEquals(2, state.tokens.size)

        vm.dismissNewToken()
        assertNull(vm.uiState.first().newlyCreatedToken)
    }

    @Test
    fun revokeTokenRemovesFromList() = runTest {
        val fake = FakeSettings()
        val vm = MCPAccessViewModel(fake)

        vm.revokeToken("tok-1")

        assertEquals("tok-1", fake.revokedId)
        val state = vm.uiState.first()
        assertEquals(0, state.tokens.size)
    }
}
