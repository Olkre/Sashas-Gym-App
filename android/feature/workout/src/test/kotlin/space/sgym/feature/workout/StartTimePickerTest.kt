package space.sgym.feature.workout

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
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
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.data.SyncOutcome
import space.sgym.core.model.Exercise
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WeightUnit
import space.sgym.core.model.WorkoutDraft

@OptIn(ExperimentalCoroutinesApi::class)
class StartTimePickerTest {

    @Before
    fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())

    @After
    fun tearDown() = Dispatchers.resetMain()

    private class FakeWorkout(initial: WorkoutDraft) : ActiveWorkoutRepository {
        val _draft = MutableStateFlow<WorkoutDraft?>(initial)
        override val draft: StateFlow<WorkoutDraft?> = _draft
        var updatedStartTime: Long? = null

        override suspend fun start(): Result<Unit> = Result.success(Unit)
        override suspend fun reopen(sessionId: String, asNewWorkout: Boolean) = Result.success(Unit)
        override fun addExercise(exercise: Exercise) = Unit
        override fun removeExercise(exerciseId: String) = Unit
        override fun restoreExercise(exercise: space.sgym.core.model.DraftExercise, atIndex: Int) = Unit
        override fun moveExercise(exerciseId: String, offset: Int) = Unit
        override fun addSet(exerciseId: String, metrics: space.sgym.core.model.SetMetrics?): String = ""
        override fun copySet(exerciseId: String, clientSetId: String) = Unit
        override fun updateSet(exerciseId: String, clientSetId: String, metrics: SetMetrics) = Unit
        override fun updateSetNotes(exerciseId: String, clientSetId: String, notes: String?) = Unit

        override fun updateStartTime(startedAtMillis: Long) {
            updatedStartTime = startedAtMillis
            _draft.value = _draft.value?.copy(startedAtMillis = startedAtMillis)
        }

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
        override suspend fun sync(): SyncOutcome = SyncOutcome.DONE
    }

    private class FakeExercises : ExerciseRepository {
        override fun observeExercises() = flowOf(emptyList<Exercise>())
        override fun observeExercise(id: String) = flowOf(null)
        override fun observeProgress(exerciseId: String, historyLimit: Int) = flowOf(Result.success(null))
        override suspend fun lastSession(exerciseId: String): List<SetMetrics> = emptyList()
        override suspend fun muscleCategories(): Result<List<space.sgym.core.model.MuscleCategory>> = Result.success(emptyList())
        override suspend fun create(input: space.sgym.core.model.ExerciseInput): Result<String> = Result.success("ex")
        override suspend fun update(id: String, input: space.sgym.core.model.ExerciseInput): Result<Unit> = Result.success(Unit)
    }

    private class FakeSettings : SettingsRepository {
        override val weightUnit = flowOf(WeightUnit.LB)
        override suspend fun setWeightUnit(unit: WeightUnit) = Unit
        override suspend fun updateDisplayName(name: String) = Result.success(Unit)
        override suspend fun setProfilePrivate(isPrivate: Boolean) = Result.success(Unit)
        override suspend fun setBodyMapGender(gender: String) = Result.success(Unit)
        override suspend fun uploadProfilePhoto(bytes: ByteArray, mimeType: String) = Result.success(Unit)
        override suspend fun clearLocalSessionCache() = Result.success(Unit)
        override suspend fun listMCPAccessTokens() = Result.success(emptyList<space.sgym.core.model.MCPAccessToken>())
        override suspend fun createMCPAccessToken(label: String?) = Result.failure<space.sgym.core.model.CreatedMCPAccessToken>(Exception())
        override suspend fun revokeMCPAccessToken(tokenId: String) = Result.success(Unit)
        override suspend fun getThousandClub() = Result.success(space.sgym.core.model.ThousandClubData())
        override suspend fun listConnections(direction: String) = Result.success(emptyList<space.sgym.core.model.ConnectionUser>())
        override suspend fun unfollow(userId: String) = Result.success(Unit)
        override suspend fun removeFollower(userId: String) = Result.success(Unit)
        override suspend fun listMuscleCategories() = Result.success(emptyList<space.sgym.core.model.MuscleCategory>())
        override suspend fun setWeeklyTargets(goals: List<Pair<String, Int>>) = Result.success(Unit)
        override suspend fun listBlockedUsers() = Result.success(emptyList<space.sgym.core.model.BlockedUser>())
        override suspend fun unblockUser(userId: String) = Result.success(Unit)
        override val activityColorHex = flowOf("30A32E")
        override suspend fun setActivityColorHex(hex: String) = Unit
    }

    @Test
    fun updateStartTimeUpdatesWorkoutDraft() = runTest {
        val initial = WorkoutDraft(sessionId = "s-1", startedAtMillis = 1000L, exercises = emptyList())
        val fakeWorkout = FakeWorkout(initial)
        val vm = WorkoutViewModel(fakeWorkout, FakeExercises(), FakeSettings())

        val stateBefore = vm.uiState.first()
        assertEquals(1000L, stateBefore.draft?.startedAtMillis)

        vm.updateStartTime(2500L)

        assertEquals(2500L, fakeWorkout.updatedStartTime)
        val stateAfter = vm.uiState.first()
        assertEquals(2500L, stateAfter.draft?.startedAtMillis)
    }
}
