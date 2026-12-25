package space.sgym.core.designsystem.bodymap

import androidx.compose.ui.graphics.Path

/**
 * Parses SVG path data `d` strings (commands M, m, L, l, H, h, V, v, C, c, Z, z with optional scientific notation)
 * directly into Compose [Path] instances.
 */
object SvgPathParser {
    fun parse(d: String): Path {
        val path = Path()
        var index = 0
        val length = d.length
        var currentX = 0f
        var currentY = 0f
        var startX = 0f
        var startY = 0f

        fun skipWhitespaceAndCommas() {
            while (index < length) {
                val c = d[index]
                if (c.isWhitespace() || c == ',') {
                    index++
                } else {
                    break
                }
            }
        }

        fun readFloat(): Float? {
            skipWhitespaceAndCommas()
            if (index >= length) return null
            val start = index
            if (d[index] == '-' || d[index] == '+') {
                index++
            }
            var hasDot = false
            while (index < length) {
                val c = d[index]
                if (c.isDigit()) {
                    index++
                } else if (c == '.' && !hasDot) {
                    hasDot = true
                    index++
                } else {
                    break
                }
            }
            if (index < length && (d[index] == 'e' || d[index] == 'E')) {
                val saved = index
                index++
                if (index < length && (d[index] == '-' || d[index] == '+')) {
                    index++
                }
                var hasExpDigits = false
                while (index < length && d[index].isDigit()) {
                    hasExpDigits = true
                    index++
                }
                if (!hasExpDigits) {
                    index = saved
                }
            }
            if (start == index) return null
            return d.substring(start, index).toFloatOrNull()
        }

        var currentCommand = ' '

        while (index < length) {
            skipWhitespaceAndCommas()
            if (index >= length) break
            val c = d[index]
            if (c.isLetter() && c != 'e' && c != 'E') {
                currentCommand = c
                index++
            }

            when (currentCommand) {
                'M' -> {
                    val x = readFloat() ?: break
                    val y = readFloat() ?: break
                    path.moveTo(x, y)
                    currentX = x
                    currentY = y
                    startX = x
                    startY = y
                    currentCommand = 'L'
                }
                'm' -> {
                    val dx = readFloat() ?: break
                    val dy = readFloat() ?: break
                    currentX += dx
                    currentY += dy
                    path.moveTo(currentX, currentY)
                    startX = currentX
                    startY = currentY
                    currentCommand = 'l'
                }
                'L' -> {
                    val x = readFloat() ?: break
                    val y = readFloat() ?: break
                    path.lineTo(x, y)
                    currentX = x
                    currentY = y
                }
                'l' -> {
                    val dx = readFloat() ?: break
                    val dy = readFloat() ?: break
                    currentX += dx
                    currentY += dy
                    path.lineTo(currentX, currentY)
                }
                'C' -> {
                    val x1 = readFloat() ?: break
                    val y1 = readFloat() ?: break
                    val x2 = readFloat() ?: break
                    val y2 = readFloat() ?: break
                    val x = readFloat() ?: break
                    val y = readFloat() ?: break
                    path.cubicTo(x1, y1, x2, y2, x, y)
                    currentX = x
                    currentY = y
                }
                'c' -> {
                    val dx1 = readFloat() ?: break
                    val dy1 = readFloat() ?: break
                    val dx2 = readFloat() ?: break
                    val dy2 = readFloat() ?: break
                    val dx = readFloat() ?: break
                    val dy = readFloat() ?: break
                    path.cubicTo(
                        currentX + dx1, currentY + dy1,
                        currentX + dx2, currentY + dy2,
                        currentX + dx, currentY + dy,
                    )
                    currentX += dx
                    currentY += dy
                }
                'H' -> {
                    currentX = readFloat() ?: break
                    path.lineTo(currentX, currentY)
                }
                'h' -> {
                    currentX += readFloat() ?: break
                    path.lineTo(currentX, currentY)
                }
                'V' -> {
                    currentY = readFloat() ?: break
                    path.lineTo(currentX, currentY)
                }
                'v' -> {
                    currentY += readFloat() ?: break
                    path.lineTo(currentX, currentY)
                }
                'Z', 'z' -> {
                    path.close()
                    currentX = startX
                    currentY = startY
                    currentCommand = ' '
                }
                else -> {
                    index++
                }
            }
        }

        return path
    }
}
