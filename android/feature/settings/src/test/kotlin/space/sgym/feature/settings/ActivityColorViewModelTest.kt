package space.sgym.feature.settings

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emptyFlow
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
class ActivityColorViewModelTest {

    private val testDispatcher = StandardTestDispatcher()

    @Before
    fun setUp() = Dispatchers.setMain(testDispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private class FakeSettings : SettingsRepository {
        val colorFlow = MutableStateFlow("30A32E")
        var savedHex: String? = null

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
        override suspend fun listBlockedUsers(): Result<List<BlockedUser>> = Result.success(emptyList())
        override suspend fun unblockUser(userId: String): Result<Unit> = Result.success(Unit)

        override val activityColorHex: Flow<String> = colorFlow.asStateFlow()
        override suspend fun setActivityColorHex(hex: String) {
            savedHex = hex
            colorFlow.value = hex
        }
    }

    @Test
    fun loadsSelectedColor() = runTest {
        val fake = FakeSettings()
        val vm = ActivityColorViewModel(fake)
        testDispatcher.scheduler.advanceUntilIdle()

        assertEquals("30A32E", vm.selectedHex.value)
    }

    @Test
    fun selectsValidHex() = runTest {
        val fake = FakeSettings()
        val vm = ActivityColorViewModel(fake)

        val accepted = vm.selectHex("2563EB")
        assertTrue(accepted)
        testDispatcher.scheduler.advanceUntilIdle()

        assertEquals("2563EB", fake.savedHex)
    }

    @Test
    fun selectsValidHexWithHash() = runTest {
        val fake = FakeSettings()
        val vm = ActivityColorViewModel(fake)

        val accepted = vm.selectHex("#DB2777")
        assertTrue(accepted)
        testDispatcher.scheduler.advanceUntilIdle()

        assertEquals("DB2777", fake.savedHex)
    }

    @Test
    fun rejectsInvalidHex() = runTest {
        val fake = FakeSettings()
        val vm = ActivityColorViewModel(fake)

        assertFalse(vm.selectHex("123"))
        assertFalse(vm.selectHex("ZZZZZZ"))
        assertFalse(vm.selectHex("1234567"))
    }
}
