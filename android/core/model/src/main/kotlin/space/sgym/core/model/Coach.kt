package space.sgym.core.model

import kotlinx.serialization.Serializable

/** A model the Coach can answer with, from `coachModels:listAllowed`. */
@Serializable
data class CoachModel(val id: String, val label: String)

@Serializable
enum class CoachRole { USER, ASSISTANT }

@Serializable
enum class CoachStepStatus { RUNNING, DONE, ERROR }

/** One line in the "what the Coach is doing" list under an answer. */
@Serializable
data class CoachActivityStep(
    val tool: String,
    val title: String,
    val status: CoachStepStatus = CoachStepStatus.RUNNING,
    val detail: String? = null,
)

@Serializable
data class CoachMessage(
    val id: String,
    val role: CoachRole,
    val content: String,
    val activity: List<CoachActivityStep> = emptyList(),
    val followUps: List<String> = emptyList(),
    val model: String? = null,
    val attachmentNames: List<String> = emptyList(),
    val attachedText: String = "",
) {
    val requestContent: String get() = listOf(content, attachedText).filter { it.isNotBlank() }.joinToString("\n\n")
}

/** A saved conversation. Threads live on the device, like on iOS. */
@Serializable
data class CoachThread(
    val id: String,
    val title: String,
    val messages: List<CoachMessage>,
    val updatedAt: Long,
)

/** Coach tool names are camelCase or snake_case ids; show them as words. */
fun coachToolLabel(tool: String): String {
    val words = tool
        .removePrefix("sgym_")
        .replace('_', ' ')
        .replace(Regex("([a-z])([A-Z])"), "$1 $2")
        .lowercase()
        .trim()
    return words.ifEmpty { "training data" }
}
