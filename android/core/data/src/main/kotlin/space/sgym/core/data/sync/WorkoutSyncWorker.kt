package space.sgym.core.data.sync

import android.content.Context
import androidx.hilt.work.HiltWorker
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import dagger.assisted.Assisted
import dagger.assisted.AssistedInject
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.ConvexAuthRepository
import space.sgym.core.data.SyncOutcome

@HiltWorker
internal class WorkoutSyncWorker @AssistedInject constructor(
    @Assisted context: Context,
    @Assisted params: WorkerParameters,
    private val workout: ActiveWorkoutRepository,
    private val auth: ConvexAuthRepository,
) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        // After a cold start the process may run this before any screen restores the session.
        if (!auth.ensureSignedIn()) return if (runAttemptCount < MAX_ATTEMPTS) Result.retry() else Result.failure()
        return when (workout.sync()) {
            SyncOutcome.DONE -> Result.success()
            SyncOutcome.RETRY -> if (runAttemptCount < MAX_ATTEMPTS) Result.retry() else Result.failure()
            SyncOutcome.FAILED -> Result.failure()
        }
    }

    private companion object {
        const val MAX_ATTEMPTS = 20
    }
}
