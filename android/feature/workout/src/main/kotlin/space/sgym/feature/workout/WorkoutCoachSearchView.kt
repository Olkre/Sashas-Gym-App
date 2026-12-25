package space.sgym.feature.workout

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import space.sgym.core.data.CoachRepository
import space.sgym.core.data.CoachStreamEvent
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.CoachModel
import space.sgym.core.model.CoachRole
import space.sgym.core.model.Exercise
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.WorkoutDraft

/** Pure heuristics matching `ios/FastGym/WorkoutCoachSearchView.swift`. */
object WorkoutCoachSearch {
    private val starterWords = setOf(
        "what", "how", "why", "should", "can", "could", "which", "recommend", "suggest", "plan",
        "сплануй", "help", "log", "record", "add", "запиши", "додай", "що", "як", "чи", "порадь",
    )

    fun isQuestion(text: String): Boolean {
        val clean = text.trim()
        if (clean.isEmpty()) return false
        val words = clean.lowercase().split(Regex("[^\\p{L}]+")).filter { it.isNotEmpty() }
        val first = words.firstOrNull() ?: return false
        return clean.length > 44 ||
            words.size > 6 ||
            clean.contains("?") ||
            (words.size >= 2 && words[0] == "based" && words[1] == "on") ||
            first in starterWords
    }

    fun editsStartTime(text: String): Boolean {
        val value = text.lowercase()
        val prefixes = listOf("when", "what time", "коли")
        if (prefixes.any { value.startsWith(it) }) return false
        val triggers = listOf(
            "start time", "started at", "started my workout", "started my session",
            "started training", "started the workout", "started the session", "початок тренування",
        )
        return triggers.any { value.contains(it) }
    }

    fun proposedStartMillis(text: String, currentMillis: Long, nowMillis: Long = System.currentTimeMillis()): Long {
        val value = text.lowercase()
        val rel = Regex("(\\d{1,3})\\s*(min(?:ute)?s?|hours?|hrs?)\\s+ago").find(value)
        if (rel != null) {
            val n = rel.groupValues[1].toLongOrNull() ?: 0L
            val sec = if (rel.groupValues[2].startsWith("m")) n * 60L else n * 3600L
            return nowMillis - sec * 1000L
        }
        return currentMillis
    }

    fun workoutContext(draft: WorkoutDraft?): String {
        if (draft == null) return "No workout is in progress."
        val lines = mutableListOf(
            "Current live workout (including local changes), started at ${Instant.ofEpochMilli(draft.startedAtMillis)}:",
        )
        for (ex in draft.exercises) {
            val sets = ex.sets.map { set ->
                val m = set.metrics
                when (m.kind) {
                    MetricsKind.HOLDS -> "${m.durationSeconds ?: 0} seconds"
                    MetricsKind.CARDIO, MetricsKind.ACTIVITY -> "${m.durationMinutes ?: 0} minutes, ${m.distanceMiles ?: 0} miles"
                    MetricsKind.STRENGTH -> "${m.reps ?: 0} reps at ${m.weightLb ?: 0} lb"
                }
            }
            lines += "- ${ex.name}: ${if (sets.isEmpty()) "no sets logged yet (unperformed)" else sets.joinToString(", ")}"
        }
        return lines.joinToString("\n").take(12_000)
    }

    fun matchingExercises(prose: String, catalog: List<Exercise>): List<Exercise> {
        val lower = prose.lowercase()
        return catalog.filter { !it.isArchived && it.name.length >= 4 && lower.contains(it.name.lowercase()) }
            .distinctBy { it.id }
            .take(6)
    }
}

data class WorkoutCoachSearchUiState(
    val query: String = "",
    val answer: String = "",
    val streaming: Boolean = false,
    val error: String? = null,
    val proposedStartMillis: Long? = null,
)

@HiltViewModel
class WorkoutCoachSearchViewModel @Inject constructor(
    private val coach: CoachRepository,
) : ViewModel() {

    private val _state = MutableStateFlow(WorkoutCoachSearchUiState())
    val state: StateFlow<WorkoutCoachSearchUiState> = _state.asStateFlow()
    private var job: Job? = null

    fun ask(question: String, draft: WorkoutDraft?) {
        val trimmed = question.trim()
        if (trimmed.isEmpty()) return
        job?.cancel()
        val proposed = if (WorkoutCoachSearch.editsStartTime(trimmed) && draft != null) {
            WorkoutCoachSearch.proposedStartMillis(trimmed, draft.startedAtMillis)
        } else {
            null
        }
        _state.value = WorkoutCoachSearchUiState(
            query = trimmed,
            streaming = true,
            proposedStartMillis = proposed,
        )
        job = viewModelScope.launch {
            try {
                val modelId = runCatching { coach.models().firstOrNull()?.id }.getOrNull() ?: "openai/gpt-6-luna"
                val msg = space.sgym.core.model.CoachMessage(id = "q", role = CoachRole.USER, content = trimmed)
                coach.stream(
                    message = trimmed,
                    model = modelId,
                    history = listOf(msg),
                    conversationId = "workout-search-${System.currentTimeMillis()}",
                    mode = "workoutSearch",
                    workoutContext = WorkoutCoachSearch.workoutContext(draft),
                ).collect { event ->
                    when (event) {
                        is CoachStreamEvent.Chunk -> _state.update { it.copy(answer = it.answer + event.text) }
                        is CoachStreamEvent.Done -> _state.update { it.copy(streaming = false) }
                        is CoachStreamEvent.Activity -> Unit
                    }
                }
                _state.update { it.copy(streaming = false) }
            } catch (c: CancellationException) {
                throw c
            } catch (e: Exception) {
                _state.update { it.copy(streaming = false, error = e.message ?: "Coach couldn't answer right now.") }
            }
        }
    }

    fun clear() {
        job?.cancel()
        _state.value = WorkoutCoachSearchUiState()
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun WorkoutCoachSearchSection(
    searchText: String,
    draft: WorkoutDraft?,
    catalog: List<Exercise>,
    onAddAndOpen: (Exercise) -> Unit,
    onUpdateStartTime: (Long) -> Unit,
    modifier: Modifier = Modifier,
    viewModel: WorkoutCoachSearchViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val cleanQuery = searchText.trim()
    val timeFormatter = remember { DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withZone(ZoneId.systemDefault()) }
    var dismissed by remember(cleanQuery) { mutableStateOf(false) }
    if (dismissed || cleanQuery.isEmpty()) return

    val showAskPrompt = state.query != cleanQuery && !state.streaming && WorkoutCoachSearch.isQuestion(cleanQuery)
    val showAnswerCard = state.query == cleanQuery && (state.streaming || state.answer.isNotBlank() || state.error != null)
    if (!showAskPrompt && !showAnswerCard) return

    Card(
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp),
        shape = RoundedCornerShape(18.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(FastIcons.Sparkles, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
                Text("Coach", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                if (showAnswerCard) {
                    IconButton(onClick = { viewModel.clear(); dismissed = true }, modifier = Modifier.size(28.dp)) {
                        Icon(FastIcons.Xmark, contentDescription = "Close", modifier = Modifier.size(16.dp))
                    }
                }
            }
            if (showAskPrompt) {
                Button(onClick = { viewModel.ask(cleanQuery, draft) }, modifier = Modifier.fillMaxWidth()) {
                    Text("Ask Coach: \"$cleanQuery\"")
                }
            } else {
                if (state.streaming && state.answer.isEmpty()) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        CircularProgressIndicator(Modifier.size(14.dp), strokeWidth = 2.dp)
                        Text("Thinking…", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                if (state.answer.isNotBlank()) {
                    Text(state.answer.trim(), style = MaterialTheme.typography.bodyMedium)
                }
                state.error?.let {
                    Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                }
                state.proposedStartMillis?.let { proposed ->
                    OutlinedButton(onClick = { onUpdateStartTime(proposed) }) {
                        Text("Set start time to ${timeFormatter.format(Instant.ofEpochMilli(proposed))}")
                    }
                }
                if (!state.streaming && state.answer.isNotBlank()) {
                    val recs = remember(state.answer, catalog) { WorkoutCoachSearch.matchingExercises(state.answer, catalog) }
                    if (recs.isNotEmpty()) {
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            recs.forEach { ex ->
                                AssistChip(onClick = { onAddAndOpen(ex) }, label = { Text("Add ${ex.name}") })
                            }
                        }
                    }
                }
            }
        }
    }
}
