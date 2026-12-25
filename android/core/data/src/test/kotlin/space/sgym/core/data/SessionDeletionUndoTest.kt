package space.sgym.core.data

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.model.WorkoutSession

@OptIn(ExperimentalCoroutinesApi::class)
class SessionDeletionUndoTest {
    private class FakeRepository(var fail: Boolean = false) : WorkoutRepository {
        val deleted = mutableListOf<String>()
        override fun observeHistory(limit: Int): Flow<Result<WorkoutRepository.Page>> = emptyFlow()
        override fun observeSession(id: String): Flow<Result<WorkoutSession?>> = emptyFlow()
        override fun observePlans(limit: Int): Flow<Result<List<space.sgym.core.model.WorkoutPlanSummary>>> = emptyFlow()
        override suspend fun getPlan(planId: String): Result<space.sgym.core.model.WorkoutPlan?> = Result.success(null)
        override suspend fun deleteSession(id: String): Result<Unit> {
            if (fail) return Result.failure(IllegalStateException("Offline"))
            deleted += id
            return Result.success(Unit)
        }
    }

    private fun TestScope.undo(repo: WorkoutRepository) = SessionDeletionUndo(repo, backgroundScope, 5_000)

    @Test fun deletesOnlyAfterTheUndoWindow() = runTest {
        val repo = FakeRepository()
        val deletion = undo(repo)
        deletion.schedule("a")
        assertEquals(setOf("a"), deletion.hiddenIds.value)
        assertEquals(listOf("a"), deletion.pendingIds.value)

        advanceTimeBy(4_999); runCurrent()
        assertTrue(repo.deleted.isEmpty())

        advanceTimeBy(2); runCurrent()
        assertEquals(listOf("a"), repo.deleted)
        assertTrue(deletion.pendingIds.value.isEmpty())
        assertEquals(setOf("a"), deletion.hiddenIds.value)
    }

    @Test fun undoRestoresTheLatestAndNeverDeletesIt() = runTest {
        val repo = FakeRepository()
        val deletion = undo(repo)
        deletion.schedule("a")
        deletion.schedule("b")
        deletion.undo()
        assertEquals(setOf("a"), deletion.hiddenIds.value)

        advanceTimeBy(10_000); runCurrent()
        assertEquals(listOf("a"), repo.deleted)
    }

    @Test fun failedDeleteShowsTheWorkoutAgain() = runTest {
        val deletion = undo(FakeRepository(fail = true))
        deletion.schedule("a")
        advanceTimeBy(5_001); runCurrent()
        assertTrue(deletion.hiddenIds.value.isEmpty())
        assertEquals("Offline", deletion.errors.first())
    }
}
