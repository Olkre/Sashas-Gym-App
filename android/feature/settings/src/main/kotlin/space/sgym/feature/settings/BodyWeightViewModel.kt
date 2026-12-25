package space.sgym.feature.settings

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import javax.inject.Inject
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import space.sgym.core.data.AuthRepository
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.SettingsRepository
import space.sgym.core.model.BodyWeight
import space.sgym.core.model.BodyWeightEntry
import space.sgym.core.model.BodyWeightGoal
import space.sgym.core.model.WeightUnit

data class BodyWeightUiState(
    val loading: Boolean = true,
    /** Oldest first. */
    val entries: List<BodyWeightEntry> = emptyList(),
    val unit: WeightUnit = WeightUnit.LB,
    val goal: BodyWeightGoal? = null,
    val accountKey: String? = null,
    val error: String? = null,
)

@OptIn(ExperimentalCoroutinesApi::class)
@HiltViewModel
class BodyWeightViewModel @Inject constructor(
    private val home: HomeRepository,
    private val settings: SettingsRepository,
    auth: AuthRepository,
) : ViewModel() {

    private val accountKeyFlow = auth.observeMe().onStart { emit(null) }.stateIn(
        viewModelScope,
        SharingStarted.WhileSubscribed(5_000),
        null,
    )

    private val goalFlow = accountKeyFlow.flatMapLatest { user ->
        settings.bodyWeightGoal(user?.id)
    }

    val uiState: StateFlow<BodyWeightUiState> = combine(
        home.observeBodyWeight(),
        settings.weightUnit,
        goalFlow,
        accountKeyFlow,
    ) { result, unit, goal, user ->
        BodyWeightUiState(
            loading = false,
            entries = result.getOrDefault(emptyList()),
            unit = unit,
            goal = goal,
            accountKey = user?.id,
            error = result.exceptionOrNull()?.let { "Couldn't load your measurements." },
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), BodyWeightUiState())

    var isSaving by mutableStateOf(false)
        private set

    /** Shown inside the Log weight dialog, so a failed save keeps what was typed. */
    var entryError by mutableStateOf<String?>(null)
        private set

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    fun clearEntryError() {
        entryError = null
    }

    fun save(text: String, date: LocalDate, onSaved: () -> Unit) {
        if (isSaving) return
        val pounds = BodyWeight.parseLb(text, uiState.value.unit)
        if (pounds == null) {
            entryError = "Enter a valid weight greater than zero and no more than 1,400 lb."
            return
        }
        isSaving = true
        viewModelScope.launch {
            home.addBodyWeight(pounds, recordedAt(date, LocalDate.now(), Instant.now()))
                .onSuccess { entryError = null; onSaved() }
                .onFailure { entryError = it.message ?: "Couldn't save the measurement." }
            isSaving = false
        }
    }

    fun saveGoal(text: String, currentLb: Double?, onSaved: () -> Unit) {
        val current = currentLb ?: return
        val target = BodyWeight.parseLb(text, uiState.value.unit)
        if (target == null) {
            viewModelScope.launch { _messages.send("Enter a valid weight greater than zero and no more than 1,400 lb.") }
            return
        }
        val key = uiState.value.accountKey
        val startLb = uiState.value.goal?.startLb ?: current
        viewModelScope.launch {
            settings.setBodyWeightGoal(key, BodyWeightGoal(targetLb = target, startLb = startLb))
            onSaved()
        }
    }

    fun removeGoal() {
        val key = uiState.value.accountKey
        viewModelScope.launch {
            settings.setBodyWeightGoal(key, null)
        }
    }

    fun delete(entry: BodyWeightEntry) {
        viewModelScope.launch {
            home.deleteBodyWeight(entry.id)
                .onFailure { _messages.send(it.message ?: "Couldn't delete the measurement.") }
        }
    }

    internal companion object {
        /** Today keeps the current time; an earlier day is recorded at noon so it stays on that date. */
        fun recordedAt(date: LocalDate, today: LocalDate, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Instant =
            if (!date.isBefore(today)) now else date.atTime(LocalTime.NOON).atZone(zone).toInstant()
    }
}
