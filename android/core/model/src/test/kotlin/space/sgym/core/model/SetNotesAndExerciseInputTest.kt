package space.sgym.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SetNotesAndExerciseInputTest {

    @Test
    fun draftSetPreservesNotes() {
        val setWithNote = DraftSet(
            clientSetId = "c1",
            metrics = SetMetrics(kind = MetricsKind.STRENGTH, weightLb = 225.0, reps = 5),
            serverSetId = "s1",
            notes = "Pin 4, pause on chest",
        )
        assertEquals("Pin 4, pause on chest", setWithNote.notes)

        val setWithoutNote = setWithNote.copy(notes = null)
        assertNull(setWithoutNote.notes)
    }

    @Test
    fun loggedSetSupportsNotes() {
        val logged = LoggedSet(
            id = "log1",
            clientSetId = "c1",
            metrics = SetMetrics(kind = MetricsKind.STRENGTH, weightLb = 315.0, reps = 3),
            notes = "Top set PR",
        )
        assertEquals("Top set PR", logged.notes)
    }

    @Test
    fun setNoteIsClampedToTheTypedLimit() {
        assertEquals(SET_NOTE_MAX_LENGTH, clampSetNote("a".repeat(SET_NOTE_MAX_LENGTH + 40)).length)
        assertEquals("felt easy", clampSetNote("felt easy"))
    }

    @Test
    fun exerciseInputIncludesIcon() {
        val inputWithIcon = ExerciseInput(
            name = "Incline Dumbbell Press",
            type = ExerciseType.DUMBBELL,
            description = "Upper chest focus",
            muscleGroupIds = listOf("m1"),
            icon = "ExerciseIcons/inclinedumbbellpress",
        )
        assertEquals("ExerciseIcons/inclinedumbbellpress", inputWithIcon.icon)

        val inputDefault = ExerciseInput(
            name = "Squat",
            type = ExerciseType.BARBELL,
            description = null,
            muscleGroupIds = listOf("m2"),
        )
        assertNull(inputDefault.icon)
    }
}
