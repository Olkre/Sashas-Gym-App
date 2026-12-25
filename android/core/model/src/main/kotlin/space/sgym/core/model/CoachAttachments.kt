package space.sgym.core.model

/** Pending attachments stay in the composer; saved messages keep only extracted text and names. */
data class CoachAttachment(
    val id: String,
    val name: String,
    val image: Boolean,
    val text: String? = null,
    val error: String? = null,
    val preview: ByteArray? = null,
) {
    val reading: Boolean get() = text == null && error == null
}

data class CoachAttachmentText(val text: String, val truncated: Boolean)

object CoachAttachments {
    const val MESSAGE_LIMIT = 15_800
    const val MAX_ATTACHMENTS = 4

    fun combine(typed: String, attachments: List<CoachAttachment>): CoachAttachmentText {
        require(typed.length <= MESSAGE_LIMIT) { "Keep your message under $MESSAGE_LIMIT characters." }
        val result = StringBuilder(typed.trim())
        var truncated = false
        for (attachment in attachments) {
            val text = attachment.text?.trim().orEmpty()
            if (text.isEmpty()) continue
            val name = attachment.name.replace('\n', ' ').replace('\r', ' ').take(120)
            val header = "--- $name${if (attachment.image) " (text read from screenshot)" else ""} ---\n"
            val separator = if (result.isEmpty()) "" else "\n\n"
            val space = MESSAGE_LIMIT - result.length - separator.length - header.length
            if (space <= 0) { truncated = true; continue }
            // Don't split a surrogate pair at the message boundary.
            var end = minOf(text.length, space)
            if (end < text.length && end > 0 && text[end - 1].isHighSurrogate()) end--
            result.append(separator).append(header).append(text.take(end))
            if (end < text.length) truncated = true
        }
        return CoachAttachmentText(result.toString(), truncated)
    }
}

/** OCR fragments are grouped into rows so separate table columns remain readable. */
data class CoachTextFragment(val text: String, val left: Int, val top: Int, val height: Int)

fun coachScreenshotRows(fragments: List<CoachTextFragment>): String {
    val rows = mutableListOf<MutableList<CoachTextFragment>>()
    for (fragment in fragments.sortedBy { it.top + it.height / 2.0 }) {
        val last = rows.lastOrNull()?.firstOrNull()
        if (last != null && kotlin.math.abs((last.top + last.height / 2.0) - (fragment.top + fragment.height / 2.0)) < maxOf(last.height, fragment.height) * 0.5) {
            rows.last().add(fragment)
        } else rows.add(mutableListOf(fragment))
    }
    return rows.joinToString("\n") { row -> row.sortedBy { it.left }.joinToString("  ") { it.text } }
}
