package space.sgym.feature.coach

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.util.UUID
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.CoachRepository
import space.sgym.core.data.CoachStreamEvent
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.WeightUnit
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.stateIn
import space.sgym.core.model.CoachActivityStep
import space.sgym.core.model.CoachMessage
import space.sgym.core.model.CoachModel
import space.sgym.core.model.CoachRole
import space.sgym.core.model.CoachStepStatus
import space.sgym.core.model.CoachThread
import space.sgym.core.model.coachToolLabel

data class CoachUiState(
    val attachments: List<space.sgym.core.model.CoachAttachment> = emptyList(),
    val threads: List<CoachThread> = emptyList(),
    val threadId: String = UUID.randomUUID().toString(),
    val messages: List<CoachMessage> = emptyList(),
    val models: List<CoachModel> = FALLBACK_MODELS,
    val modelId: String = FALLBACK_MODELS.first().id,
    val isSending: Boolean = false,
    val error: String? = null,
    /** The question to offer again after a failed answer. */
    val retryText: String? = null,
) {
    val model: CoachModel? get() = models.firstOrNull { it.id == modelId }
}

@HiltViewModel
class CoachViewModel @Inject constructor(
    private val coach: CoachRepository,
    private val auth: AuthRepository,
    settings: SettingsRepository,
    private val attachmentReader: CoachAttachmentReader,
) : ViewModel() {

    val weightUnit: StateFlow<WeightUnit> = settings.weightUnit
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), WeightUnit.LB)

    private val _state = MutableStateFlow(CoachUiState())
    val state: StateFlow<CoachUiState> = _state.asStateFlow()

    private var userId: String? = null
    private var sending: Job? = null
    private val attachmentJobs = mutableMapOf<String, Job>()

    init {
        viewModelScope.launch {
            auth.observeMe().map { it?.id }.distinctUntilChanged().collectLatest { id ->
                if (id == userId) return@collectLatest
                stop()
                clearAttachments()
                userId = id
                _state.value = CoachUiState()
                if (id != null) {
                    val saved = coach.loadThreads(id).sortedByDescending { it.updatedAt }
                    if (userId == id) _state.update { it.copy(threads = saved) }
                }
            }
        }
        viewModelScope.launch {
            runCatching { coach.models() }.getOrNull()?.takeIf { it.isNotEmpty() }?.let { models ->
                _state.update { s -> s.copy(models = models, modelId = s.modelId.takeIf { id -> models.any { it.id == id } } ?: models.first().id) }
            }
        }
    }

    fun selectModel(id: String) = _state.update { it.copy(modelId = id) }

    fun newChat() {
        stop()
        clearAttachments()
        _state.update { it.copy(threadId = UUID.randomUUID().toString(), messages = emptyList(), isSending = false, error = null, retryText = null) }
    }

    fun openThread(thread: CoachThread) {
        stop()
        clearAttachments()
        _state.update { it.copy(threadId = thread.id, messages = thread.messages, isSending = false, error = null, retryText = null) }
    }

    fun deleteThread(thread: CoachThread) {
        if (_state.value.threadId == thread.id) { stop(); clearAttachments() }
        _state.update { s ->
            val remaining = s.threads.filterNot { it.id == thread.id }
            if (s.threadId == thread.id) {
                s.copy(threads = remaining, threadId = UUID.randomUUID().toString(), messages = emptyList(), isSending = false, error = null)
            } else {
                s.copy(threads = remaining)
            }
        }
        persist()
    }

    fun stop() {
        sending?.cancel()
        sending = null
    }

    fun attach(uri: android.net.Uri, image: Boolean) {
        if (_state.value.isSending || _state.value.attachments.size >= space.sgym.core.model.CoachAttachments.MAX_ATTACHMENTS) return
        val id = UUID.randomUUID().toString()
        val owner = userId
        _state.update { it.copy(attachments = it.attachments + space.sgym.core.model.CoachAttachment(id, if (image) "Screenshot" else "File", image)) }
        attachmentJobs[id] = viewModelScope.launch {
            try {
                val name = attachmentReader.name(uri)
                val read = attachmentReader.read(uri, image)
                if (userId == owner) _state.update { state -> state.copy(attachments = state.attachments.map {
                    if (it.id == id) it.copy(name = name, text = read.text, preview = read.preview) else it
                }) }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (userId == owner) _state.update { state -> state.copy(attachments = state.attachments.map {
                    if (it.id == id) it.copy(error = e.message ?: "Couldn't read attachment.") else it
                }) }
            } finally { attachmentJobs.remove(id) }
        }
    }

    fun removeAttachment(id: String) {
        attachmentJobs.remove(id)?.cancel()
        _state.update { it.copy(attachments = it.attachments.filterNot { item -> item.id == id }) }
    }
    private fun clearAttachments() {
        attachmentJobs.values.toList().forEach { it.cancel() }
        attachmentJobs.clear()
        _state.update { it.copy(attachments = emptyList()) }
    }

    fun send(text: String) {
        val typed = text.trim()
        val attachments = _state.value.attachments
        if (_state.value.isSending || attachments.any { it.reading || it.error != null }) return
        val combined = runCatching { space.sgym.core.model.CoachAttachments.combine(typed, attachments) }.getOrElse { error ->
            _state.update { it.copy(error = error.message) }; return
        }
        val message = combined.text
        if (message.isBlank()) return
        val history = _state.value.messages
        val user = CoachMessage(UUID.randomUUID().toString(), CoachRole.USER, typed,
            attachmentNames = attachments.filter { !it.text.isNullOrBlank() }.map { it.name },
            attachedText = if (typed.isEmpty()) message else message.removePrefix(typed).trimStart())
        val assistantId = UUID.randomUUID().toString()
        val assistant = CoachMessage(assistantId, CoachRole.ASSISTANT, "")
        _state.update { it.copy(messages = it.messages + user + assistant, isSending = true, attachments = emptyList(), error = null, retryText = null) }

        val snapshot = _state.value
        sending = viewModelScope.launch {
            try {
                coach.stream(message, snapshot.modelId, history, snapshot.threadId).collect { event ->
                    when (event) {
                        is CoachStreamEvent.Chunk -> updateMessage(assistantId) { it.copy(content = it.content + event.text) }
                        is CoachStreamEvent.Activity -> updateMessage(assistantId) { it.copy(activity = applyActivity(it.activity, event.event)) }
                        is CoachStreamEvent.Done -> updateMessage(assistantId) {
                            it.copy(
                                followUps = event.followUps.take(3),
                                model = event.model,
                                activity = it.activity.map { step -> if (step.status == CoachStepStatus.RUNNING) step.copy(status = CoachStepStatus.DONE) else step },
                            )
                        }
                    }
                }
            } catch (cancelled: CancellationException) {
                // Keep what arrived; drop an answer that never started.
                _state.update { s -> s.copy(messages = s.messages.filterNot { it.id == assistantId && it.content.isBlank() }) }
                throw cancelled
            } catch (error: Throwable) {
                // A partial answer would read like a complete one, so remove it.
                _state.update { s ->
                    if (s.threadId != snapshot.threadId) s else s.copy(
                        attachments = attachments,
                        messages = s.messages.filterNot { it.id == assistantId || it.id == user.id },
                        error = error.message ?: "The coach could not respond right now.",
                        retryText = typed,
                    )
                }
            } finally {
                if (_state.value.threadId == snapshot.threadId) {
                    _state.update { it.copy(isSending = false) }
                    saveCurrentThread()
                }
            }
        }
    }

    private fun updateMessage(id: String, transform: (CoachMessage) -> CoachMessage) {
        _state.update { s -> s.copy(messages = s.messages.map { if (it.id == id) transform(it) else it }) }
    }

    private fun saveCurrentThread() {
        _state.update { s ->
            if (s.messages.isEmpty()) return@update s
            val first = s.messages.first { it.role == CoachRole.USER }
            val title = first.content.ifBlank { first.attachmentNames.joinToString(", ") }.lineSequence().first().take(60)
            val thread = CoachThread(s.threadId, title, s.messages, System.currentTimeMillis())
            s.copy(threads = listOf(thread) + s.threads.filterNot { it.id == s.threadId })
        }
        persist()
    }

    private fun persist() {
        val id = userId ?: return
        val threads = _state.value.threads
        viewModelScope.launch { runCatching { coach.saveThreads(id, threads) } }
    }

    override fun onCleared() {
        stop()
        clearAttachments()
    }
}

/** Mirrors the iOS activity list: one step per tool, updated as it runs. */
internal fun applyActivity(steps: List<CoachActivityStep>, event: JsonObject): List<CoachActivityStep> {
    val type = event.string("type") ?: return steps
    val tool = event.string("tool") ?: "training data"
    val label = coachToolLabel(tool)
    val running = steps.indexOfLast { it.tool == tool && it.status == CoachStepStatus.RUNNING }
    return when (type) {
        "tool_selected" -> steps + CoachActivityStep(tool, "Choosing $label")
        "tool_start" ->
            if (running >= 0) steps.replace(running) { it.copy(title = "Checking $label") }
            else steps + CoachActivityStep(tool, "Checking $label")
        "tool_done" -> {
            val error = event.string("error")
            val done = CoachActivityStep(
                tool = tool,
                title = if (error == null) "Checked $label" else "Couldn't check $label",
                status = if (error == null) CoachStepStatus.DONE else CoachStepStatus.ERROR,
                detail = error,
            )
            if (running >= 0) steps.replace(running) { done } else steps + done
        }
        else -> steps
    }
}

private fun JsonObject.string(key: String): String? = runCatching { get(key)?.jsonPrimitive?.contentOrNull }.getOrNull()

private inline fun <T> List<T>.replace(index: Int, transform: (T) -> T): List<T> =
    mapIndexed { i, item -> if (i == index) transform(item) else item }

/** Used until `coachModels:listAllowed` answers (or if it can't). */
private val FALLBACK_MODELS = listOf(CoachModel("openai/gpt-6-luna", "GPT-6 Luna"))
