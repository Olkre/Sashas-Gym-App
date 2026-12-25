package space.sgym.feature.home

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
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
import space.sgym.core.data.HomeRepository
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.CommunityActivity
import space.sgym.core.model.LeaderboardEntry
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.RecentExercise
import space.sgym.core.model.UserProfileOverview
import space.sgym.core.model.WeeklyTarget

@OptIn(ExperimentalCoroutinesApi::class)
class CommunityProfileViewModelTest {

    @Before
    fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())

    @After
    fun tearDown() = Dispatchers.resetMain()

    private class FakeHome(var profile: UserProfileOverview) : HomeRepository {
        var followedUserId: String? = null
        var followedValue: Boolean? = null
        var blockedUserId: String? = null
        var unblockedUserId: String? = null

        override fun observeCalendar(days: Int): Flow<Result<CalendarSummary>> = emptyFlow()
        override fun observeRecentExercises(limit: Int): Flow<Result<List<RecentExercise>>> = emptyFlow()
        override fun observeWeeklyTargets(): Flow<Result<List<WeeklyTarget>>> = emptyFlow()
        override fun observeMuscleUsageSummary(): Flow<Result<List<MuscleUsageItem>>> = emptyFlow()
        override fun observeActivityFeed(limit: Int): Flow<Result<List<CommunityActivity>>> = emptyFlow()
        override fun observeLeaderboard(): Flow<Result<List<LeaderboardEntry>>> = emptyFlow()

        override fun observeUserProfile(userId: String): Flow<Result<UserProfileOverview>> =
            flowOf(Result.success(profile))

        override suspend fun setFollowing(userId: String, follow: Boolean): Result<Unit> {
            followedUserId = userId
            followedValue = follow
            profile = profile.copy(isFollowing = follow)
            return Result.success(Unit)
        }

        override suspend fun blockUser(userId: String): Result<Unit> {
            blockedUserId = userId
            profile = profile.copy(isBlocked = true)
            return Result.success(Unit)
        }

        override suspend fun unblockUser(userId: String): Result<Unit> {
            unblockedUserId = userId
            profile = profile.copy(isBlocked = false)
            return Result.success(Unit)
        }
    }

    private val sampleProfile = UserProfileOverview(
        userId = "user-42",
        name = "Alex Runner",
        email = null,
        imageUrl = null,
        gender = "male",
        isSelf = false,
        isPrivate = false,
        isBlocked = false,
        isFollowing = false,
        isFollowedBy = true,
        isFriend = false,
        streak = 5,
        totalSessions = 24,
        weeklyMuscleUsage = emptyList(),
        recentSessions = emptyList(),
    )

    @Test
    fun loadsProfileSuccessfully() = runTest {
        val fake = FakeHome(sampleProfile)
        val vm = CommunityProfileViewModel("user-42", fake)

        val state = vm.uiState.first()
        assertTrue(state is CommunityProfileUiState.Loaded)
        val loaded = state as CommunityProfileUiState.Loaded
        assertEquals("Alex Runner", loaded.profile.name)
        assertEquals(5, loaded.profile.streak)
    }

    @Test
    fun toggleFollowUpdatesRepository() = runTest {
        val fake = FakeHome(sampleProfile)
        val vm = CommunityProfileViewModel("user-42", fake)

        vm.toggleFollow(sampleProfile)

        assertEquals("user-42", fake.followedUserId)
        assertEquals(true, fake.followedValue)
    }

    @Test
    fun toggleBlockUpdatesRepository() = runTest {
        val fake = FakeHome(sampleProfile)
        val vm = CommunityProfileViewModel("user-42", fake)

        vm.toggleBlock(sampleProfile)
        assertEquals("user-42", fake.blockedUserId)

        val blockedProfile = sampleProfile.copy(isBlocked = true)
        vm.toggleBlock(blockedProfile)
        assertEquals("user-42", fake.unblockedUserId)
    }
}
