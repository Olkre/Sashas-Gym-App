package space.sgym.core.designsystem

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ExerciseIconsTest {

    @Test
    fun allBundledIconsHaveValidData() {
        val icons = ExerciseIcons.allBundledIcons
        assertEquals(37, icons.size)

        val uniqueKeys = icons.map { it.key }.toSet()
        assertEquals(37, uniqueKeys.size)

        icons.forEach { icon ->
            assertTrue(icon.key.isNotBlank())
            assertTrue(icon.label.isNotBlank())
            assertTrue(icon.res != 0)
            assertTrue("Key ${icon.key} should match bundled map", ExerciseIcons.bundled.containsKey(icon.key))
        }
    }

    @Test
    fun defaultIconResolvesCommonKeywords() {
        assertEquals("benchpress", ExerciseIcons.defaultIcon("Flat Barbell Bench Press", null))
        assertEquals("squat", ExerciseIcons.defaultIcon("Back Squat", null))
        assertEquals("latpulldown", ExerciseIcons.defaultIcon("Wide Grip Lat Pulldown", null))
        assertEquals("hammercurl", ExerciseIcons.defaultIcon("Bicep Curl", null))
        assertEquals("dipstation", ExerciseIcons.defaultIcon("Parallel Bar Dip", null))
        assertEquals("smithmachine", ExerciseIcons.defaultIcon("Smith Incline Press", null))
        assertEquals("cable", ExerciseIcons.defaultIcon("Cable Woodchopper", null))
        assertEquals("figure.run", ExerciseIcons.defaultIcon("Treadmill Run", null))
    }

    @Test
    fun sourceResolvesBundledAndFallback() {
        val benchSource = ExerciseIcons.source("ExerciseIcons/benchpress", "Unknown", null)
        assertTrue(benchSource is ExerciseIconSource.Bundled)

        val defaultSource = ExerciseIcons.source(null, "Barbell Bench Press", null)
        assertTrue(defaultSource is ExerciseIconSource.Bundled)

        val emojiSource = ExerciseIcons.source("🔥", "Warmup", null)
        assertTrue(emojiSource is ExerciseIconSource.Emoji)
        assertEquals("🔥", (emojiSource as ExerciseIconSource.Emoji).text)

        val fallbackSource = ExerciseIcons.source(null, "Random Mystery Exercise", null)
        assertNotNull(fallbackSource)
    }
}
