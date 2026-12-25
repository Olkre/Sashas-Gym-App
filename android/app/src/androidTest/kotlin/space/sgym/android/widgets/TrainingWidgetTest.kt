package space.sgym.android.widgets

import android.appwidget.AppWidgetHostView
import android.appwidget.AppWidgetManager
import android.content.res.Configuration
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.time.LocalDate
import kotlin.math.roundToInt
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import space.sgym.android.R

@RunWith(AndroidJUnit4::class)
class TrainingWidgetTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val today = LocalDate.of(2026, 8, 31) // This month fills six rows.
    private val snapshot = JSONObject(
        """
        {
          "day":"2026-08-31","week":"2026-08-30","gender":"FEMALE","color":"3478F6","streak":3,"totalSets":18,
          "days":{"2026-08-02":1,"2026-08-06":1,"2026-08-19":1,"2026-08-29":1,"2026-08-30":1,"2026-08-31":2},
          "muscles":[{"name":"Upper Chest","sets":9,"activity":9},{"name":"Lats","sets":9,"activity":9}],
          "targets":[{"name":"Chest","current":9,"target":10},{"name":"Back","current":9,"target":12},
                     {"name":"Core","current":0,"target":10},{"name":"Upper Legs","current":2,"target":12}]
        }
        """.trimIndent(),
    )

    @Test
    fun weeklyWidgetSwitchesLayoutsAndDrawsTrainedRegions() = onMain {
        val widget = render(WeeklyWidget::class.java, 110, 110)
        val body = widget.findViewById<ImageView>(R.id.widget_body)
        val trained = (body.drawable as BitmapDrawable).bitmap
        val empty = JSONObject(snapshot.toString()).put("muscles", JSONArray()).put("totalSets", 0)
        val neutral = (render(WeeklyWidget::class.java, 110, 110, data = empty)
            .findViewById<ImageView>(R.id.widget_body).drawable as BitmapDrawable).bitmap
        assertFalse(trained.sameAs(neutral))
        assertNotNull(body.contentDescription)

        widget.resize(250, 136)
        assertEquals(3, widget.findViewById<ViewGroup>(R.id.widget_targets).childCount)
        widget.resize(250, 242)
        assertEquals(2, widget.findViewById<ViewGroup>(R.id.widget_targets).childCount)
        assertEquals(2, widget.findViewById<ViewGroup>(R.id.widget_more_targets).childCount)
    }

    @Test
    fun calendarStreakAndLeastTrainedRenderTheirOwnContent() = onMain {
        val calendar = render(CalendarWidget::class.java, 130, 140)
        assertNotNull(calendar.findViewById<ImageView>(R.id.widget_calendar).drawable)
        calendar.resize(250, 150)
        assertEquals("6", calendar.findViewById<TextView>(R.id.widget_month_count).text.toString())

        val streak = render(StreakWidget::class.java, 110, 110)
        assertNotNull(streak.findViewById<ImageView>(R.id.widget_calendar).drawable)
        val least = render(LeastTrainedWidget::class.java, 144, 110)
        assertEquals("Core", least.findViewById<TextView>(R.id.widget_target_name).text.toString())
    }

    @Test
    fun signedOutAndOldWeeklySnapshotsRenderTheRefreshPrompt() = onMain {
        val legacy = JSONObject(snapshot.toString()).apply { remove("muscles") }
        for (data in listOf(null, legacy)) {
            val widget = render(WeeklyWidget::class.java, 110, 110, data = data)
            assertEquals(context.getString(R.string.widget_open), widget.findViewById<TextView>(R.id.widget_empty).text)
        }
        val nextWeek = render(WeeklyWidget::class.java, 110, 110, date = today.plusWeeks(1))
        assertNotNull(nextWeek.findViewById<TextView>(R.id.widget_empty))
        val nextDay = render(WeeklyWidget::class.java, 110, 110, date = today.plusDays(1))
        assertNotNull(nextDay.findViewById<ImageView>(R.id.widget_body).drawable)
    }

    @Test
    fun bodyMapUsesTheWidgetTheme() = onMain {
        val light = render(WeeklyWidget::class.java, 110, 110).findViewById<ImageView>(R.id.widget_body)
        val dark = render(WeeklyWidget::class.java, 110, 110, night = true).findViewById<ImageView>(R.id.widget_body)
        assertFalse((light.drawable as BitmapDrawable).bitmap.sameAs((dark.drawable as BitmapDrawable).bitmap))
    }

    private fun render(
        provider: Class<*>,
        width: Int,
        height: Int,
        data: JSONObject? = snapshot,
        date: LocalDate = today,
        night: Boolean = false,
    ): AppWidgetHostView {
        val widgetContext = context.createConfigurationContext(Configuration(context.resources.configuration).apply {
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
                if (night) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
        })
        val info = AppWidgetManager.getInstance(context).installedProviders.single {
            it.provider.className == provider.name
        }
        return AppWidgetHostView(widgetContext).apply {
            setAppWidget(0, info)
            setPadding(0, 0, 0, 0)
            resize(width, height)
            updateAppWidget(renderTrainingWidget(widgetContext, provider, data, date))
            resize(width, height)
        }
    }

    private fun AppWidgetHostView.resize(width: Int, height: Int) {
        val density = resources.displayMetrics.density
        val w = (width * density).roundToInt()
        val h = (height * density).roundToInt()
        measure(
            View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY),
        )
        layout(0, 0, w, h)
    }

    private fun onMain(block: () -> Unit) {
        assumeTrue(Build.VERSION.SDK_INT >= 31)
        var result: Result<Unit>? = null
        instrumentation.runOnMainSync { result = runCatching(block) }
        requireNotNull(result).getOrThrow()
    }
}
