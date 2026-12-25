package space.sgym.core.designsystem.chart

import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import space.sgym.core.designsystem.RecordColor
import space.sgym.core.designsystem.recordTint
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import space.sgym.core.designsystem.R as DesignR
import space.sgym.core.designsystem.HoldToCopySet
import space.sgym.core.designsystem.SetSummaryText
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.graphics.graphicsLayer
import space.sgym.core.model.DraftSet
import space.sgym.core.model.ExerciseProgress
import space.sgym.core.model.ExerciseType
import space.sgym.core.model.MetricsKind
import space.sgym.core.model.ProgressEntry
import space.sgym.core.model.SetMetrics
import space.sgym.core.model.WeightUnit
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

private val SG_BLUE = Color(0xFF28A3FF)
private val PR_GOLD = Color(0xFFF59E0B)

enum class ChartAxisMode(val label: String) {
    WEIGHT("Weight"),
    REPS("Reps"),
    ONE_REP_MAX("1RM"),
}

private data class ChartSessionItem(
    val id: String,
    val dateLabel: String,
    val fullDate: String,
    val isCurrent: Boolean,
    val sets: List<SetMetrics>,
    val maxWeightLb: Double,
    val totalReps: Int,
    val estimated1RmLb: Double,
    val durationMinutes: Double,
    val distanceMiles: Double,
)

/**
 * Interactive session progress chart mirroring Fast Gym's HistoryChartView and SGym Expo.
 * Displays sideways-scrolling session bars with Weight / Reps / 1RM axis modes,
 * a live "Current" session bar, PR gold trophy badges, and an interactive session inspector.
 */
@Composable
fun ExerciseHistoryChart(
    exerciseType: ExerciseType,
    progress: ExerciseProgress?,
    currentSets: List<DraftSet> = emptyList(),
    unit: WeightUnit = WeightUnit.LB,
    modifier: Modifier = Modifier,
    workoutStyle: Boolean = false,
    onCopySet: ((SetMetrics) -> Unit)? = null,
    /** The page's side padding; the workout chart's bars run under it to the screen edges. */
    bleed: Dp = 0.dp,
) {
    var axisMode by rememberSaveable { mutableStateOf(ChartAxisMode.WEIGHT) }
    var selectedSessionId by rememberSaveable { mutableStateOf<String?>(null) }
    val scrollState = rememberScrollState()

    // 1. Build session list: past sessions + current session
    val sessions = remember(progress, currentSets) {
        val list = mutableListOf<ChartSessionItem>()

        // Past sessions (chronological order, oldest to newest)
        val past = progress?.history?.sortedBy { it.date } ?: emptyList()
        past.forEach { entry ->
            val date = Date(entry.date.toEpochMilli())
            val dateLabel = SimpleDateFormat(if (workoutStyle) "MMM d" else "MM/dd", Locale.getDefault()).format(date)
            val fullDate = SimpleDateFormat("EEE, MMM d, yyyy", Locale.getDefault()).format(date)

            val maxWeight = entry.sets.mapNotNull { it.weightLb }.maxOrNull() ?: 0.0
            val totalReps = entry.sets.mapNotNull { it.reps }.sum()
            val best1Rm = entry.sets.mapNotNull { s ->
                val w = s.weightLb ?: 0.0
                val r = s.reps ?: 0
                if (w > 0.0 && r > 0) {
                    if (r <= 1) w else w * (1 + r / 30.0)
                } else null
            }.maxOrNull() ?: 0.0

            val dur = entry.sets.mapNotNull { it.durationMinutes }.sum()
            val dist = entry.sets.mapNotNull { it.distanceMiles }.sum()

            list.add(
                ChartSessionItem(
                    id = entry.sessionId,
                    dateLabel = dateLabel,
                    fullDate = fullDate,
                    isCurrent = false,
                    sets = entry.sets,
                    maxWeightLb = maxWeight,
                    totalReps = totalReps,
                    estimated1RmLb = best1Rm,
                    durationMinutes = dur,
                    distanceMiles = dist,
                ),
            )
        }

        // Live Current Session
        val liveSets = currentSets.map { it.metrics }.filter { m ->
            (m.weightLb ?: 0.0) > 0.0 ||
                (m.reps ?: 0) > 0 ||
                (m.durationMinutes ?: 0.0) > 0.0 ||
                (m.durationSeconds ?: 0) > 0
        }

        if (liveSets.isNotEmpty()) {
            val maxWeight = liveSets.mapNotNull { it.weightLb }.maxOrNull() ?: 0.0
            val totalReps = liveSets.mapNotNull { it.reps }.sum()
            val best1Rm = liveSets.mapNotNull { s ->
                val w = s.weightLb ?: 0.0
                val r = s.reps ?: 0
                if (w > 0.0 && r > 0) {
                    if (r <= 1) w else w * (1 + r / 30.0)
                } else null
            }.maxOrNull() ?: 0.0
            val dur = liveSets.mapNotNull { it.durationMinutes }.sum()
            val dist = liveSets.mapNotNull { it.distanceMiles }.sum()

            list.add(
                ChartSessionItem(
                    id = "current-workout",
                    dateLabel = "Today",
                    fullDate = "Current Workout",
                    isCurrent = true,
                    sets = liveSets,
                    maxWeightLb = maxWeight,
                    totalReps = totalReps,
                    estimated1RmLb = best1Rm,
                    durationMinutes = dur,
                    distanceMiles = dist,
                ),
            )
        }

        list
    }

    // Scroll to end when new sessions arrive
    LaunchedEffect(sessions.size) {
        if (sessions.isNotEmpty()) {
            scrollState.scrollTo(scrollState.maxValue)
        }
    }

    if (sessions.isEmpty()) {
        Card(
            modifier = modifier
                .fillMaxWidth()
                .padding(vertical = 4.dp),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
            shape = RoundedCornerShape(14.dp),
        ) {
            Row(
                modifier = Modifier.padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Surface(
                    shape = CircleShape,
                    color = MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.5f),
                    modifier = Modifier.size(36.dp),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            painter = painterResource(DesignR.drawable.ic_bolt),
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
                Column {
                    Text(
                        "No previous history yet",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                    )
                    Text(
                        "Log sets to build your progress chart.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
        return
    }

    // Calculate metric values per session for current axis mode
    val isStrength = exerciseType.metricsKind == MetricsKind.STRENGTH
    val metricValues = remember(sessions, axisMode, unit) {
        sessions.associate { session ->
            val v = when (axisMode) {
                ChartAxisMode.WEIGHT -> unit.fromLb(session.maxWeightLb)
                ChartAxisMode.REPS -> session.totalReps.toDouble()
                ChartAxisMode.ONE_REP_MAX -> unit.fromLb(session.estimated1RmLb)
            }
            session.id to v
        }
    }

    val maxMetricValue = metricValues.values.maxOrNull()?.takeIf { it > 0.0 } ?: 1.0
    val prSessionId = remember(metricValues) {
        metricValues.maxByOrNull { it.value }?.key
    }

    val selectedSession = sessions.firstOrNull { it.id == selectedSessionId } ?: sessions.lastOrNull()

    if (workoutStyle && isStrength) {
        WorkoutStrengthChart(
            sessions = sessions,
            unit = unit,
            axis = axisMode,
            onAxisChange = { axisMode = it },
            selectedId = selectedSession?.id,
            onSelect = { selectedSessionId = it },
            onCopySet = onCopySet,
            bleed = bleed,
            modifier = modifier,
        )
        return
    }

    Card(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp),
        colors = CardDefaults.cardColors(containerColor = if (workoutStyle) Color.Transparent else MaterialTheme.colorScheme.surfaceContainerLow),
        shape = RoundedCornerShape(16.dp),
    ) {
        Column(modifier = Modifier.padding(if (workoutStyle) 4.dp else 14.dp)) {
            // Header Row: Title & Axis Mode Toggle
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (!workoutStyle) Icon(
                        painter = painterResource(DesignR.drawable.ic_bolt),
                        contentDescription = null,
                        tint = SG_BLUE,
                        modifier = Modifier.size(16.dp),
                    )
                    Text(
                        "Previously",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.Bold,
                    )
                }

                if (isStrength) {
                    Row(
                        modifier = if (workoutStyle) Modifier.clip(CircleShape).background(MaterialTheme.colorScheme.surfaceContainerHighest).padding(3.dp) else Modifier,
                        horizontalArrangement = Arrangement.spacedBy(if (workoutStyle) 0.dp else 4.dp),
                    ) {
                        (if (workoutStyle) listOf(ChartAxisMode.REPS, ChartAxisMode.WEIGHT, ChartAxisMode.ONE_REP_MAX) else ChartAxisMode.entries).forEach { mode ->
                            val isSelected = axisMode == mode
                            if (workoutStyle) {
                                Text(
                                    mode.label,
                                    style = MaterialTheme.typography.labelMedium,
                                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                                    modifier = Modifier.clip(CircleShape)
                                        .background(if (isSelected) MaterialTheme.colorScheme.surface else Color.Transparent)
                                        .clickable { axisMode = mode }
                                        .padding(horizontal = 13.dp, vertical = 7.dp),
                                )
                            } else {
                                FilterChip(
                                    selected = isSelected,
                                    onClick = { axisMode = mode },
                                    label = {
                                        Text(
                                            mode.label,
                                            style = MaterialTheme.typography.labelSmall,
                                            fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal,
                                        )
                                    },
                                    modifier = Modifier.height(28.dp),
                                    colors = FilterChipDefaults.filterChipColors(
                                        selectedContainerColor = MaterialTheme.colorScheme.primaryContainer,
                                        selectedLabelColor = MaterialTheme.colorScheme.primary,
                                    ),
                                )
                            }
                        }
                    }
                }
            }

            Spacer(Modifier.height(14.dp))

            // Bars Chart Container
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(140.dp)
                    .horizontalScroll(scrollState)
                    .padding(horizontal = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.Bottom,
            ) {
                sessions.forEach { session ->
                    val value = metricValues[session.id] ?: 0.0
                    val isPr = session.id == prSessionId && value > 0.0
                    val isSelected = session.id == selectedSession?.id
                    val barHeightFraction = (value / maxMetricValue).coerceIn(0.08, 1.0).toFloat()

                    Column(
                        modifier = Modifier
                            .width(44.dp)
                            .fillMaxHeight()
                            .clickable { selectedSessionId = session.id },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Bottom,
                    ) {
                        // Top label / PR Trophy
                        Box(
                            modifier = Modifier
                                .height(22.dp)
                                .fillMaxWidth(),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (isPr) {
                                Icon(
                                    painter = painterResource(DesignR.drawable.ic_trophy),
                                    contentDescription = "PR Best",
                                    tint = PR_GOLD,
                                    modifier = Modifier.size(15.dp),
                                )
                            } else if (value > 0.0) {
                                Text(
                                    text = if (axisMode == ChartAxisMode.REPS) "${value.toInt()}" else "${value.roundToInt()}",
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.7f),
                                    fontSize = MaterialTheme.typography.labelSmall.fontSize * 0.85,
                                    maxLines = 1,
                                )
                            }
                        }

                        Spacer(Modifier.height(2.dp))

                        // The Bar
                        val barColor = when {
                            isSelected -> MaterialTheme.colorScheme.primary
                            isPr -> PR_GOLD
                            session.isCurrent -> MaterialTheme.colorScheme.primaryContainer
                            else -> SG_BLUE.copy(alpha = 0.75f)
                        }

                        val barBorder = if (session.isCurrent) {
                            Modifier.border(
                                width = 1.5.dp,
                                color = MaterialTheme.colorScheme.primary,
                                shape = RoundedCornerShape(topStart = 8.dp, topEnd = 8.dp, bottomStart = 4.dp, bottomEnd = 4.dp),
                            )
                        } else if (isSelected) {
                            Modifier.border(
                                width = 1.5.dp,
                                color = MaterialTheme.colorScheme.onSurface,
                                shape = RoundedCornerShape(topStart = 8.dp, topEnd = 8.dp, bottomStart = 4.dp, bottomEnd = 4.dp),
                            )
                        } else Modifier

                        Box(
                            modifier = Modifier
                                .width(36.dp)
                                .fillMaxHeight(barHeightFraction * 0.75f)
                                .clip(RoundedCornerShape(topStart = 8.dp, topEnd = 8.dp, bottomStart = 4.dp, bottomEnd = 4.dp))
                                .background(barColor)
                                .then(barBorder),
                        )

                        Spacer(Modifier.height(6.dp))

                        // Bottom date label
                        Text(
                            text = session.dateLabel,
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = if (isSelected || session.isCurrent) FontWeight.Bold else FontWeight.Normal,
                            color = if (isSelected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                            textAlign = TextAlign.Center,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }

            // Session Inspector Card
            if (selectedSession != null) {
                Spacer(Modifier.height(10.dp))
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = MaterialTheme.colorScheme.surfaceContainerHigh,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(modifier = Modifier.padding(10.dp)) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                text = selectedSession.fullDate,
                                style = MaterialTheme.typography.labelMedium,
                                fontWeight = FontWeight.Bold,
                                color = if (selectedSession.isCurrent) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                            )
                            val setsCountText = "${selectedSession.sets.size} sets"
                            Text(
                                text = setsCountText,
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }

                        if (isStrength && selectedSession.maxWeightLb > 0.0) {
                            val maxW = unit.fromLb(selectedSession.maxWeightLb)
                            val est1Rm = unit.fromLb(selectedSession.estimated1RmLb)
                            Text(
                                text = "Best: ${maxW.roundToInt()} ${unit.symbol} · Est. 1RM: ${est1Rm.roundToInt()} ${unit.symbol}",
                                style = MaterialTheme.typography.labelSmall,
                                fontWeight = FontWeight.SemiBold,
                                color = PR_GOLD,
                            )
                        }

                        if (selectedSession.sets.isNotEmpty()) {
                            val setsSummary = selectedSession.sets.joinToString("  ·  ") { s ->
                                when (s.kind) {
                                    MetricsKind.STRENGTH -> {
                                        val w = s.weightLb?.let(unit::fromLb)?.roundToInt() ?: 0
                                        val r = s.reps ?: 0
                                        "$w${unit.symbol} × $r"
                                    }
                                    MetricsKind.CARDIO -> "${s.durationMinutes?.toInt() ?: 0}m"
                                    MetricsKind.HOLDS -> "${s.durationSeconds ?: 0}s"
                                    MetricsKind.ACTIVITY -> "${s.durationMinutes?.toInt() ?: 0}m"
                                }
                            }
                            Text(
                                text = setsSummary,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }
        }
    }
}

private val chartBlues = listOf(Color(0xFF2463F0), Color(0xFF3685FA), Color(0xFF57A6FF), Color(0xFF85C2FF))

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun WorkoutStrengthChart(
    sessions: List<ChartSessionItem>,
    unit: WeightUnit,
    axis: ChartAxisMode,
    onAxisChange: (ChartAxisMode) -> Unit,
    selectedId: String?,
    onSelect: (String) -> Unit,
    onCopySet: ((SetMetrics) -> Unit)?,
    bleed: Dp,
    modifier: Modifier = Modifier,
) {
    val scroll = rememberScrollState()
    LaunchedEffect(sessions.size) { scroll.scrollTo(scroll.maxValue) }
    val allSets = sessions.flatMap { session -> session.sets.map { session.id to it } }
    val ranked = allSets.filter { (it.second.weightLb ?: 0.0) > 0.0 }
    val best = ranked.maxWithOrNull(compareBy<Pair<String, SetMetrics>> { it.second.weightLb ?: 0.0 }.thenBy { it.second.reps ?: 0 })
    val record = best?.let { bestSet -> ranked.firstOrNull { it.second == bestSet.second } }
    fun value(set: SetMetrics): Double = when (axis) {
        ChartAxisMode.REPS -> (set.reps ?: 0).toDouble()
        ChartAxisMode.WEIGHT -> set.weightLb ?: 0.0
        ChartAxisMode.ONE_REP_MAX -> {
            val reps = set.reps ?: 0
            val weight = set.weightLb ?: 0.0
            if (reps <= 0) 0.0 else if (reps == 1) weight else weight * (1 + reps / 30.0)
        }
    }
    fun sessionValue(session: ChartSessionItem): Double = when (axis) {
        ChartAxisMode.REPS -> session.sets.sumOf(::value)
        else -> session.sets.maxOfOrNull(::value) ?: 0.0
    }
    val maxValue = sessions.maxOfOrNull(::sessionValue)?.coerceAtLeast(1.0) ?: 1.0
    val oneRepMaxRecordId = if (axis == ChartAxisMode.ONE_REP_MAX) sessions.firstOrNull { sessionValue(it) == maxValue }?.id else null
    val selected = sessions.firstOrNull { it.id == selectedId }
    // iOS HistoryChartView colours: solid blues with white labels; the live column is an outline
    // with blue labels in light mode, a translucent blue with white labels in dark mode.
    val dark = isSystemInDarkTheme()
    val ink = MaterialTheme.colorScheme.onSurface
    val currentFill = if (dark) chartBlues[0].copy(alpha = 0.55f) else chartBlues[0].copy(alpha = 0.08f)
    val currentLabel = if (dark) Color.White.copy(alpha = 0.95f) else chartBlues[0]
    Column(modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            Text("Previously", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            Row(Modifier.clip(CircleShape).background(MaterialTheme.colorScheme.surfaceContainerHighest).padding(3.dp)) {
                listOf(ChartAxisMode.REPS, ChartAxisMode.WEIGHT, ChartAxisMode.ONE_REP_MAX).forEach { mode ->
                    Text(mode.label, style = MaterialTheme.typography.labelMedium,
                        fontWeight = if (axis == mode) FontWeight.SemiBold else FontWeight.Normal,
                        modifier = Modifier.clip(CircleShape).background(if (axis == mode) MaterialTheme.colorScheme.surface else Color.Transparent)
                            .clickable { onAxisChange(mode) }.padding(horizontal = 13.dp, vertical = 7.dp))
                }
            }
        }
        Spacer(Modifier.height(20.dp))
        // iOS: the chart spans the page; bars keep a 30 pt inset from the screen edge and scroll under it.
        val trendPoints = if (axis == ChartAxisMode.ONE_REP_MAX) {
            sessions.mapIndexedNotNull { index, session ->
                val total = sessionValue(session)
                if (total <= 0.0) return@mapIndexedNotNull null
                val height = (DOT_TRACK * (total / maxValue).coerceIn(0.0, 1.0)).toFloat()
                // Dot centre: x in the bar's middle, y measured down from the top of the 200 dp track.
                Offset(CHART_INSET + index * (BAR_WIDTH + BAR_SPACING) + BAR_WIDTH / 2, BAR_TRACK - (height - DOT_SIZE / 2).coerceAtLeast(DOT_SIZE / 2))
            }
        } else emptyList()
        Box(Modifier.bleed(bleed).height(230.dp).horizontalScroll(scroll)) {
        OneRepMaxTrend(trendPoints, Modifier.matchParentSize())
        Row(Modifier.fillMaxHeight().padding(horizontal = CHART_INSET.dp), horizontalArrangement = Arrangement.spacedBy(BAR_SPACING.dp), verticalAlignment = Alignment.Bottom) {
            sessions.forEach { session ->
                val sorted = when (axis) {
                    ChartAxisMode.WEIGHT -> session.sets.filter { value(it) > 0 }.groupBy { value(it) }.toSortedMap().values.map { group -> group.sortedByDescending { it.reps ?: 0 } }
                    ChartAxisMode.REPS -> session.sets.sortedBy { value(it) }.filter { value(it) > 0 }.map { listOf(it) }
                    ChartAxisMode.ONE_REP_MAX -> listOfNotNull(session.sets.maxByOrNull(::value)?.takeIf { value(it) > 0 }?.let { listOf(it) })
                }
                val total = sessionValue(session)
                val height = ((if (axis == ChartAxisMode.ONE_REP_MAX) DOT_TRACK else 180.0) * (total / maxValue).coerceIn(0.0, 1.0)).dp
                Column(Modifier.width(BAR_WIDTH.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Bottom) {
                    Box(Modifier.height(BAR_TRACK.dp).fillMaxWidth(), contentAlignment = Alignment.BottomCenter) {
                        if (axis == ChartAxisMode.ONE_REP_MAX) {
                            if (total > 0.0) {
                                val dotBottom = (height - (DOT_SIZE / 2).dp).coerceAtLeast(0.dp)
                                // iOS: a glass bead with a coloured core, sitting on the trend line.
                                Box(
                                    Modifier.padding(bottom = dotBottom).size(DOT_SIZE.dp)
                                        .shadow(3.dp, CircleShape)
                                        .background(MaterialTheme.colorScheme.surface, CircleShape)
                                        .border(0.5.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.1f), CircleShape)
                                        .clickable { onSelect(session.id) },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    val core = when {
                                        session.isCurrent -> chartBlues[1].copy(alpha = 0.45f)
                                        oneRepMaxRecordId == session.id -> RecordColor
                                        else -> chartBlues[1]
                                    }
                                    Box(Modifier.size(9.dp).background(core, CircleShape))
                                }
                                sorted.firstOrNull()?.firstOrNull()?.let { set ->
                                    SetSummaryText(listOf(set.copy(reps = null, weightLb = value(set))), unit,
                                        modifier = Modifier.align(Alignment.BottomCenter).requiredWidth((BAR_WIDTH + 24).dp).padding(bottom = dotBottom + DOT_SIZE.dp + 4.dp),
                                        textAlign = TextAlign.Center, shrinkToFit = true,
                                        color = when {
                                            session.isCurrent -> if (dark) Color.White.copy(alpha = 0.95f) else chartBlues[0]
                                            oneRepMaxRecordId == session.id -> ink
                                            else -> ink.copy(alpha = 0.8f)
                                        },
                                        fontSize = 11.sp, maxLines = 1, mutedAlpha = 0.65f)
                                }
                            }
                        } else if (total > 0.0) {
                            // Segment heights in dp; a short top step floats its label above the bar (iOS).
                            val segmentDp = { segment: Double -> height.value * (segment / total).toFloat() }
                            Column(Modifier.fillMaxWidth().height(height.coerceAtLeast(18.dp)).clip(RoundedCornerShape(14.dp))
                                .then(if (session.isCurrent) Modifier.border(1.5.dp, chartBlues[0], RoundedCornerShape(14.dp)) else Modifier),
                                verticalArrangement = Arrangement.Bottom) {
                                var previous = 0.0
                                val segments = sorted.mapIndexed { index, sets ->
                                    val v = value(sets.first())
                                    val segment = if (axis == ChartAxisMode.WEIGHT) (v - previous).also { previous = v } else v
                                    Triple(index, sets, segment)
                                }
                                segments.asReversed().forEach { (index, sets, segment) ->
                                    val isRecord = record?.first == session.id && sets.contains(record.second)
                                    // Tap selects the session; hold and slide right copies the set (iOS chart pick).
                                    HoldToCopySet(
                                        set = sets.first(),
                                        unit = unit,
                                        accent = Color(0xFFC05A0E),
                                        enabled = !session.isCurrent && onCopySet != null && sets.first().hasWork,
                                        onCopy = { onCopySet?.invoke(it) },
                                        modifier = Modifier.fillMaxWidth().weight(segment.toFloat().coerceAtLeast(0.001f)),
                                    ) { lifted ->
                                        val label = when {
                                            session.isCurrent -> currentLabel
                                            isRecord -> Color.Black.copy(alpha = 0.82f)
                                            else -> Color.White.copy(alpha = 0.94f)
                                        }
                                        Box(Modifier.fillMaxSize()
                                            .background(if (session.isCurrent) currentFill else if (isRecord) RecordColor else chartBlues[index.coerceAtMost(chartBlues.lastIndex)])
                                            .graphicsLayer { alpha = if (lifted) 0.4f else 1f }
                                            // iOS: the clear Current column still gets a hairline between set groups.
                                            .then(if (session.isCurrent && index > 0) Modifier.drawBehind {
                                                drawRect(chartBlues[0], topLeft = Offset(0f, size.height - 1f), size = Size(size.width, 1f))
                                            } else Modifier)
                                            .clickable { onSelect(session.id) },
                                            // Weight bars pin each label to the top of its step, as on iOS.
                                            contentAlignment = if (axis == ChartAxisMode.WEIGHT) Alignment.TopCenter else Alignment.Center) {
                                            if (segmentDp(segment) >= sets.size * 14 + 8) SetSummaryText(sets, unit, color = label, separator = "\n", maxLines = 3, fontSize = 11.sp,
                                                mutedAlpha = 0.65f, textAlign = TextAlign.Center, shrinkToFit = true,
                                                modifier = Modifier.padding(start = 2.dp, end = 2.dp, top = if (axis == ChartAxisMode.WEIGHT) 6.dp else 0.dp))
                                        }
                                    }
                                }
                            }
                        }
                        // iOS: a top step too short for its label floats its heaviest set just above the bar.
                        val topSets = if (axis != ChartAxisMode.ONE_REP_MAX && total > 0.0) sorted.lastOrNull() else null
                        val floating = topSets?.let { top ->
                            val below = if (axis == ChartAxisMode.WEIGHT) sorted.getOrNull(sorted.lastIndex - 1)?.let { value(it.first()) } ?: 0.0 else 0.0
                            val step = value(top.first()) - below
                            if (height.value * (step / total).toFloat() < top.size * 14 + 8) {
                                top.maxWithOrNull(compareBy<SetMetrics> { it.weightLb ?: 0.0 }.thenBy { it.reps ?: 0 })
                            } else null
                        }
                        if (floating != null) {
                            SetSummaryText(listOf(floating), unit,
                                modifier = Modifier.align(Alignment.BottomCenter).requiredWidth((BAR_WIDTH + 24).dp).padding(bottom = height + 4.dp),
                                color = if (session.isCurrent) currentLabel else if (axis == ChartAxisMode.WEIGHT) ink else chartBlues[0],
                                fontSize = 11.sp, maxLines = 1, mutedAlpha = 0.65f, textAlign = TextAlign.Center, shrinkToFit = true)
                        }
                        if (record?.first == session.id && axis != ChartAxisMode.ONE_REP_MAX) {
                            Icon(painterResource(DesignR.drawable.ic_trophy), contentDescription = "Personal record", tint = recordTint,
                                modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = height + if (floating != null) 22.dp else 2.dp).size(16.dp))
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    Box(Modifier.height(22.dp), contentAlignment = Alignment.TopCenter) {
                        Text(if (session.isCurrent) "Current" else session.dateLabel, fontSize = 12.sp, lineHeight = 16.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                    }
                }
            }
        }
        }
        if (selected != null) {
            Spacer(Modifier.height(14.dp))
            // Lines up with the first bar (30 dp from the screen edge).
            Column(Modifier.padding(horizontal = (CHART_INSET.dp - bleed).coerceAtLeast(0.dp)), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Text(selected.fullDate, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                SetSummaryText(selected.sets, unit, fontSize = 13.5.sp)
            }
        }
    }
}

private const val BAR_WIDTH = 58f
private const val BAR_SPACING = 6f
private const val BAR_TRACK = 200f
private const val DOT_TRACK = 155.0
private const val DOT_SIZE = 20f
/** iOS `HistoryChartView.sideInset`: bars sit 30 pt from the screen edge. */
private const val CHART_INSET = 30f

/** Lets the content run [amount] past each side of its parent, e.g. under the page padding. */
private fun Modifier.bleed(amount: Dp): Modifier = if (amount == 0.dp) fillMaxWidth() else layout { measurable, constraints ->
    val extra = amount.roundToPx() * 2
    val width = constraints.maxWidth + extra
    val placeable = measurable.measure(constraints.copy(minWidth = width, maxWidth = width))
    layout(constraints.maxWidth, placeable.height) { placeable.place(-amount.roundToPx(), 0) }
}

/**
 * iOS `TrendView`: on the 1RM axis, a smooth line through each session's dot with a soft blue
 * fill fading down to the baseline. It draws itself in left to right once the dots settle.
 * [points] are dot centres in dp from the chart's top-left.
 */
@Composable
private fun OneRepMaxTrend(points: List<Offset>, modifier: Modifier) {
    val draw = remember { Animatable(0f) }
    val fill = remember { Animatable(0f) }
    val shown = points.size > 1
    LaunchedEffect(shown) {
        if (shown) {
            launch { delay(350); fill.animateTo(1f, tween(450)) }
            delay(220)
            draw.animateTo(1f, tween(550, easing = FastOutSlowInEasing))
        } else {
            launch { fill.animateTo(0f, tween(150)) }
            draw.animateTo(0f, tween(150))
            draw.snapTo(0f); fill.snapTo(0f)
        }
    }
    val blue = chartBlues[1]
    Canvas(modifier) {
        if (points.size < 2 && draw.value == 0f) return@Canvas
        val px = points.map { Offset(it.x.dp.toPx(), it.y.dp.toPx()) }
        if (px.size < 2) return@Canvas
        val line = Path().apply {
            moveTo(px[0].x, px[0].y)
            for (i in 1 until px.size) {
                val a = px[i - 1]; val b = px[i]
                val midX = (a.x + b.x) / 2
                cubicTo(midX, a.y, midX, b.y, b.x, b.y)
            }
        }
        val baseline = BAR_TRACK.dp.toPx()
        val top = px.minOf { it.y }
        val area = Path().apply {
            addPath(line)
            lineTo(px.last().x, baseline)
            lineTo(px.first().x, baseline)
            close()
        }
        drawPath(
            area,
            Brush.verticalGradient(
                0f to blue.copy(alpha = 0.24f), 0.6f to blue.copy(alpha = 0.08f), 1f to blue.copy(alpha = 0f),
                startY = top, endY = baseline,
            ),
            alpha = fill.value,
        )
        // Drawing in: reveal the stroke from the first dot to the last.
        val reveal = px.first().x + (px.last().x - px.first().x + 4.dp.toPx()) * draw.value
        clipRect(right = reveal) {
            drawPath(line, blue, style = Stroke(width = 3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}
