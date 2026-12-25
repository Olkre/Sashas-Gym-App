package space.sgym.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test

class CoachAttachmentsTest {
    @Test fun boundsCombinedPayloadIncludingHeadersAndTypedText() {
        val typed = "a".repeat(1000)
        val result = CoachAttachments.combine(typed, listOf(CoachAttachment("a", "workout.csv", false, "b".repeat(20_000))))
        assertEquals(CoachAttachments.MESSAGE_LIMIT, result.text.length)
        assertTrue(result.truncated)
        assertTrue(result.text.startsWith(typed + "\n\n--- workout.csv ---\n"))
    }
    @Test fun supportsAttachmentOnlyAndSkipsFailedOrEmptyText() {
        val result = CoachAttachments.combine("", listOf(CoachAttachment("a", "Screenshot", true, "Bench 3 × 8"), CoachAttachment("b", "empty", false, "")))
        assertTrue(result.text.contains("text read from screenshot"))
        assertTrue(result.text.endsWith("Bench 3 × 8"))
        assertFalse(result.text.contains("empty"))
        assertFalse(result.truncated)
    }
    @Test fun oldChatsDecodeAndAttachmentTextSurvivesReload() {
        val old = Json.decodeFromString<CoachMessage>("""{"id":"a","role":"USER","content":"hello"}""")
        assertEquals("hello", old.requestContent)
        val message = old.copy(content = "", attachmentNames = listOf("a.csv"), attachedText = "--- a.csv ---\nsets")
        val reloaded = Json.decodeFromString<CoachMessage>(Json.encodeToString(CoachMessage.serializer(), message))
        assertEquals(message, reloaded)
        assertEquals(message.attachedText, reloaded.requestContent)
    }
    @Test fun screenshotColumnsStayOnTheSameRow() {
        val text = coachScreenshotRows(listOf(
            CoachTextFragment("185 lb", 200, 12, 20), CoachTextFragment("Bench", 0, 10, 20),
            CoachTextFragment("8 reps", 100, 11, 20), CoachTextFragment("Squat", 0, 50, 20),
        ))
        assertEquals("Bench  8 reps  185 lb\nSquat", text)
    }
    @Test(expected = IllegalArgumentException::class)
    fun rejectsOversizedTypedMessages() { CoachAttachments.combine("x".repeat(15_801), emptyList()) }
}
