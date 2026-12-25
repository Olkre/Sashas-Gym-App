package space.sgym.android.workout

import androidx.activity.ComponentActivity
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.text.TextLayoutResult
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import space.sgym.core.designsystem.SGymTheme
import space.sgym.core.designsystem.chart.ExerciseHistoryChart
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.ProgressEntry
import space.sgym.core.model.SetMetrics

@RunWith(AndroidJUnit4::class)
class HistoryChartLabelTest {
    @Test
    fun shortWeightStepKeepsTheSameLabelSizeAsATallStep() {
        fun set(reps: Int, weight: Double) = SetMetrics(MetricsKind.STRENGTH, reps = reps, weightLb = weight)
        val working = set(6, 225.0)
        val progress = ExerciseProgress(
            totalSessions = 2,
            totalSets = 6,
            totalReps = 29,
            best = null,
            history = listOf(
                ProgressEntry("short", Instant.ofEpochSecond(1), listOf(set(6, 135.0), set(4, 185.0), working)),
                ProgressEntry("tall", Instant.ofEpochSecond(2), listOf(set(6, 145.0), working, set(1, 280.0))),
            ),
            hasMoreHistory = false,
        )
        ActivityScenario.launch(ComponentActivity::class.java).use { scenario ->
            lateinit var chart: ComposeView
            scenario.onActivity { activity ->
                chart = ComposeView(activity).apply {
                    setContent {
                        SGymTheme {
                            ExerciseHistoryChart(ExerciseType.BARBELL, progress, workoutStyle = true)
                        }
                    }
                }
                activity.setContentView(chart)
            }
            InstrumentationRegistry.getInstrumentation().waitForIdleSync()
            scenario.onActivity {
                val root = chart.getChildAt(0) as RootForTest
                val labels = root.semanticsOwner.getAllSemanticsNodes(mergingEnabled = false).filter { node ->
                    node.config.getOrNull(SemanticsProperties.Text)?.singleOrNull()?.text == "6\u00a0@\u00a0225\u200alb"
                }
                assertEquals(2, labels.size)
                val sizes = labels.map { label ->
                    val layouts = mutableListOf<TextLayoutResult>()
                    label.config[SemanticsActions.GetTextLayoutResult].action?.invoke(layouts)
                    val layout = layouts.single()
                    assertTrue("The full set label should fit", !layout.hasVisualOverflow)
                    layout.layoutInput.style.fontSize.value
                }
                assertEquals(sizes[1], sizes[0], 0.01f)
                assertTrue("These labels should stay close to the 11sp chart size", sizes[0] >= 10.5f)
            }
        }
    }
}
