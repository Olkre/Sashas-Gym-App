@file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

package space.sgym.android.workout

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.ui.Modifier
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.time.Instant
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import space.sgym.core.designsystem.SGymTheme
import space.sgym.core.model.Exercise
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.OthersExercise
import space.sgym.core.model.WorkoutDraft
import space.sgym.feature.workout.OthersDoingHeader
import space.sgym.feature.workout.OthersDoingRow
import space.sgym.feature.workout.SessionControlStrip

@RunWith(AndroidJUnit4::class)
class WorkoutPolishPreviewTest {
    @Test
    fun cancelAlignmentAndCommunityCardText() {
        val now = Instant.now()
        val names = listOf("Tricep Overhead Extension", "Bench Press", "Barbell Squat")
        val exercises = names.mapIndexed { index, name ->
            Exercise(index.toString(), name, ExerciseType.BARBELL, null, null, emptyList(), emptyList())
        }
        val people = listOf(OthersExercise.Person("Alex Smith", null), OthersExercise.Person("Jamie Jones", null))
        val activity = exercises.associate { exercise ->
            val many = exercise.id == "1"
            exercise.id to OthersExercise(exercise.id, exercise.name, now.minusSeconds(1200), if (many) 2 else 1, "Alex Smith", people.take(if (many) 2 else 1))
        }
        ActivityScenario.launch(ComponentActivity::class.java).use { scenario ->
            lateinit var content: ComposeView
            scenario.onActivity { activityHost ->
                content = ComposeView(activityHost).apply {
                    setContent {
                        SGymTheme(darkTheme = true) {
                            Box {
                                Column(Modifier.width(320.dp)) {
                                SessionControlStrip(
                                    draft = WorkoutDraft(startedAtMillis = now.toEpochMilli()),
                                    isRestActive = false,
                                    restRemaining = 0,
                                    selectedBreakDuration = 180,
                                    onSelectBreakDuration = {},
                                    onToggleBreak = {},
                                    onEditStartTime = {},
                                    onEndConfirmed = {},
                                )
                                OthersDoingHeader()
                                    OthersDoingRow(exercises, rememberLazyListState(), activity) {}
                                }
                            }
                        }
                    }
                }
                activityHost.setContentView(content)
            }
            InstrumentationRegistry.getInstrumentation().waitForIdleSync()
            scenario.onActivity {
                val root = content.getChildAt(0) as RootForTest
                val nodes = root.semanticsOwner.getAllSemanticsNodes(mergingEnabled = false)
                fun layout(value: String): TextLayoutResult {
                    val node = nodes.first { it.config.getOrNull(SemanticsProperties.Text)?.any { text -> text.text == value } == true }
                    val layouts = mutableListOf<TextLayoutResult>()
                    node.config[SemanticsActions.GetTextLayoutResult].action?.invoke(layouts)
                    return layouts.single()
                }
                val image = Bitmap.createBitmap(content.width, content.height, Bitmap.Config.ARGB_8888)
                content.draw(Canvas(image))
                content.context.filesDir.resolve("workout-polish-fixture.png").outputStream().use {
                    image.compress(Bitmap.CompressFormat.PNG, 100, it)
                }
                val cancel = layout("Cancel Session")
                assertEquals(2, cancel.lineCount)
                for (line in 0 until cancel.lineCount) {
                    assertTrue(abs(cancel.getLineLeft(line) + cancel.getLineRight(line) - cancel.size.width) < 2f)
                }
                assertTrue(!cancel.hasVisualOverflow)
                assertTrue(!layout(names[0]).hasVisualOverflow)
                val activityLabel = layout("Alex · 20m ago")
                assertTrue("label: ${activityLabel.size}, height overflow: ${activityLabel.didOverflowHeight}, width overflow: ${activityLabel.didOverflowWidth}, max width: ${activityLabel.layoutInput.constraints.maxWidth}", !activityLabel.hasVisualOverflow)
            }
        }
    }
}
