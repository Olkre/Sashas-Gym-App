package space.sgym.android.widgets

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import androidx.compose.ui.graphics.toArgb
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.format.TextStyle
import java.time.temporal.TemporalAdjusters
import org.json.JSONArray
import org.json.JSONObject
import space.sgym.android.R
import space.sgym.core.designsystem.bodymap.renderBodyMapBitmap
import space.sgym.core.designsystem.parseHexColor
import space.sgym.core.model.BodyMapGender
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.WeeklyTarget

internal fun LocalDate.trainingWeekStart(): LocalDate =
    with(TemporalAdjusters.previousOrSame(DayOfWeek.SUNDAY))

internal fun renderTrainingWidget(
    context: Context,
    provider: Class<*>,
    snapshot: JSONObject?,
    today: LocalDate = LocalDate.now(),
): RemoteViews {
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse("fastgym://home")).setPackage(context.packageName)
    val pending = PendingIntent.getActivity(context, 200, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    fun view(layout: Int) = RemoteViews(context.packageName, layout).apply {
        setOnClickPendingIntent(R.id.widget_root, pending)
    }
    val title = when (provider) {
        CalendarWidget::class.java -> R.string.widget_calendar
        StreakWidget::class.java -> R.string.widget_streak
        WeeklyWidget::class.java -> R.string.widget_weekly
        else -> R.string.widget_least
    }
    val isWeekly = provider == WeeklyWidget::class.java || provider == LeastTrainedWidget::class.java
    val fresh = if (isWeekly) snapshot?.optString("week") == today.trainingWeekStart().toString()
    else snapshot?.optString("day") == today.toString()
    if (snapshot == null || !fresh || (provider == WeeklyWidget::class.java && !snapshot.has("muscles"))) {
        return view(R.layout.training_widget).apply { setTextViewText(R.id.widget_title, context.getString(title)) }
    }

    val accent = parseHexColor(snapshot.optString("color"))
    val dark = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    val graphics = TrainingWidgetGraphics(context, accent, dark)
    val strings = context.resources
    val streak = snapshot.optInt("streak")
    val days = snapshot.optJSONObject("days") ?: JSONObject()
    val targets = snapshot.optJSONArray("targets").entries().map {
        WeeklyTarget(
            id = it.optString("name"),
            name = it.optString("name"),
            currentSets = it.optInt("current"),
            targetSets = it.optInt("target"),
            lastTrainedAt = it.optLong("lastTrained").takeIf { time -> time > 0 }?.let(Instant::ofEpochMilli),
        )
    }.sortedWith(compareBy({ it.currentSets }, { it.lastTrainedAt }))
    val focus = targets.filter { it.targetSets > 0 && !it.isMet }

    fun RemoteViews.addTargets(container: Int, items: List<WeeklyTarget>, emptyLabel: Int? = R.string.widget_targets_empty) {
        removeAllViews(container)
        if (items.isEmpty() && emptyLabel != null) {
            addView(container, RemoteViews(context.packageName, R.layout.training_widget_target).apply {
                setTextViewText(R.id.widget_target_name, context.getString(emptyLabel))
                setViewVisibility(R.id.widget_target_count, View.GONE)
                setViewVisibility(R.id.widget_progress, View.GONE)
            })
        }
        items.forEach { target ->
            val name = if (target.name == "Upper Legs") context.getString(R.string.widget_legs) else target.name
            addView(container, RemoteViews(context.packageName, R.layout.training_widget_target).apply {
                setTextViewText(R.id.widget_target_name, name)
                setTextViewText(R.id.widget_target_count, context.getString(R.string.widget_target_count, target.currentSets, target.targetSets))
                setContentDescription(R.id.widget_target_count, context.getString(R.string.widget_target_description, name, target.currentSets, target.targetSets))
                setImageViewBitmap(R.id.widget_progress, graphics.progress(target))
            })
        }
    }

    return when (provider) {
        WeeklyWidget::class.java -> {
            val muscles = snapshot.optJSONArray("muscles").entries().map {
                MuscleUsageItem(it.optString("name"), it.optInt("sets"), it.optDouble("activity", 0.0))
            }
            val gender = BodyMapGender.fromProfile(snapshot.optString("gender"))
            val bitmap = renderBodyMapBitmap(muscles, targets, gender, dark, accent, height = 440)
            val total = snapshot.optInt("totalSets")
            val caption = if (total == 0) context.getString(R.string.widget_week_empty)
            else strings.getQuantityString(R.plurals.widget_week_sets, total, total)
            fun bodyMap(layout: Int, compact: Boolean = false) = view(layout).apply {
                setImageViewBitmap(R.id.widget_body, bitmap)
                setContentDescription(R.id.widget_body, context.getString(R.string.widget_body_description, caption))
                setTextViewText(R.id.widget_value, if (compact) caption else strings.getQuantityString(R.plurals.widget_sets, total, total))
            }
            val compact = bodyMap(R.layout.training_weekly_widget, compact = true)
            if (Build.VERSION.SDK_INT < 31) compact else RemoteViews(
                mapOf(
                    SizeF(110f, 110f) to compact,
                    SizeF(250f, 136f) to bodyMap(R.layout.training_weekly_wide_widget).apply {
                        addTargets(R.id.widget_targets, focus.take(3))
                    },
                    SizeF(250f, 242f) to bodyMap(R.layout.training_weekly_large_widget).apply {
                        val shown = focus.take(4)
                        addTargets(R.id.widget_targets, shown.filterIndexed { index, _ -> index % 2 == 0 })
                        addTargets(R.id.widget_more_targets, shown.filterIndexed { index, _ -> index % 2 == 1 }, emptyLabel = null)
                    },
                ),
            )
        }
        CalendarWidget::class.java -> {
            val month = today.month.getDisplayName(TextStyle.FULL_STANDALONE, strings.configuration.locales[0])
            val trainedDays = (1..today.lengthOfMonth()).count { days.optInt(today.withDayOfMonth(it).toString()) > 0 }
            val monthCount = strings.getQuantityString(R.plurals.widget_month_days, trainedDays, trainedDays)
            val streakDays = strings.getQuantityString(R.plurals.widget_streak_days, streak, streak)
            val bitmap = graphics.month(today, days)
            fun calendar(layout: Int) = view(layout).apply {
                setTextViewText(R.id.widget_title, month)
                setImageViewBitmap(R.id.widget_calendar, bitmap)
                setContentDescription(R.id.widget_calendar, context.getString(R.string.widget_calendar_description, month, monthCount, streakDays))
                if (streak > 0) setTextColor(R.id.widget_value, graphics.accentText)
            }
            val compact = calendar(R.layout.training_calendar_widget).apply {
                setTextViewText(R.id.widget_value, context.getString(R.string.widget_calendar_streak, streak))
                setContentDescription(R.id.widget_value, context.getString(R.string.widget_streak_description, streakDays))
            }
            if (Build.VERSION.SDK_INT < 31) compact else RemoteViews(
                mapOf(
                    SizeF(130f, 140f) to compact,
                    SizeF(250f, 150f) to calendar(R.layout.training_calendar_wide_widget).apply {
                        setTextViewText(R.id.widget_value, streak.toString())
                        setTextViewText(R.id.widget_month_count, trainedDays.toString())
                        setTextViewText(R.id.widget_month_label, strings.getQuantityString(R.plurals.widget_training_day_label, trainedDays))
                    },
                ),
            )
        }
        StreakWidget::class.java -> view(R.layout.training_streak_widget).apply {
            val start = today.trainingWeekStart()
            val trainedDays = (0L..6L).count { days.optInt(start.plusDays(it).toString()) > 0 }
            setTextViewText(R.id.widget_value, strings.getQuantityString(R.plurals.widget_streak_days, streak, streak))
            if (streak > 0) setTextColor(R.id.widget_value, graphics.accentText)
            setImageViewBitmap(R.id.widget_calendar, graphics.week(today, days))
            setContentDescription(R.id.widget_calendar, context.getString(R.string.widget_week_description, trainedDays))
        }
        else -> {
            val emptyLabel = if (targets.any { it.isMet }) R.string.widget_targets_met else R.string.widget_targets_empty
            fun least(limit: Int) = view(R.layout.training_least_widget).apply {
                addTargets(R.id.widget_targets, focus.take(limit), emptyLabel)
            }
            val compact = least(2)
            if (Build.VERSION.SDK_INT < 31) compact else RemoteViews(
                mapOf(SizeF(144f, 110f) to compact, SizeF(144f, 136f) to least(3)),
            )
        }
    }
}

private fun JSONArray?.entries(): List<JSONObject> =
    if (this == null) emptyList() else (0 until length()).mapNotNull(::optJSONObject)
