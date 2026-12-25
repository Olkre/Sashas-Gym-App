package space.sgym.feature.coach

import org.junit.Assert.*
import org.junit.Test

class CoachXYChartTest {
    @Test fun parsesTickListAndMultipleSeries() {
        val chart = parseXYChart("""barChart
            title "Weight"
            x-axis [Sep 12, Sep 15]
            y-axis "lb" --> 155 | 160 | 170
            bar [158.5, 161.5]
            line [158, 162]
        """.trimIndent())!!
        assertEquals(2, chart.series.size)
        assertEquals(155f, chart.range!!.start)
    }
    @Test fun rejectsMismatchedAndInvalidValues() {
        assertNull(parseXYChart("xychart-beta\nx-axis [A, B]\nbar [1]"))
        assertNull(parseXYChart("lineChart\nx-axis [A]\nline [oops]"))
    }
}
