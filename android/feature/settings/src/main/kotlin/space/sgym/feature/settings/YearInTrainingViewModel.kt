package space.sgym.feature.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dagger.hilt.android.lifecycle.HiltViewModel
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.onEach
import space.sgym.core.data.HomeRepository
import space.sgym.core.data.ExerciseRepository
import space.sgym.core.data.WorkoutRepository
import space.sgym.core.model.CalendarSummary
import space.sgym.core.model.YearHistory
import space.sgym.core.model.YearInTraining
import space.sgym.core.model.YearTrainingInsights

data class YearInTrainingUiState(
    val loading: Boolean = true,
    val data: YearInTraining? = null,
    val insights: YearTrainingInsights? = null,
    val historyNotice: String? = null,
    val error: String? = null,
)

@HiltViewModel
class YearInTrainingViewModel @Inject constructor(
    home: HomeRepository,
    history: WorkoutRepository,
    exercises: ExerciseRepository,
) : ViewModel() {
    private val yearHistory = MutableStateFlow<Result<YearHistory>?>(null)
    private var historyJob: Job? = null
    private var loadedDays: Map<LocalDate, Int>? = null
    private val calendar = home.observeCalendar(365).onEach { result ->
        val days = result.getOrNull()?.workoutDays
        if (days != null && (days != loadedDays || yearHistory.value?.isFailure == true)) {
            loadedDays = days
            historyJob?.cancel()
            historyJob = viewModelScope.launch { yearHistory.value = history.yearHistory(LocalDate.now().year, ZoneId.systemDefault()) }
        }
    }
    val uiState = combine(calendar, yearHistory, exercises.observeExercises()) { result, historyResult, catalog ->
        val now = Instant.now()
        val zone = ZoneId.systemDefault()
        val today = now.atZone(zone).toLocalDate()
        val loaded = historyResult?.getOrNull()
        val calendar = result.getOrNull()
        // Complete paginated history includes Jan 1 even on day 366; the rolling calendar is capped at 365.
        val dates = loaded?.takeIf { it.complete }?.sessions?.filter { !it.startedAt.isAfter(now) }
            ?.groupingBy { it.startedAt.atZone(zone).toLocalDate() }?.eachCount()
        val summary = if (dates != null) CalendarSummary(dates, calendar?.streak ?: 0, dates.values.sum()) else calendar
        YearInTrainingUiState(
            loading = false,
            data = summary?.let { YearInTraining.from(it, today) },
            insights = loaded?.let { YearTrainingInsights.build(it.sessions, catalog, now, zone) },
            historyNotice = when {
                historyResult == null -> "Loading session insights…"
                historyResult.isFailure -> "Session insights couldn't load. Reopen this page to retry."
                loaded?.complete == false -> "Session insights cover only the most recent 800 workouts."
                else -> null
            },
            error = if (summary == null) "Couldn't load your year in training. Please reopen this page to retry." else null,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), YearInTrainingUiState())
}
