package space.sgym.feature.workout

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Shows the rest countdown in the notification shade with a system chronometer,
 * so it keeps ticking while the app is in the background without a service.
 */
internal object RestTimerNotifier {
    private const val CHANNEL_ID = "rest_timer"
    private const val NOTIFICATION_ID = 41

    fun show(context: Context, endsAtMillis: Long) {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Rest timer", NotificationManager.IMPORTANCE_LOW),
        )
        val remaining = endsAtMillis - System.currentTimeMillis()
        if (remaining <= 0) return cancel(context)
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("Rest")
            .setUsesChronometer(true)
            .setChronometerCountDown(true)
            .setWhen(System.currentTimeMillis() + remaining)
            .setShowWhen(true)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setTimeoutAfter(remaining)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .apply {
                launch?.let {
                    setContentIntent(
                        android.app.PendingIntent.getActivity(
                            context, 0, it,
                            android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT,
                        ),
                    )
                }
            }
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Permission revoked between the check and the post.
        }
    }

    fun cancel(context: Context) = NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)

    @Suppress("unused")
    private val clock = SystemClock::elapsedRealtime
}
