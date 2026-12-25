@file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

package space.sgym.android.workout

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.activity.ComponentActivity
import androidx.compose.ui.node.RootForTest
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import androidx.compose.ui.unit.dp
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import space.sgym.core.data.PartnerParticipant
import space.sgym.core.data.WorkoutPartner
import space.sgym.core.designsystem.SGymTheme
import space.sgym.core.model.DraftExercise
import space.sgym.core.model.ExerciseType
import space.sgym.feature.workout.PartnerSidePicker

class PartnerSidePickerTest {
    @Test
    fun allFourPeopleAreVisibleAndSelectableOnANarrowScreen() {
        val partners = listOf("Alexandra Bell", "Daniel Fox", "Sasha Kim").map {
            PartnerParticipant(WorkoutPartner(it, it), sessionStatus = "active")
        }
        ActivityScenario.launch(ComponentActivity::class.java).use { scenario ->
            val rendered = LinkedBlockingQueue<String>()
            lateinit var content: ComposeView
            scenario.onActivity { host ->
                content = ComposeView(host)
                host.setContentView(content)
                content.setContent {
                    SGymTheme(darkTheme = true) {
                        Box(Modifier.width(320.dp)) {
                            var selected by remember { mutableStateOf<String?>(null) }
                            val exercise = DraftExercise("press", "Press", ExerciseType.BARBELL)
                            val current = selected
                            PartnerSidePicker(null, exercise, partners, current) { selected = it }
                            SideEffect { rendered.offer(current ?: "You") }
                        }
                    }
                }
            }
            val names = listOf("You") + partners.map { it.person.name }
            for ((step, index) in listOf(0, 1, 2, 3, 0).withIndex()) {
                assertEquals(names[index], rendered.poll(10, TimeUnit.SECONDS))
                InstrumentationRegistry.getInstrumentation().waitForIdleSync()
                scenario.onActivity {
                    val root = content.getChildAt(0) as RootForTest
                    val nodes = root.semanticsOwner.getAllSemanticsNodes(mergingEnabled = true)
                    val tabs = names.map { name ->
                        nodes.single { it.config.getOrNull(SemanticsProperties.ContentDescription)?.contains("$name, 0 sets") == true }
                    }
                    assertTrue(tabs.all { it.boundsInRoot.width > 0 && it.boundsInRoot.height > 0 })
                    assertTrue(tabs.zipWithNext().all { (left, right) -> left.boundsInRoot.right <= right.boundsInRoot.left })
                    assertEquals(listOf(tabs[index]), tabs.filter { it.config[SemanticsProperties.Selected] })
                    if (step < names.size) {
                        rendered.clear()
                        assertTrue(tabs[(index + 1) % tabs.size].config[SemanticsActions.OnClick].action?.invoke() == true)
                    }
                }
            }
        }
    }
}
