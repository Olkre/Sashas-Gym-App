package space.sgym.feature.coach

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject

/**
 * A Coach answer is Markdown with embedded UI cards:
 * `:::sgym-ui <type> { json } :::`. This splits it the way iOS
 * (`CoachInlineContent.parse`) does.
 */
internal sealed interface CoachPart {
    data class Text(val text: String) : CoachPart
    /** A card that is still streaming in. */
    data class Pending(val type: String) : CoachPart
    data class Card(val type: CardType, val data: JsonObject) : CoachPart
}

internal enum class CardType {
    BODY_MAP, PROGRESS_CHART, EXERCISE_LIST, MUSCLE_USAGE, WEEKLY_TARGETS, SESSION_OVERVIEW, PLANNED_WORKOUT;

    companion object {
        fun from(raw: String): CardType? = when (raw.lowercase().replace('_', '-')) {
            "body-map" -> BODY_MAP
            "progress-chart" -> PROGRESS_CHART
            "exercise-list", "exercises" -> EXERCISE_LIST
            "muscle-usage", "usage-graph" -> MUSCLE_USAGE
            "weekly-targets", "targets" -> WEEKLY_TARGETS
            "session-overview", "session-summary", "session", "workout-overview", "workout-summary", "workout" -> SESSION_OVERVIEW
            "workout-plan", "planned-workout" -> PLANNED_WORKOUT
            else -> null
        }
    }
}

private const val MARKER = ":::sgym-ui"
private val lenientJson = Json { isLenient = true; ignoreUnknownKeys = true }

internal fun parseCoachContent(content: String, isStreaming: Boolean): List<CoachPart> {
    val parts = mutableListOf<CoachPart>()
    var rest = content
    while (true) {
        val marker = rest.indexOf(MARKER)
        if (marker < 0) break
        rest.substring(0, marker).trim().takeIf { it.isNotEmpty() }?.let { parts += CoachPart.Text(it) }
        rest = rest.substring(marker + MARKER.length)

        val jsonStart = rest.indexOf('{')
        if (jsonStart < 0) {
            if (isStreaming) parts += CoachPart.Pending(rest.trim()) else parts += CoachPart.Text(MARKER + rest)
            return parts
        }
        val rawType = rest.substring(0, jsonStart).replace("```json", "").replace("```", "").trim()
        val end = matchingBrace(rest, jsonStart)
        if (end < 0) {
            if (isStreaming) parts += CoachPart.Pending(rawType) else parts += CoachPart.Text(MARKER + rest)
            return parts
        }
        val jsonText = rest.substring(jsonStart, end + 1)
        var after = rest.substring(end + 1).trim()
        if (after.startsWith("```")) after = after.removePrefix("```").trim()
        if (after.startsWith(":::") && !after.startsWith(MARKER)) after = after.removePrefix(":::")
        else if (isStreaming && after.isNotEmpty() && (":::".startsWith(after) || "```".startsWith(after))) after = ""
        rest = after

        val type = CardType.from(rawType)
        val data = runCatching { lenientJson.parseToJsonElement(jsonText).jsonObject }.getOrNull()
        // Unknown cards are dropped rather than shown as raw protocol text.
        if (type != null && data != null) parts += CoachPart.Card(type, data)
    }
    if (isStreaming) {
        // The marker can straddle two chunks; hold back its partial start.
        for (length in minOf(MARKER.length - 1, rest.length) downTo 1) {
            if (rest.endsWith(MARKER.take(length))) {
                rest = rest.dropLast(length)
                break
            }
        }
    }
    rest.trim().takeIf { it.isNotEmpty() }?.let { parts += CoachPart.Text(it) }
    return parts
}

private fun matchingBrace(text: String, start: Int): Int {
    var depth = 0
    var inString = false
    var escaped = false
    for (i in start until text.length) {
        val c = text[i]
        if (inString) {
            when {
                escaped -> escaped = false
                c == '\\' -> escaped = true
                c == '"' -> inString = false
            }
            continue
        }
        when (c) {
            '"' -> inString = true
            '{' -> depth++
            '}' -> if (--depth == 0) return i
        }
    }
    return -1
}

/** A Markdown block the chat renders: paragraph, heading, or list item. */
internal sealed interface MdBlock {
    data class Paragraph(val text: AnnotatedString) : MdBlock
    data class Heading(val text: AnnotatedString, val level: Int) : MdBlock
    data class Bullet(val text: AnnotatedString, val marker: String, val indent: Int) : MdBlock
    data class Code(val text: String) : MdBlock
    data class Chart(val chart: XYChart) : MdBlock
    data object Rule : MdBlock
}

private val orderedItem = Regex("""^(\d+)[.)]\s+(.*)""")

/** Small Markdown subset the Coach uses: headings, lists, bold/italic/code, rules, code fences. */
internal fun parseMarkdown(text: String): List<MdBlock> {
    val blocks = mutableListOf<MdBlock>()
    val paragraph = StringBuilder()
    val code = StringBuilder()
    var inCode = false
    var mermaid = false

    fun flush() {
        if (paragraph.isNotBlank()) blocks += MdBlock.Paragraph(inline(paragraph.toString().trim()))
        paragraph.clear()
    }

    for (rawLine in text.lines()) {
        if (rawLine.trimStart().startsWith("```")) {
            if (inCode) {
                val source = code.toString().trimEnd()
                val chart = if (mermaid) parseXYChart(source) else null
                blocks += if (chart != null) MdBlock.Chart(chart) else MdBlock.Code(source)
                code.clear()
            } else {
                flush()
                mermaid = rawLine.trim() == "```mermaid"
            }
            inCode = !inCode
            continue
        }
        if (inCode) {
            code.appendLine(rawLine)
            continue
        }
        val indent = rawLine.takeWhile { it == ' ' }.length / 2
        val line = rawLine.trim()
        when {
            line.isEmpty() -> flush()
            line.startsWith("#") -> {
                flush()
                val level = line.takeWhile { it == '#' }.length
                blocks += MdBlock.Heading(inline(line.drop(level).trim()), level)
            }
            line == "---" || line == "***" -> { flush(); blocks += MdBlock.Rule }
            line.startsWith("- ") || line.startsWith("* ") || line.startsWith("• ") -> {
                flush()
                blocks += MdBlock.Bullet(inline(line.drop(2).trim()), "•", indent)
            }
            orderedItem.matches(line) -> {
                flush()
                val match = orderedItem.find(line)!!
                blocks += MdBlock.Bullet(inline(match.groupValues[2]), "${match.groupValues[1]}.", indent)
            }
            else -> {
                if (paragraph.isNotEmpty()) paragraph.append('\n')
                paragraph.append(line)
            }
        }
    }
    if (inCode && code.isNotBlank()) blocks += MdBlock.Code(code.toString().trimEnd())
    flush()
    return blocks
}

/** `**bold**`, `*italic*` / `_italic_`, `` `code` ``. Links keep their label. */
internal fun inline(text: String): AnnotatedString = buildAnnotatedString {
    val source = text.replace(Regex("""\[([^\]]+)]\([^)]*\)"""), "$1")
    var i = 0
    while (i < source.length) {
        when {
            source.startsWith("**", i) -> {
                val end = source.indexOf("**", i + 2)
                if (end > i + 2) {
                    withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(source.substring(i + 2, end)) }
                    i = end + 2
                    continue
                }
            }
            source[i] == '`' -> {
                val end = source.indexOf('`', i + 1)
                if (end > i + 1) {
                    withStyle(SpanStyle(fontFamily = FontFamily.Monospace)) { append(source.substring(i + 1, end)) }
                    i = end + 1
                    continue
                }
            }
            (source[i] == '*' || source[i] == '_') && i + 1 < source.length && source[i + 1] != ' ' -> {
                val mark = source[i]
                val end = source.indexOf(mark, i + 1)
                val wordStart = i == 0 || !source[i - 1].isLetterOrDigit()
                if (end > i + 1 && wordStart) {
                    withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { append(source.substring(i + 1, end)) }
                    i = end + 1
                    continue
                }
            }
        }
        append(source[i])
        i++
    }
}
