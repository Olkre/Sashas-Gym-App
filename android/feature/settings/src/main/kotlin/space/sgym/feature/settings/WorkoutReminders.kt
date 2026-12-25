package space.sgym.feature.settings

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import dagger.hilt.EntryPoint
import dagger.hilt.InstallIn
import dagger.hilt.android.EntryPointAccessors
import dagger.hilt.components.SingletonComponent
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.ActiveWorkoutRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.WeeklyTarget
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.ZonedDateTime
import java.util.concurrent.TimeUnit

internal object WorkoutReminders {
    private const val CHANNEL_ID = "training_reminders"
    private const val STREAK_WORK = "streak_reminder_work_v2"
    private const val WEEKLY_TARGET_WORK = "weekly_target_reminder_work_v2"
    private const val STREAK_NOTIFICATION_ID = 101
    private const val TARGET_NOTIFICATION_ID = 102

    fun syncStreakReminder(context: Context, enabled: Boolean) {
        val manager = WorkManager.getInstance(context)
        manager.cancelUniqueWork("streak_reminder_work")
        if (!enabled) {
            manager.cancelUniqueWork(STREAK_WORK)
            return
        }
        val delay = delayUntilNextHour(hour = 18)
        val request = PeriodicWorkRequestBuilder<StreakReminderWorker>(24, TimeUnit.HOURS)
            .setInitialDelay(delay.toMillis(), TimeUnit.MILLISECONDS)
            .build()
        manager.enqueueUniquePeriodicWork(STREAK_WORK, ExistingPeriodicWorkPolicy.UPDATE, request)
    }

    fun syncWeeklyTargetReminder(context: Context, enabled: Boolean) {
        val manager = WorkManager.getInstance(context)
        manager.cancelUniqueWork("weekly_target_reminder_work")
        if (!enabled) {
            manager.cancelUniqueWork(WEEKLY_TARGET_WORK)
            return
        }
        val delay = delayUntilNextWeekdayHour(DayOfWeek.THURSDAY, hour = 18)
        val request = PeriodicWorkRequestBuilder<WeeklyTargetReminderWorker>(7, TimeUnit.DAYS)
            .setInitialDelay(delay.toMillis(), TimeUnit.MILLISECONDS)
            .build()
        manager.enqueueUniquePeriodicWork(WEEKLY_TARGET_WORK, ExistingPeriodicWorkPolicy.UPDATE, request)
    }

    internal fun notify(context: Context, id: Int, title: String, body: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val nm = NotificationManagerCompat.from(context)
        if (!nm.areNotificationsEnabled()) return
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Training reminders", NotificationManager.IMPORTANCE_DEFAULT),
        )
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
        if (launch != null) {
            builder.setContentIntent(
                PendingIntent.getActivity(
                    context,
                    id,
                    launch,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
        }
        try {
            nm.notify(id, builder.build())
        } catch (_: SecurityException) {
            // Permission revoked concurrently.
        }
    }

    private fun delayUntilNextHour(hour: Int): Duration {
        val now = ZonedDateTime.now()
        var target = now.withHour(hour).withMinute(0).withSecond(0).withNano(0)
        if (!target.isAfter(now)) {
            val lastCall = target.withHour(21)
            target = if (lastCall.isAfter(now)) lastCall else target.plusDays(1)
        }
        return Duration.between(now, target)
    }

    private fun delayUntilNextWeekdayHour(dayOfWeek: DayOfWeek, hour: Int): Duration {
        val now = ZonedDateTime.now()
        var target = now.withHour(hour).withMinute(0).withSecond(0).withNano(0)
        while (target.dayOfWeek != dayOfWeek) target = target.plusDays(1)
        if (!target.isAfter(now)) {
            val lastCall = target.withHour(21)
            target = if (lastCall.isAfter(now)) lastCall else target.plusWeeks(1)
        }
        return Duration.between(now, target)
    }

    @EntryPoint
    @InstallIn(SingletonComponent::class)
    interface ReminderDependencies {
        fun auth(): AuthRepository
        fun workout(): ActiveWorkoutRepository
        fun home(): HomeRepository
    }

    class StreakReminderWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
        override suspend fun doWork(): Result {
            val dependencies = EntryPointAccessors.fromApplication(applicationContext, ReminderDependencies::class.java)
            if (!dependencies.auth().ensureSignedIn()) return Result.success()
            val (calendar, activeStart) = dependencies.home().reminderCalendar().getOrElse { return Result.retry() }
            val now = ZonedDateTime.now()
            val localStart = dependencies.workout().currentLocalDraft()?.startedAtMillis?.let(Instant::ofEpochMilli)
            val body = ReminderContent.streak(calendar, activeStart, now, localStart) ?: return Result.success()
            notify(applicationContext, STREAK_NOTIFICATION_ID, "Your streak ends today", body)
            return Result.success()
        }
    }

    class WeeklyTargetReminderWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
        override suspend fun doWork(): Result {
            val dependencies = EntryPointAccessors.fromApplication(applicationContext, ReminderDependencies::class.java)
            if (!dependencies.auth().ensureSignedIn()) return Result.success()
            val targets = dependencies.home().reminderTargets().getOrElse { return Result.retry() }
            val body = ReminderContent.targets(targets, ZonedDateTime.now()) ?: return Result.success()
            notify(applicationContext, TARGET_NOTIFICATION_ID, "This week's target", body)
            return Result.success()
        }
    }
}

/** Notification decisions use current server data; never infer progress from a stale Home cache. */
internal object ReminderContent {
    fun streak(calendar: CalendarSummary, activeStart: Instant?, now: ZonedDateTime, localStart: Instant? = null): String? {
        val today = now.toLocalDate()
        if (calendar.streak < 2 || activeStart?.atZone(now.zone)?.toLocalDate() == today ||
            localStart?.atZone(now.zone)?.toLocalDate() == today) return null
        val last = calendar.workoutDays.keys.filter { it <= today }.maxOrNull() ?: return null
        if (last.plusDays(2) != today || now.hour !in 18..21) return null
        return "${calendar.streak} days in a row. Log a workout today to keep it."
    }

    fun targets(targets: List<WeeklyTarget>, now: ZonedDateTime): String? {
        if (now.dayOfWeek != DayOfWeek.THURSDAY || now.hour !in 18..21) return null
        val behind = targets.filter { it.id != "all" && it.targetSets > 0 && it.currentSets < it.targetSets }
            .sortedWith(compareBy<WeeklyTarget> { it.currentSets.toDouble() / it.targetSets }
                .thenBy { it.lastTrainedAt ?: Instant.EPOCH })
        if (behind.isEmpty()) return null
        val names = when (behind.size) {
            1 -> behind[0].name + " is"
            2 -> "${behind[0].name} and ${behind[1].name} are"
            else -> "${behind[0].name}, ${behind[1].name} and ${behind.size - 2} more are"
        }
        return "$names behind this week. There's still time to catch up."
    }
}
