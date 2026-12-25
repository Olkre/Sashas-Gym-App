package space.sgym.android.widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject
import space.sgym.core.model.BodyMapGender
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.MuscleUsageItem
import space.sgym.core.model.WeeklyTarget

/** Display-only snapshot; no session credentials or workout journal are stored here. */
object TrainingWidgetSnapshot {
    private const val PREFS = "training_widget_snapshot"
    private const val KEY = "snapshot"

    fun publish(
        context: Context,
        owner: String,
        calendar: CalendarSummary,
        targets: List<WeeklyTarget>,
        muscles: List<MuscleUsageItem>,
        colorHex: String,
        gender: BodyMapGender,
    ) {
        val today = LocalDate.now()
        val week = today.trainingWeekStart()
        val days = JSONObject()
        calendar.workoutDays.forEach { (date, count) -> days.put(date.toString(), count) }
        val targetData = JSONArray()
        targets.forEach { target ->
            targetData.put(
                JSONObject().put("name", target.name).put("current", target.currentSets)
                    .put("target", target.targetSets).put("lastTrained", target.lastTrainedAt?.toEpochMilli() ?: 0),
            )
        }
        val muscleData = JSONArray()
        muscles.forEach { muscle ->
            muscleData.put(
                JSONObject().put("name", muscle.name).put("sets", muscle.sets)
                    .put("activity", muscle.activationWeightedSets),
            )
        }
        val data = JSONObject().put("owner", owner).put("day", today.toString()).put("week", week.toString())
            .put("streak", calendar.streak).put("days", days).put("targets", targetData).put("color", colorHex)
            .put("totalSets", muscles.sumOf { it.sets }).put("muscles", muscleData).put("gender", gender.name)
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val encoded = data.toString()
        if (prefs.getString(KEY, null) == encoded) return
        prefs.edit().putString(KEY, encoded).apply()
        refresh(context)
    }

    fun clear(context: Context) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains(KEY)) return
        prefs.edit().remove(KEY).apply()
        refresh(context)
    }

    fun prepareOwner(context: Context, owner: String) {
        if (read(context)?.optString("owner")?.let { it != owner } == true) clear(context)
    }

    internal fun read(context: Context): JSONObject? =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)?.let {
            runCatching { JSONObject(it) }.getOrNull()
        }

    private fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val snapshot = read(context)
        providers.forEach { provider ->
            val component = ComponentName(context, provider)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, renderTrainingWidget(context, provider, snapshot))
        }
    }
}

private val providers = listOf(CalendarWidget::class.java, StreakWidget::class.java, WeeklyWidget::class.java, LeastTrainedWidget::class.java)

abstract class TrainingWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        if (ids.isNotEmpty()) {
            manager.updateAppWidget(ids, renderTrainingWidget(context, javaClass, TrainingWidgetSnapshot.read(context)))
        }
    }
}

class CalendarWidget : TrainingWidget()
class StreakWidget : TrainingWidget()
class WeeklyWidget : TrainingWidget()
class LeastTrainedWidget : TrainingWidget()
