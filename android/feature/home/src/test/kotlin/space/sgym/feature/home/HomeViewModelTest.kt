package space.sgym.feature.home

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SessionDeletionUndo
import space.sgym.core.data.SyncOutcome
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.Exercise
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WorkoutDraft
import space.sgym.core.model.WorkoutSession
import space.sgym.core.model.WorkoutSummary

@OptIn(ExperimentalCoroutinesApi::class)
class HomeViewModelTest {
    @Before fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())
    @After fun tearDown() = Dispatchers.resetMain()

    private val summary = WorkoutSummary("a", "Legs", java.time.Instant.EPOCH, 3, listOf("Squat"))

    private val home = object : HomeRepository {
        override fun observeCalendar(days: Int) = flowOf(Result.success(CalendarSummary(emptyMap(), 4, 9)))
        override fun observeRecentExercises(limit: Int) = flowOf(Result.success(emptyList<space.sgym.core.model.RecentExercise>()))
        override fun observeWeeklyTargets() = flowOf(Result.success(emptyList<space.sgym.core.model.WeeklyTarget>()))
        override fun observeMuscleUsageSummary() = flowOf(Result.success(emptyList<space.sgym.core.model.MuscleUsageItem>()))
        override fun observeActivityFeed(limit: Int) = flowOf(Result.success(emptyList<space.sgym.core.model.CommunityActivity>()))
        override fun observeLeaderboard() = flowOf(Result.success(emptyList<space.sgym.core.model.LeaderboardEntry>()))
        override fun observeUserProfile(userId: String) = flowOf(Result.success(space.sgym.core.model.UserProfileOverview(
            userId = userId, name = "Test", email = null, imageUrl = null, gender = null,
            isSelf = false, isPrivate = false, isBlocked = false, isFollowing = false, isFollowedBy = false, isFriend = false,
            streak = 0, totalSessions = 0, weeklyMuscleUsage = emptyList(), recentSessions = emptyList(),
        )))
        override suspend fun setFollowing(userId: String, follow: Boolean) = Result.success(Unit)
        override suspend fun blockUser(userId: String) = Result.success(Unit)
        override suspend fun unblockUser(userId: String) = Result.success(Unit)
    }

    private val history = object : WorkoutRepository {
        override fun observeHistory(limit: Int) = flowOf(Result.success(WorkoutRepository.Page(listOf(summary), true)))
        override fun observeSession(id: String): Flow<Result<WorkoutSession?>> = emptyFlow()
        override fun observePlans(limit: Int): Flow<Result<List<space.sgym.core.model.WorkoutPlanSummary>>> = emptyFlow()
        override suspend fun getPlan(planId: String): Result<space.sgym.core.model.WorkoutPlan?> = Result.success(null)
        override suspend fun deleteSession(id: String) = Result.success(Unit)
    }

    private class FakeWorkout : ActiveWorkoutRepository {
        var starts = 0
        override val draft: StateFlow<WorkoutDraft?> = MutableStateFlow(null)
        override suspend fun start(): Result<Unit> { starts++; return Result.success(Unit) }
        override suspend fun reopen(sessionId: String, asNewWorkout: Boolean) = Result.success(Unit)
        override fun addExercise(exercise: Exercise) = Unit
        override fun removeExercise(exerciseId: String) = Unit
        override fun restoreExercise(exercise: space.sgym.core.model.DraftExercise, atIndex: Int) = Unit
        override fun moveExercise(exerciseId: String, offset: Int) = Unit
        override fun addSet(exerciseId: String, metrics: space.sgym.core.model.SetMetrics?): String = ""
        override fun copySet(exerciseId: String, clientSetId: String) = Unit
        override fun updateSet(exerciseId: String, clientSetId: String, metrics: SetMetrics) = Unit
        override fun updateSetNotes(exerciseId: String, clientSetId: String, notes: String?) = Unit
        override fun updateStartTime(startedAtMillis: Long) = Unit
        override fun removeSet(exerciseId: String, clientSetId: String) = Unit
        override fun startRest(seconds: Int) = Unit
        override fun stopRest() = Unit
        override fun finish() = Unit
        override fun discard() = Unit
        override suspend fun uploadSessionPhoto(jpegBytes: ByteArray) = Result.success("https://storage.sgym.fyi/fake.jpg")
        override suspend fun removeSessionPhoto() = Result.success(Unit)
        override suspend fun importPlan(plan: space.sgym.core.model.WorkoutPlan, catalog: List<Exercise>) = emptyList<String>()
        override suspend fun importPlanWithUndo(plan: space.sgym.core.model.WorkoutPlan, catalog: List<Exercise>): space.sgym.core.data.ImportedPlan =
            error("Plan import is unused in this test")
        override fun undoPlanImport(imported: space.sgym.core.data.ImportedPlan) = Unit
        override suspend fun sync() = SyncOutcome.DONE
    }

    @Test
    fun combinesDashboardSections() = runTest {
        val vm = HomeViewModel(home, history, FakeWorkout(), SessionDeletionUndo(history, CoroutineScope(Dispatchers.Unconfined)))
        val state = vm.uiState.first { it.recentSessions?.isNotEmpty() == true && it.calendar != null }
        assertEquals(4, state.calendar?.streak)
        assertEquals(listOf(summary), state.recentSessions)
    }

    @Test
    fun startCallsRepositoryOnce() = runTest {
        val workout = FakeWorkout()
        val vm = HomeViewModel(home, history, workout, SessionDeletionUndo(history, CoroutineScope(Dispatchers.Unconfined)))
        vm.startOrResume()
        assertEquals(1, workout.starts)
    }
}
