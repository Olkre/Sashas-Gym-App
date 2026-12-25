package space.sgym.feature.settings

import space.sgym.core.designsystem.FastIcons
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import kotlin.math.abs
import kotlin.math.roundToInt
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.model.BodyWeight
import space.sgym.core.model.BodyWeightEntry
import space.sgym.core.model.BodyWeightGoal
import space.sgym.core.model.BodyWeightTrend
import space.sgym.core.model.WeightUnit

private val Ranges = listOf(7 to "7D", 30 to "30D", 90 to "90D", 0 to "All")

/** Body weight tracker, aligned with iOS `BodyWeightView`: baseline trend, streak dots, goal progress, comparisons, and history. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BodyWeightScreen(
    onBack: () -> Unit,
    viewModel: BodyWeightViewModel = hiltViewModel(),
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(Unit) { viewModel.messages.collect { snackbar.showSnackbar(it) } }
    var showEntry by rememberSaveable { mutableStateOf(false) }
    var showGoalDialog by rememberSaveable { mutableStateOf(false) }
    var range by rememberSaveable { mutableIntStateOf(30) }
    val unit = state.unit
    val dates = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withZone(ZoneId.systemDefault()) }
    val shortDates = remember { DateTimeFormatter.ofPattern("MMM d") }
    val mediumDates = remember { DateTimeFormatter.ofPattern("MMM d, yyyy").withZone(ZoneId.systemDefault()) }
    val now = remember(state.entries) { Instant.now() }
    val trend = remember(state.entries, now) { BodyWeightTrend(state.entries, now) }

    Scaffold(
        snackbarHost = { SnackbarHost(snackbar) },
        topBar = {
            TopAppBar(
                title = { Text("Body weight") },
                navigationIcon = {
                    IconButton(onClick = onBack) { Icon(FastIcons.Back, contentDescription = "Back") }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            Modifier.fillMaxSize().testTag("body_weight"),
            contentPadding = PaddingValues(
                start = 16.dp,
                end = 16.dp,
                top = padding.calculateTopPadding() + 8.dp,
                bottom = padding.calculateBottomPadding() + 24.dp,
            ),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                LatestCard(
                    latest = state.entries.lastOrNull(),
                    unit = unit,
                    date = state.entries.lastOrNull()?.let { dates.format(it.recordedAt) },
                    trend = trend,
                    onLog = { viewModel.clearEntryError(); showEntry = true },
                )
            }
            item {
                GoalCard(
                    goal = state.goal,
                    trend = trend,
                    unit = unit,
                    now = now,
                    dateFormatter = mediumDates,
                    onEdit = { showGoalDialog = true },
                )
            }
            item {
                val period = trend.period(lastDays = range.takeIf { it > 0 }, now = now)
                SectionCard("Progress") {
                    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                        Ranges.forEachIndexed { index, (days, label) ->
                            SegmentedButton(
                                selected = range == days,
                                onClick = { range = days },
                                shape = SegmentedButtonDefaults.itemShape(index, Ranges.size),
                            ) { Text(label) }
                        }
                    }
                    if (period != null) {
                        val rangeTitle = if (range > 0) "Last $range days" else "All time"
                        Text(
                            rangeTitle.uppercase(),
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(top = 4.dp),
                        )
                        val primaryText = period.changeLb?.let { BodyWeight.arrowChange(it, unit) }
                            ?: BodyWeight.display(period.days.first().weightLb, unit)
                        val highlightToward = period.changeLb?.let { change ->
                            state.goal?.isToward(change) == true && abs(unit.fromLb(change)) >= 0.05
                        } ?: false
                        Text(
                            primaryText,
                            style = MaterialTheme.typography.headlineMedium,
                            fontWeight = FontWeight.Bold,
                            color = if (highlightToward) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                        )
                        val paceParts = buildList {
                            period.weeklyRateLb?.let { add("${BodyWeight.arrowChange(it, unit)} a week") }
                            if (period.changeLb != null) {
                                add("from ${BodyWeight.display(period.days.first().weightLb, unit)}")
                            } else {
                                add("Only one weigh-in in this period")
                            }
                        }
                        Text(
                            paceParts.joinToString(" · "),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        if (period.days.size >= 2) {
                            TrendChart(
                                days = period.days,
                                hasBaseline = trend.hasBaseline,
                                goalLb = state.goal?.targetLb,
                                unit = unit,
                                modifier = Modifier.fillMaxWidth().height(180.dp).padding(top = 8.dp),
                            )
                            if (trend.hasBaseline) {
                                Text(
                                    "The line is your 7-day baseline. Dots are single weigh-ins; day-to-day swings are normal.",
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                        Spacer(Modifier.height(4.dp))
                        StatsGrid(period = period, unit = unit, shortDates = shortDates)
                    } else {
                        Text(
                            "No weigh-ins in this period.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(vertical = 20.dp),
                        )
                    }
                }
            }
            if (trend.days.size >= 2) {
                item {
                    ChangesCard(trend = trend, goal = state.goal, unit = unit, now = now, dateFormatter = shortDates)
                }
            }
            item {
                Text(
                    "History",
                    style = MaterialTheme.typography.titleMedium,
                    modifier = Modifier.padding(top = 8.dp),
                )
            }
            when {
                state.loading -> item { Text("Loading…", color = MaterialTheme.colorScheme.onSurfaceVariant) }
                state.entries.isEmpty() -> item {
                    Text(
                        state.error ?: "Your measurements will appear here.",
                        color = if (state.error != null) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                else -> {
                    items(state.entries.asReversed(), key = { it.id }) { entry ->
                        val value = BodyWeight.display(entry.weightLb, unit)
                        val date = dates.format(entry.recordedAt)
                        ListItem(
                            modifier = Modifier.animateItem(),
                            headlineContent = { Text(date) },
                            trailingContent = {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(value, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
                                    IconButton(onClick = { viewModel.delete(entry) }) {
                                        Icon(
                                            FastIcons.Trash,
                                            contentDescription = "Delete $value from $date",
                                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                                        )
                                    }
                                }
                            },
                        )
                    }
                    item {
                        Text(
                            "Showing up to your 180 most recent measurements.",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }
    }

    if (showEntry) {
        LogWeightDialog(
            unit = unit,
            initialWeightLb = state.entries.lastOrNull()?.weightLb,
            isSaving = viewModel.isSaving,
            error = viewModel.entryError,
            onSave = { text, date -> viewModel.save(text, date) { showEntry = false } },
            onDismiss = { showEntry = false },
        )
    }

    if (showGoalDialog) {
        GoalWeightDialog(
            unit = unit,
            currentGoal = state.goal,
            onSave = { text -> viewModel.saveGoal(text, trend.currentLb) { showGoalDialog = false } },
            onRemove = { viewModel.removeGoal(); showGoalDialog = false },
            onDismiss = { showGoalDialog = false },
        )
    }
}

@Composable
private fun LatestCard(
    latest: BodyWeightEntry?,
    unit: WeightUnit,
    date: String?,
    trend: BodyWeightTrend,
    onLog: () -> Unit,
) {
    val insight = remember(trend, unit) {
        val current = trend.currentLb
        when {
            current == null -> "Weigh in when you can to track your baseline."
            trend.hasBaseline -> {
                val base = BodyWeight.display(current, unit)
                trend.weeklyChangeLb?.let { change ->
                    val diff = abs(unit.fromLb(change))
                    if (diff < 0.05) "7-day baseline is $base — steady from last week."
                    else "7-day baseline is $base, ${BodyWeight.arrowChange(change, unit)} from last week."
                } ?: "7-day baseline is $base."
            }
            trend.daysToBaseline == 1 -> "Log 1 more day this week to smooth out daily swings with a 7-day baseline."
            else -> "Log ${trend.daysToBaseline} more days this week to smooth out daily swings with a 7-day baseline."
        }
    }
    Card(
        shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
    ) {
        Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        "LATEST WEIGHT",
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            latest?.let { "%.1f".format(unit.fromLb(it.weightLb)) } ?: "—",
                            fontSize = 42.sp,
                            lineHeight = 46.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.testTag("body_weight_latest"),
                        )
                        Text(
                            unit.symbol,
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(bottom = 8.dp),
                        )
                    }
                    if (date != null) {
                        Text(date, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                Box(
                    Modifier.size(52.dp).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        painterResource(DesignR.drawable.ic_scale),
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(26.dp),
                    )
                }
            }
            Text(insight, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                trend.lastWeek.forEach { done ->
                    Box(
                        Modifier
                            .size(10.dp)
                            .background(
                                if (done) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant,
                                CircleShape,
                            ),
                    )
                }
                Text(
                    if (trend.streak >= 2) "${trend.streak}-day weigh-in streak" else "Last 7 days",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(start = 4.dp),
                )
            }
            Button(onClick = onLog, modifier = Modifier.fillMaxWidth().testTag("body_weight_log")) {
                Icon(FastIcons.Plus, contentDescription = null, modifier = Modifier.size(18.dp))
                Text(
                    if (trend.loggedToday) "Log weight" else "Log today's weight",
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(start = 6.dp),
                )
            }
        }
    }
}

@Composable
private fun GoalCard(
    goal: BodyWeightGoal?,
    trend: BodyWeightTrend,
    unit: WeightUnit,
    now: Instant,
    dateFormatter: DateTimeFormatter,
    onEdit: () -> Unit,
) {
    val current = trend.currentLb
    SectionCard("Goal") {
        if (goal != null && current != null) {
            val reached = goal.reached(current)
            val headline = if (reached) {
                "Goal reached — ${BodyWeight.display(goal.targetLb, unit)}"
            } else {
                "${BodyWeight.display(goal.remainingLb(current), unit)} to goal"
            }
            Text(headline, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            LinearProgressIndicator(
                progress = { goal.progress(current).toFloat() },
                modifier = Modifier.fillMaxWidth().height(8.dp),
            )
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(
                    "Start ${BodyWeight.display(goal.startLb, unit)}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Text(
                    "Goal ${BodyWeight.display(goal.targetLb, unit)}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            if (!reached) {
                val rate = trend.period(30, now)?.weeklyRateLb ?: trend.period(90, now)?.weeklyRateLb
                if (rate != null) {
                    val eta = goal.estimatedDate(current, rate, now)
                    val paceText = when {
                        eta != null -> "At this pace, around ${dateFormatter.format(eta)}"
                        !goal.isToward(rate) -> "Recent trend is heading away from your goal"
                        else -> null
                    }
                    if (paceText != null) {
                        Text(
                            paceText,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        }
        OutlinedButton(onClick = onEdit, enabled = current != null, modifier = Modifier.fillMaxWidth()) {
            Text(if (goal == null) "Set a goal weight" else "Change goal")
        }
    }
}

@Composable
private fun StatsGrid(
    period: BodyWeightTrend.Period,
    unit: WeightUnit,
    shortDates: DateTimeFormatter,
) {
    val consistency = ((period.days.size.toDouble() / period.spanDays) * 100).roundToInt().coerceAtMost(100)
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile("Average", BodyWeight.display(period.averageLb, unit), null, Modifier.weight(1f))
            StatTile("Weigh-ins", "${period.days.size} of ${period.spanDays} days", "$consistency% of days", Modifier.weight(1f))
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile("Lowest", BodyWeight.display(period.lowest.weightLb, unit), shortDates.format(period.lowest.date), Modifier.weight(1f))
            StatTile("Highest", BodyWeight.display(period.highest.weightLb, unit), shortDates.format(period.highest.date), Modifier.weight(1f))
        }
    }
}

@Composable
private fun StatTile(title: String, value: String, note: String?, modifier: Modifier = Modifier) {
    Surface(
        shape = RoundedCornerShape(14.dp),
        color = MaterialTheme.colorScheme.surfaceContainer,
        modifier = modifier,
    ) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(note ?: " ", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun ChangesCard(
    trend: BodyWeightTrend,
    goal: BodyWeightGoal?,
    unit: WeightUnit,
    now: Instant,
    dateFormatter: DateTimeFormatter,
) {
    val spans = listOf(7 to "7 days", 30 to "30 days", 90 to "90 days", 365 to "1 year")
    val rows = spans.mapNotNull { (days, label) -> trend.change(days, now)?.let { label to it } }
    SectionCard("Changes") {
        rows.forEach { (label, changeLb) ->
            ComparisonRow(label, null, changeLb, goal, unit)
        }
        val first = trend.days.firstOrNull()
        val last = trend.days.lastOrNull()
        if (first != null && last != null && first != last) {
            ComparisonRow("Since first weigh-in", dateFormatter.format(first.date), last.weightLb - first.weightLb, goal, unit)
        }
        Text(
            "Your latest weigh-in compared with the closest one to each point.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun ComparisonRow(
    label: String,
    note: String?,
    changeLb: Double,
    goal: BodyWeightGoal?,
    unit: WeightUnit,
) {
    val toward = goal?.isToward(changeLb) == true && abs(unit.fromLb(changeLb)) >= 0.05
    Row(
        Modifier.fillMaxWidth().padding(vertical = 4.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column {
            Text(label, style = MaterialTheme.typography.bodyMedium)
            if (note != null) Text(note, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Text(
            BodyWeight.arrowChange(changeLb, unit),
            style = MaterialTheme.typography.bodyMedium,
            fontWeight = FontWeight.SemiBold,
            color = if (toward) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
        )
    }
}

@Composable
private fun SectionCard(title: String, content: @Composable () -> Unit) {
    Card(
        shape = RoundedCornerShape(22.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
    ) {
        Column(Modifier.fillMaxWidth().padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            content()
        }
    }
}

/** Daily weigh-in dots plus the 7-day baseline trend line and optional dashed goal reference line. */
@Composable
private fun TrendChart(
    days: List<BodyWeightTrend.Day>,
    hasBaseline: Boolean,
    goalLb: Double?,
    unit: WeightUnit,
    modifier: Modifier = Modifier,
) {
    val color = MaterialTheme.colorScheme.primary
    val goalColor = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.55f)
    val rawValues = days.map { unit.fromLb(it.weightLb) }
    val baseValues = days.map { unit.fromLb(if (hasBaseline) it.baselineLb else it.weightLb) }
    val all = rawValues + baseValues
    val low = all.min()
    val high = all.max()
    val headroom = maxOf((high - low) * 0.2, 1.0)
    val targetVisible = goalLb?.let { unit.fromLb(it) }?.takeIf { it >= low - headroom * 6 && it <= high + headroom * 6 }
    val bottom = minOf(low, targetVisible ?: low) - headroom
    val top = maxOf(high, targetVisible ?: high) + headroom
    val firstDate = days.first().date
    val spanDays = ChronoUnit.DAYS.between(firstDate, days.last().date).coerceAtLeast(1)

    Column(modifier.semantics { contentDescription = "Body weight trend, ${days.size} measurements" }) {
        Text(
            "%.1f %s".format(maxOf(high, targetVisible ?: high), unit.symbol),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Canvas(Modifier.fillMaxWidth().weight(1f).padding(vertical = 6.dp)) {
            fun yFor(value: Double) = size.height * (1f - ((value - bottom) / (top - bottom)).toFloat())
            fun xFor(day: BodyWeightTrend.Day) =
                size.width * ChronoUnit.DAYS.between(firstDate, day.date).toFloat() / spanDays.toFloat()

            if (targetVisible != null) {
                val y = yFor(targetVisible)
                drawLine(
                    goalColor,
                    Offset(0f, y),
                    Offset(size.width, y),
                    strokeWidth = 1.5.dp.toPx(),
                    pathEffect = PathEffect.dashPathEffect(floatArrayOf(10f, 10f)),
                )
            }
            val linePoints = days.mapIndexed { index, day -> Offset(xFor(day), yFor(baseValues[index])) }
            val path = Path().apply {
                moveTo(linePoints.first().x, linePoints.first().y)
                linePoints.drop(1).forEach { lineTo(it.x, it.y) }
            }
            drawPath(path, color, style = Stroke(width = 2.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            days.forEachIndexed { index, day ->
                drawCircle(
                    color.copy(alpha = if (hasBaseline) 0.35f else 1f),
                    radius = 3.dp.toPx(),
                    center = Offset(xFor(day), yFor(rawValues[index])),
                )
            }
        }
        Text(
            "%.1f %s".format(minOf(low, targetVisible ?: low), unit.symbol),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LogWeightDialog(
    unit: WeightUnit,
    initialWeightLb: Double?,
    isSaving: Boolean,
    error: String?,
    onSave: (String, LocalDate) -> Unit,
    onDismiss: () -> Unit,
) {
    var weight by rememberSaveable {
        mutableStateOf(initialWeightLb?.let { "%.1f".format(unit.fromLb(it)) }.orEmpty())
    }
    var dateEpochDay by rememberSaveable { mutableStateOf(LocalDate.now().toEpochDay()) }
    var pickingDate by rememberSaveable { mutableStateOf(false) }
    val date = LocalDate.ofEpochDay(dateEpochDay)
    val formatter = remember { DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM) }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Log weight") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    value = weight,
                    onValueChange = { weight = it },
                    label = { Text("Weight") },
                    suffix = { Text(unit.symbol) },
                    singleLine = true,
                    isError = error != null,
                    supportingText = error?.let { { Text(it) } },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                )
                HorizontalDivider()
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("Date", style = MaterialTheme.typography.bodyMedium)
                    TextButton(onClick = { pickingDate = true }) {
                        Icon(FastIcons.Calendar, contentDescription = null, modifier = Modifier.size(18.dp))
                        Text(formatter.format(date), modifier = Modifier.padding(start = 6.dp))
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { onSave(weight, date) }, enabled = !isSaving && weight.isNotBlank()) {
                Text(if (isSaving) "Saving…" else "Save")
            }
        },
        dismissButton = { TextButton(onClick = onDismiss, enabled = !isSaving) { Text("Cancel") } },
    )

    if (pickingDate) {
        val today = LocalDate.now()
        val maxMillis = today.plusDays(1).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() - 1
        val pickerState = rememberDatePickerState(
            initialSelectedDateMillis = date.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
            selectableDates = object : SelectableDates {
                override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= maxMillis
            },
        )
        DatePickerDialog(
            onDismissRequest = { pickingDate = false },
            confirmButton = {
                TextButton(
                    onClick = {
                        pickerState.selectedDateMillis?.let {
                            dateEpochDay = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toEpochDay()
                        }
                        pickingDate = false
                    },
                ) { Text("OK") }
            },
            dismissButton = { TextButton(onClick = { pickingDate = false }) { Text("Cancel") } },
        ) { DatePicker(state = pickerState) }
    }
}

@Composable
private fun GoalWeightDialog(
    unit: WeightUnit,
    currentGoal: BodyWeightGoal?,
    onSave: (String) -> Unit,
    onRemove: () -> Unit,
    onDismiss: () -> Unit,
) {
    var text by rememberSaveable {
        mutableStateOf(currentGoal?.let { "%.1f".format(unit.fromLb(it.targetLb)) }.orEmpty())
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Goal weight") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Progress is measured from where you are now.", style = MaterialTheme.typography.bodySmall)
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    label = { Text("Goal weight") },
                    suffix = { Text(unit.symbol) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                )
                if (currentGoal != null) {
                    TextButton(onClick = onRemove) {
                        Text("Remove goal", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { onSave(text) }, enabled = text.isNotBlank()) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}
