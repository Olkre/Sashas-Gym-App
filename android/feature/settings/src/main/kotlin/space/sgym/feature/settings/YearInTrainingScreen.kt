package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.*
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.LocalDate
import java.time.Month
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale
import space.sgym.core.model.YearInTraining

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun YearInTrainingScreen(onBack: () -> Unit, viewModel: YearInTrainingViewModel = hiltViewModel()) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    Scaffold(topBar = {
        TopAppBar(title = { Text("Year in training") }, navigationIcon = {
            IconButton(onClick = onBack) { Icon(FastIcons.Back, "Back") }
        })
    }) { padding ->
        when {
            state.loading -> Box(Modifier.padding(padding).padding(24.dp)) { CircularProgressIndicator() }
            state.error != null -> Text(state.error.orEmpty(), Modifier.padding(padding).padding(24.dp))
            else -> state.data?.let { YearInTrainingContent(it, Modifier.padding(padding), state.insights, state.historyNotice) }
        }
    }
}

@Composable
internal fun YearInTrainingContent(
    data: YearInTraining,
    modifier: Modifier = Modifier,
    insights: space.sgym.core.model.YearTrainingInsights? = null,
    historyNotice: String? = null,
) {
    val locale = Locale.getDefault()
    fun decimal(value: Double) = String.format(locale, "%.1f", value)
    LazyColumn(
        modifier = modifier.fillMaxSize(),
        contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        item { Text("${data.year} · Jan 1 – ${data.today.format(DateTimeFormatter.ofPattern("MMM d", locale))}") }
        item {
            YearCard("Workouts") {
                Text("${data.workouts}", style = MaterialTheme.typography.displayLarge)
                Text("${data.activeDays} active ${if (data.activeDays == 1) "day" else "days"} of ${data.elapsedDays}")
                Text("Best streak this year: ${data.longestStreak} ${if (data.longestStreak == 1) "day" else "days"}")
                Text("Current streak: ${data.currentStreak} ${if (data.currentStreak == 1) "day" else "days"}")
                if (data.workouts == 0) Text("Your completed workouts will appear here.")
            }
        }
        item {
            YearCard("Averages") {
                Text("${decimal(data.perWeek)} workouts per week")
                Text("${decimal(data.perMonth)} workouts per month")
                if (data.previousWorkouts > 0) {
                    Text("Last 4 weeks: ${data.recentWorkouts} workouts · previous 4: ${data.previousWorkouts}")
                }
            }
        }
        item { YearCard("Workout days") { YearActivityGrid(data) } }
        item {
            YearCard("Monthly workouts") {
                data.monthly.forEachIndexed { index, count ->
                    if (index < data.today.monthValue) {
                        CountBar(Month.of(index + 1).getDisplayName(TextStyle.FULL, locale), count, data.monthly.maxOrNull() ?: 0)
                    }
                }
            }
        }
        item {
            YearCard("Favorite day") {
                val firstDay = WeekFields.of(locale).firstDayOfWeek
                (0L..6L).forEach { offset ->
                    val day = firstDay.plus(offset)
                    CountBar(day.getDisplayName(TextStyle.FULL, locale), data.weekdays.getValue(day), data.weekdays.values.maxOrNull() ?: 0)
                }
            }
        }
        historyNotice?.let { notice -> item { Text(notice, style = MaterialTheme.typography.bodySmall) } }
        insights?.let { stats ->
            item {
                YearCard("Sessions") {
                    Text("${stats.totalSets} total sets · ${decimal(stats.setsPerWorkout)} sets per workout")
                    stats.usualHour?.let { hour ->
                        Text("Usual start: ${java.time.LocalTime.of(hour, 0).format(DateTimeFormatter.ofLocalizedTime(java.time.format.FormatStyle.SHORT))}")
                    }
                    stats.averageMinutes?.let { average ->
                        Text("${decimal(stats.totalMinutes / 60)} hours total · ${decimal(average)} minutes average")
                        Text("${decimal(stats.hoursPerWeek)} hours per week")
                        Text("Duration includes sessions lasting 5 minutes to 5 hours.", style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
            if (stats.favorites.isNotEmpty()) item {
                YearCard("Muscles") {
                    Text("Favorites", style = MaterialTheme.typography.titleSmall)
                    stats.favorites.forEach { (name, sets) -> Text("$name · ${decimal(sets)} weighted sets") }
                    Text("Neglected lately", style = MaterialTheme.typography.titleSmall)
                    stats.neglected.forEach { (name, last) ->
                        Text("$name · ${last?.atZone(java.time.ZoneId.systemDefault())?.toLocalDate()?.toString() ?: "Not this year"}")
                    }
                    Text("Growing", style = MaterialTheme.typography.titleSmall)
                    if (stats.growing.isEmpty()) Text("No muscle is up on the 8 weeks before.")
                    stats.growing.forEach { (name, percent) -> Text("$name · +${decimal(percent)}%") }
                    Text("Sets are weighted by muscle activation. Neglected and growing use the last 8 weeks versus the 8 before.", style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        item { Text("Counts include completed workouts this year.", style = MaterialTheme.typography.bodySmall) }
    }
}

@Composable
private fun YearCard(title: String, content: @Composable ColumnScope.() -> Unit) {
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            content()
        }
    }
}

@Composable
private fun CountBar(label: String, count: Int, maximum: Int) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("$label: $count", style = MaterialTheme.typography.bodyMedium)
        LinearProgressIndicator(
            progress = { if (maximum > 0) count.toFloat() / maximum else 0f },
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun YearActivityGrid(data: YearInTraining) {
    val first = LocalDate.of(data.year, 1, 1)
    val weekday = WeekFields.of(Locale.getDefault()).firstDayOfWeek
    val offset = (first.dayOfWeek.value - weekday.value + 7) % 7
    val start = first.minusDays(offset.toLong())
    val columns = (data.today.dayOfYear + offset + 6) / 7
    val primary = MaterialTheme.colorScheme.primary
    val empty = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f)
    val scroll = rememberScrollState()
    LaunchedEffect(data.year, scroll.maxValue) { scroll.scrollTo(scroll.maxValue) }
    Row(Modifier.horizontalScroll(scroll), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        repeat(columns) { week ->
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                val firstOfMonth = (0L..6L).map { start.plusDays(week * 7L + it) }.firstOrNull { it.year == data.year && it.dayOfMonth == 1 }
                Box(Modifier.width(12.dp).height(18.dp)) {
                    if (firstOfMonth != null) Text(firstOfMonth.month.getDisplayName(TextStyle.SHORT, Locale.getDefault()),
                        fontSize = 10.sp, maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Visible)
                }
                repeat(7) { day ->
                    val date = start.plusDays((week * 7 + day).toLong())
                    val count = data.workoutDays[date] ?: 0
                    val visible = date.year == data.year && !date.isAfter(data.today)
                    Box(Modifier.size(12.dp).semantics {
                        if (visible) contentDescription = "$date: $count workouts"
                    }.background(
                        when {
                            !visible -> androidx.compose.ui.graphics.Color.Transparent
                            count == 0 -> empty
                            else -> primary.copy(alpha = when (count) { 1 -> 0.4f; 2 -> 0.7f; else -> 1f })
                        }, RoundedCornerShape(3.dp),
                    ))
                }
            }
        }
    }
    Text("Each square is a day. Darker squares mean more workouts.", style = MaterialTheme.typography.bodySmall)
}
