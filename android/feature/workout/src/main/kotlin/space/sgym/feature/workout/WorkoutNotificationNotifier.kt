package space.sgym.feature.workout

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import space.sgym.core.model.WorkoutDraft

/**
 * Ongoing notification manager for live workouts. Keeps workout duration and
 * rest timer countdown ticking with system chronometers in the notification shade,
 * accompanied by quick-action buttons (+30s, Stop Rest, +90s Rest).
 */
object WorkoutNotificationNotifier {
    private const val CHANNEL_ID = "workout_ongoing"
    private const val NOTIFICATION_ID = 42

    fun update(context: Context, draft: WorkoutDraft?, restNotificationsEnabled: Boolean = true) {
        val manager = NotificationManagerCompat.from(context)
        if (draft == null) {
            cancel(context)
            return
        }

        if (!manager.areNotificationsEnabled()) return

        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Active Workout", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Live workout progress and rest timer countdown"
                setShowBadge(false)
            },
        )

        val launch = Intent(Intent.ACTION_VIEW, Uri.parse("fastgym://workout")).setPackage(context.packageName).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = launch.let {
            PendingIntent.getActivity(
                context,
                0,
                it,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        val restEndsAt = draft.restEndsAtMillis
        val isResting = restNotificationsEnabled && restEndsAt != null
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setOngoing(true)
            .setRequestPromotedOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(true)
            .setUsesChronometer(true)
            .setCategory(NotificationCompat.CATEGORY_WORKOUT)

        if (contentIntent != null) {
            builder.setContentIntent(contentIntent)
        }

        if (isResting) {
            val endsAt = restEndsAt!!
            builder
                .setContentTitle("Workout · Break")
                .setContentText("${draft.exercises.size} exercises · ${draft.setCount} sets")
                .setChronometerCountDown(true)
                .setWhen(endsAt)

            val add30sIntent = PendingIntent.getBroadcast(
                context,
                1,
                Intent(context, WorkoutActionReceiver::class.java).apply {
                    action = WorkoutActionReceiver.ACTION_ADD_REST_30S
                },
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val stopRestIntent = PendingIntent.getBroadcast(
                context,
                2,
                Intent(context, WorkoutActionReceiver::class.java).apply {
                    action = WorkoutActionReceiver.ACTION_STOP_REST
                },
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

            builder.addAction(0, "+30s", add30sIntent)
            builder.addAction(0, "End break", stopRestIntent)
        } else {
            val totalSets = draft.setCount
            val exercisesCount = draft.exercises.size

            builder
                .setContentTitle("Workout")
                .setContentText("$exercisesCount exercises · $totalSets sets logged")
                .setChronometerCountDown(false)
                .setWhen(draft.startedAtMillis)

            val start90sIntent = PendingIntent.getBroadcast(
                context,
                3,
                Intent(context, WorkoutActionReceiver::class.java).apply {
                    action = WorkoutActionReceiver.ACTION_START_REST_90S
                },
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

            builder.addAction(0, "Rest 90s", start90sIntent)
        }

        try {
            manager.notify(NOTIFICATION_ID, builder.build())
        } catch (_: SecurityException) {
            // Permission was revoked between the check and the notify call.
        }
    }

    fun cancel(context: Context) {
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }
}
