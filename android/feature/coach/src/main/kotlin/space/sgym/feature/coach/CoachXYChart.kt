package space.sgym.feature.coach

internal data class XYSeries(val kind: String, val values: List<Float>)
internal data class XYChart(val title: String, val yLabel: String, val labels: List<String>, val series: List<XYSeries>, val range: ClosedFloatingPointRange<Float>?) {
    val accessibility: String get() = (listOf(title, yLabel) + series.map { s -> "${s.kind}: " + labels.zip(s.values).joinToString { (label, value) -> "$label: $value" } }).filter { it.isNotEmpty() }.joinToString(". ")
}
internal fun parseXYChart(source: String): XYChart? {
    val lines = source.lines().map { it.trim() }.filter { it.isNotEmpty() }
    if (lines.firstOrNull() !in listOf("xychart-beta", "barChart", "lineChart")) return null
    var title = ""; var yLabel = ""; var labels = emptyList<String>(); val series = mutableListOf<XYSeries>(); var range: ClosedFloatingPointRange<Float>? = null
    for (line in lines.drop(1)) {
        when {
            line.startsWith("title ") -> title = line.drop(6).trim().trim('"')
            line.startsWith("x-axis ") && '[' in line && line.endsWith("]") -> labels = line.substringAfter('[').dropLast(1).split(',').map { it.trim().trim('"') }
            line.startsWith("y-axis") -> {
                var rest = line.drop(6).trim()
                if (rest.startsWith('"')) { val end = rest.indexOf('"', 1); if (end < 0) return null; yLabel = rest.substring(1, end); rest = rest.substring(end + 1) }
                val parts = rest.replace("-->", " ").replace("|", " ").trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
                val nums = parts.map { it.toFloatOrNull() ?: return null }
                if (nums.any { !it.isFinite() }) return null
                if (nums.isNotEmpty()) { if (nums.size < 2 || nums.min() == nums.max()) return null; range = nums.min()..nums.max() }
            }
            else -> {
                val match = Regex("^(bar|line)\\s+\\[([^]]+)]$").matchEntire(line) ?: return null
                val values = match.groupValues[2].split(',').map { it.trim().toFloatOrNull() ?: return null }
                if (values.any { !it.isFinite() }) return null
                series += XYSeries(match.groupValues[1], values)
            }
        }
    }
    if (labels.isEmpty() || labels.any { it.isEmpty() } || series.isEmpty() || series.any { it.values.size != labels.size }) return null
    val values = series.flatMap { it.values }
    range = range?.let { minOf(it.start, values.min())..maxOf(it.endInclusive, values.max()) }
    return XYChart(title, yLabel, labels, series, range)
}
