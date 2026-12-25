package space.sgym.feature.workout

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import dagger.hilt.EntryPoint
import dagger.hilt.InstallIn
import dagger.hilt.android.EntryPointAccessors
import dagger.hilt.components.SingletonComponent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull
import space.sgym.core.data.ActiveWorkoutRepository
import kotlin.math.max

/**
 * Handles quick actions from the ongoing workout notification shade,
 * such as extending or stopping the rest timer without opening the app.
 */
class WorkoutActionReceiver : BroadcastReceiver() {

    @EntryPoint
    @InstallIn(SingletonComponent::class)
    interface ReceiverEntryPoint {
        fun activeWorkoutRepository(): ActiveWorkoutRepository
    }

    override fun onReceive(context: Context, intent: Intent) {
        val entryPoint = EntryPointAccessors.fromApplication(
            context.applicationContext,
            ReceiverEntryPoint::class.java,
        )
        val workout = entryPoint.activeWorkoutRepository()
        val pendingResult = goAsync()

        CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate).launch {
            try {
                // The receiver can start a fresh process; wait for Room to restore its draft.
                val current = workout.draft.value ?: withTimeoutOrNull(2_000) { workout.draft.first { it != null } }
                if (current == null) return@launch
                when (intent.action) {
                    ACTION_ADD_REST_30S -> {
                        val draft = current
                        val restEndsAt = draft?.restEndsAtMillis
                        val remainingSeconds = if (restEndsAt != null) {
                            ((restEndsAt - System.currentTimeMillis()) / 1000L).coerceAtLeast(0)
                        } else 0L
                        val newSeconds = (remainingSeconds + 30).toInt()
                        workout.startRest(newSeconds)
                        WorkoutNotificationNotifier.update(
                            context,
                            draft?.copy(restEndsAtMillis = System.currentTimeMillis() + newSeconds * 1000L),
                        )
                    }
                    ACTION_STOP_REST -> {
                        workout.stopRest()
                        WorkoutNotificationNotifier.update(
                            context,
                            workout.draft.value?.copy(restEndsAtMillis = null),
                        )
                    }
                    ACTION_START_REST_90S -> {
                        workout.startRest(90)
                        WorkoutNotificationNotifier.update(
                            context,
                            workout.draft.value?.copy(restEndsAtMillis = System.currentTimeMillis() + 90_000L),
                        )
                    }
                }
            } finally {
                pendingResult.finish()
            }
        }
    }

    companion object {
        const val ACTION_ADD_REST_30S = "space.sgym.feature.workout.ACTION_ADD_REST_30S"
        const val ACTION_STOP_REST = "space.sgym.feature.workout.ACTION_STOP_REST"
        const val ACTION_START_REST_90S = "space.sgym.feature.workout.ACTION_START_REST_90S"
    }
}
