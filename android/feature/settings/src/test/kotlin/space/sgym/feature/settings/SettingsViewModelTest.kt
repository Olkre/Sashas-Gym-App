package space.sgym.feature.settings

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.AuthStatus
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.CreatedMCPAccessToken
import space.sgym.core.model.MCPAccessToken
import space.sgym.core.model.User
import space.sgym.core.model.WeightUnit

@OptIn(ExperimentalCoroutinesApi::class)
class SettingsViewModelTest {

    @Before
    fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())

    @After
    fun tearDown() = Dispatchers.resetMain()

    private class FakeAuth : AuthRepository {
        val user = User("u-1", "Test User", "test@sgym.fyi", gender = "male")
        override val status: Flow<AuthStatus> = flowOf(AuthStatus.SignedIn)
        override fun observeMe(): Flow<User?> = flowOf(user)
        override suspend fun restore() = Unit
        override suspend fun signIn(email: String, password: String) = Result.success(Unit)
        override suspend fun signUp(name: String, email: String, password: String) = Result.success(Unit)
        override suspend fun signOut() = Unit
        override suspend fun deleteAccount() = Result.success(Unit)
    }

    private class FakeSettings : SettingsRepository {
        var setGender: String? = null
        var photoUploaded = false
        var cacheCleared = false

        override val weightUnit: Flow<WeightUnit> = flowOf(WeightUnit.LB)
        override suspend fun setWeightUnit(unit: WeightUnit) = Unit
        override suspend fun updateDisplayName(name: String) = Result.success(Unit)
        override suspend fun setProfilePrivate(isPrivate: Boolean) = Result.success(Unit)

        override suspend fun setBodyMapGender(gender: String): Result<Unit> {
            setGender = gender
            return Result.success(Unit)
        }

        override suspend fun uploadProfilePhoto(bytes: ByteArray, mimeType: String): Result<Unit> {
            photoUploaded = true
            return Result.success(Unit)
        }

        override suspend fun clearLocalSessionCache(): Result<Unit> {
            cacheCleared = true
            return Result.success(Unit)
        }

        override suspend fun listMCPAccessTokens(): Result<List<MCPAccessToken>> = Result.success(emptyList())
        override suspend fun createMCPAccessToken(label: String?): Result<CreatedMCPAccessToken> = Result.failure(Exception())
        override suspend fun revokeMCPAccessToken(tokenId: String): Result<Unit> = Result.success(Unit)
        override suspend fun getThousandClub(): Result<space.sgym.core.model.ThousandClubData> = Result.success(space.sgym.core.model.ThousandClubData())
        override suspend fun listConnections(direction: String): Result<List<space.sgym.core.model.ConnectionUser>> = Result.success(emptyList())
        override suspend fun unfollow(userId: String): Result<Unit> = Result.success(Unit)
        override suspend fun removeFollower(userId: String): Result<Unit> = Result.success(Unit)
        override suspend fun listMuscleCategories(): Result<List<space.sgym.core.model.MuscleCategory>> = Result.success(emptyList())
        override suspend fun setWeeklyTargets(goals: List<Pair<String, Int>>): Result<Unit> = Result.success(Unit)
        override suspend fun listBlockedUsers(): Result<List<space.sgym.core.model.BlockedUser>> = Result.success(emptyList())
        override suspend fun unblockUser(userId: String): Result<Unit> = Result.success(Unit)
        override val activityColorHex: Flow<String> = flowOf("30A32E")
        override suspend fun setActivityColorHex(hex: String) = Unit
    }

    @Test
    fun loadsUserPreferences() = runTest {
        val auth = FakeAuth()
        val settings = FakeSettings()
        val vm = SettingsViewModel(auth, settings)

        val state = vm.uiState.first { it.user != null }
        assertEquals("Test User", state.user?.name)
        assertEquals("male", state.user?.gender)
        assertEquals(WeightUnit.LB, state.unit)
    }

    @Test
    fun setGenderUpdatesSettings() = runTest {
        val auth = FakeAuth()
        val settings = FakeSettings()
        val vm = SettingsViewModel(auth, settings)

        vm.setGender("female")
        assertEquals("female", settings.setGender)
    }

    @Test
    fun uploadPhotoCallsRepository() = runTest {
        val auth = FakeAuth()
        val settings = FakeSettings()
        val vm = SettingsViewModel(auth, settings)

        vm.uploadPhoto(byteArrayOf(1, 2, 3), "image/jpeg")
        assertTrue(settings.photoUploaded)
    }

    @Test
    fun clearCacheCallsRepository() = runTest {
        val auth = FakeAuth()
        val settings = FakeSettings()
        val vm = SettingsViewModel(auth, settings)

        vm.clearLocalCache()
        assertTrue(settings.cacheCleared)
    }
}
