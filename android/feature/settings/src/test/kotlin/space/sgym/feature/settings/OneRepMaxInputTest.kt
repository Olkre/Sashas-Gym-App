package space.sgym.feature.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OneRepMaxInputTest {
    @Test
    fun weightAcceptsOneDecimalSeparatorOfEitherKind() {
        assertTrue(isWeightInput(""))
        assertTrue(isWeightInput("225"))
        assertTrue(isWeightInput("102.5"))
        assertTrue(isWeightInput("102,5"))
        assertFalse(isWeightInput("1.2.5"))
        assertFalse(isWeightInput("1,2.5"))
        assertFalse(isWeightInput("-5"))
        assertFalse(isWeightInput("12345678"))
    }

    @Test
    fun repsAreWholeAndShort() {
        assertTrue(isRepsInput("12"))
        assertFalse(isRepsInput("1.5"))
        assertFalse(isRepsInput("1000"))
    }

    @Test
    fun parsesEitherSeparator() {
        assertEquals(102.5, parseWeight("102,5"), 1e-9)
        assertEquals(102.5, parseWeight("102.5"), 1e-9)
        assertEquals(0.0, parseWeight(""), 1e-9)
        assertEquals(0.0, parseWeight("."), 1e-9)
    }
}
