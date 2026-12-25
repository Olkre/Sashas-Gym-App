package space.sgym.feature.settings

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.BlockedUser
import space.sgym.core.model.ConnectionUser
import space.sgym.core.model.CreatedMCPAccessToken
import space.sgym.core.model.MCPAccessToken
import space.sgym.core.model.MuscleCategory
import space.sgym.core.model.ThousandClubData
import space.sgym.core.model.WeightUnit

@OptIn(ExperimentalCoroutinesApi::class)
class BlockedUsersViewModelTest {

    private val testDispatcher = StandardTestDispatcher()

    @Before
    fun setUp() = Dispatchers.setMain(testDispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private class FakeSettings : SettingsRepository {
        var blockedUsers = mutableListOf(
            BlockedUser(userId = "user-1", name = "Sasha", blockedAtMillis = 1000L),
            BlockedUser(userId = "user-2", name = "Alex", blockedAtMillis = 2000L),
        )
        var unblockedId: String? = null
        var shouldFailUnblock = false

        override val weightUnit: Flow<WeightUnit> = emptyFlow()
        override suspend fun setWeightUnit(unit: WeightUnit) = Unit
        override suspend fun updateDisplayName(name: String) = Result.success(Unit)
        override suspend fun setProfilePrivate(isPrivate: Boolean) = Result.success(Unit)
        override suspend fun setBodyMapGender(gender: String) = Result.success(Unit)
        override suspend fun uploadProfilePhoto(bytes: ByteArray, mimeType: String) = Result.success(Unit)
        override suspend fun clearLocalSessionCache() = Result.success(Unit)
        override suspend fun listMCPAccessTokens(): Result<List<MCPAccessToken>> = Result.success(emptyList())
        override suspend fun createMCPAccessToken(label: String?): Result<CreatedMCPAccessToken> = Result.failure(Exception())
        override suspend fun revokeMCPAccessToken(tokenId: String): Result<Unit> = Result.success(Unit)
        override suspend fun getThousandClub(): Result<ThousandClubData> = Result.success(ThousandClubData())
        override suspend fun listConnections(direction: String): Result<List<ConnectionUser>> = Result.success(emptyList())
        override suspend fun unfollow(userId: String): Result<Unit> = Result.success(Unit)
        override suspend fun removeFollower(userId: String): Result<Unit> = Result.success(Unit)
        override suspend fun listMuscleCategories(): Result<List<MuscleCategory>> = Result.success(emptyList())
        override suspend fun setWeeklyTargets(goals: List<Pair<String, Int>>): Result<Unit> = Result.success(Unit)

        override suspend fun listBlockedUsers(): Result<List<BlockedUser>> = Result.success(blockedUsers)

        override suspend fun unblockUser(userId: String): Result<Unit> {
            if (shouldFailUnblock) return Result.failure(RuntimeException("Network error"))
            unblockedId = userId
            blockedUsers.removeAll { it.userId == userId }
            return Result.success(Unit)
        }

        override val activityColorHex: Flow<String> = emptyFlow()
        override suspend fun setActivityColorHex(hex: String) = Unit
    }

    @Test
    fun loadsBlockedUsersOnInit() = runTest {
        val fake = FakeSettings()
        val vm = BlockedUsersViewModel(fake)
        testDispatcher.scheduler.advanceUntilIdle()

        val state = vm.uiState.value
        assertFalse(state.isLoading)
        assertEquals(2, state.users.size)
        assertEquals("Sasha", state.users[0].name)
        assertEquals("Alex", state.users[1].name)
    }

    @Test
    fun unblockUserSuccess() = runTest {
        val fake = FakeSettings()
        val vm = BlockedUsersViewModel(fake)
        testDispatcher.scheduler.advanceUntilIdle()

        val userToUnblock = vm.uiState.value.users[0]
        vm.unblockUser(userToUnblock)
        testDispatcher.scheduler.advanceUntilIdle()

        assertEquals("user-1", fake.unblockedId)
        val state = vm.uiState.value
        assertEquals(1, state.users.size)
        assertEquals("Alex", state.users[0].name)
    }

    @Test
    fun unblockUserFailure() = runTest {
        val fake = FakeSettings().apply { shouldFailUnblock = true }
        val vm = BlockedUsersViewModel(fake)
        testDispatcher.scheduler.advanceUntilIdle()

        val userToUnblock = vm.uiState.value.users[0]
        vm.unblockUser(userToUnblock)
        testDispatcher.scheduler.advanceUntilIdle()

        val state = vm.uiState.value
        assertEquals(2, state.users.size)
    }
}
