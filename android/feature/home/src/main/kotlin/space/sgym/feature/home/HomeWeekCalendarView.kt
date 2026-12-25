package space.sgym.feature.home

import space.sgym.core.designsystem.FastIcons
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.time.temporal.TemporalAdjusters
import java.time.temporal.WeekFields
import java.util.Locale
import kotlin.math.abs
import space.sgym.core.designsystem.DashboardSurface
import space.sgym.core.designsystem.bodymap.BodyMapColors
import space.sgym.core.model.CalendarSummary

/** iOS `HomeWeekCalendarView.higher`: SGym's workout-day green. */
private val Higher = Color(0xFF30A32E)
private val TodayRed = Color(0xFFFF3B30)
private val Circle = 40.dp

/**
 * iOS `HomeWeekCalendarView`: one week of day circles, a bolt on workout days and a bed on a
 * single rest day between two workouts. Chevrons or a sideways swipe move between weeks; the
 * calendar button grows the card into the whole month, where they move by month. Tapping a
 * workout day opens it.
 */
@Composable
internal fun MonthCalendarCard(
    calendar: CalendarSummary?,
    weekStart: LocalDate,
    onWeekChange: (LocalDate) -> Unit,
    onOpenHistory: () -> Unit,
    onOpenSession: (String) -> Unit = {},
    onPickDaySessions: (List<String>) -> Unit = { ids -> ids.firstOrNull()?.let(onOpenSession) },
) {
    val today = LocalDate.now()
    val firstDay = remember { WeekFields.of(Locale.getDefault()).firstDayOfWeek }
    val thisWeek = today.with(TemporalAdjusters.previousOrSame(firstDay))
    var expanded by rememberSaveable { mutableStateOf(false) }
    var monthStartEpoch by rememberSaveable { mutableStateOf(today.withDayOfMonth(1).toEpochDay()) }
    var direction by remember { mutableStateOf(0) }
    val weekStartEpoch = weekStart.toEpochDay()
    val month = YearMonth.from(LocalDate.ofEpochDay(monthStartEpoch))

    val counts = calendar?.workoutDays.orEmpty()
    val ids = calendar?.sessionIds.orEmpty()
    val restDays = remember(counts) { restDays(counts) }
    val isDark = isSystemInDarkTheme()
    val accent = MaterialTheme.colorScheme.primary
    val higher = if (accent == Higher) Higher else accent
    val highest = BodyMapColors.activityColor(1f, accent)
    val dateTint = BodyMapColors.activityColor(0.8f, MaterialTheme.colorScheme.primary)

    fun move(step: Int) {
        direction = step
        if (expanded) monthStartEpoch = month.plusMonths(step.toLong()).atDay(1).toEpochDay()
        else onWeekChange(weekStart.plusWeeks(step.toLong()))
    }

    Surface(
        shape = RoundedCornerShape(24.dp),
        color = DashboardSurface,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .testTag("home_calendar")
            .pointerInput(expanded, weekStart, month) {
                var total = 0f
                detectHorizontalDragGestures(
                    onDragStart = { total = 0f },
                    onDragEnd = { if (abs(total) > 60.dp.toPx()) move(if (total < 0) 1 else -1) },
                    onHorizontalDrag = { _, amount -> total += amount },
                )
            },
    ) {
        Column(Modifier.padding(bottom = 12.dp)) {
            // Title, then previous, next and the week/month button, like iOS.
            Row(
                Modifier.fillMaxWidth().padding(start = 20.dp, end = 16.dp, top = 10.dp).height(32.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                AnimatedContent(
                    targetState = if (expanded) monthTitle(month.atDay(1), today) else calendarTitle(weekStart, today),
                    transitionSpec = {
                        val dx = direction * 16
                        (fadeIn(tween(220)) + slideInHorizontally(tween(220)) { dx }) togetherWith fadeOut(tween(180))
                    },
                    label = "title",
                    modifier = Modifier.weight(1f),
                ) { title ->
                    Text(
                        title,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable(onClick = onOpenHistory).semantics { heading() },
                    )
                }
                val unit = if (expanded) "month" else "week"
                HeaderButton("Previous $unit", { move(-1) }) {
                    Icon(FastIcons.ChevronLeft, null, Modifier.size(20.dp))
                }
                Spacer(Modifier.width(8.dp))
                HeaderButton("Next $unit", { move(1) }) {
                    Icon(FastIcons.ChevronRight, null, Modifier.size(20.dp))
                }
                Spacer(Modifier.width(8.dp))
                HeaderButton(
                    if (expanded) "Show week" else "Show month",
                    {
                        direction = 0
                        if (expanded) {
                            // Back to the week holding today when it's in the shown month, else the month's first week.
                            val target = if (YearMonth.from(today) == month) thisWeek
                            else month.atDay(1).with(TemporalAdjusters.previousOrSame(firstDay))
                            onWeekChange(target)
                        } else {
                            // The month holding today when this week does, else the shown week's first day.
                            val shown = if (!today.isBefore(weekStart) && !today.isAfter(weekStart.plusDays(6))) today else weekStart
                            monthStartEpoch = shown.withDayOfMonth(1).toEpochDay()
                        }
                        expanded = !expanded
                    },
                    Modifier.testTag("calendar_mode_toggle"),
                ) {
                    CalendarGlyph(MaterialTheme.colorScheme.onSurface, Modifier.size(17.dp))
                }
            }

            // Weekday letters; today's is red.
            Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp).padding(top = 8.dp).height(18.dp)) {
                for (index in 0..6) {
                    val date = weekStart.plusDays(index.toLong())
                    val isToday = if (expanded) YearMonth.from(today) == month && date.dayOfWeek == today.dayOfWeek else date == today
                    Text(
                        date.dayOfWeek.getDisplayName(TextStyle.NARROW, Locale.getDefault()).uppercase(),
                        fontSize = 13.sp,
                        fontWeight = if (isToday) FontWeight.Bold else FontWeight.SemiBold,
                        color = if (isToday) TodayRed else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.7f),
                        textAlign = TextAlign.Center,
                        modifier = Modifier.weight(1f),
                    )
                }
            }

            AnimatedContent(
                targetState = Page(if (expanded) monthStartEpoch else weekStartEpoch, expanded),
                transitionSpec = {
                    val spec = spring<androidx.compose.ui.unit.IntOffset>(dampingRatio = 0.92f, stiffness = 500f)
                    if (initialState.expanded != targetState.expanded || direction == 0) {
                        (fadeIn(tween(220)) + slideInVertically(spec) { -it / 6 }) togetherWith
                            (fadeOut(tween(160)) + slideOutVertically(spec) { -it / 6 })
                    } else {
                        slideInHorizontally(spec) { width -> direction * width } togetherWith
                            slideOutHorizontally(spec) { width -> -direction * width }
                    } using SizeTransform(clip = true)
                },
                label = "page",
                modifier = Modifier.padding(horizontal = 12.dp).padding(top = 4.dp),
            ) { page ->
                val start = LocalDate.ofEpochDay(page.start)
                val weeks = if (page.expanded) monthWeeks(YearMonth.from(start), firstDay) else listOf(start)
                val rowHeight = when {
                    page.expanded -> 64.dp
                    start == thisWeek -> 46.dp
                    else -> 60.dp
                }
                Column {
                    weeks.forEach { week ->
                        Row(Modifier.fillMaxWidth().height(rowHeight)) {
                            for (index in 0..6) {
                                val date = week.plusDays(index.toLong())
                                val dayIds = ids[date].orEmpty()
                                DayCell(
                                    date = date,
                                    workouts = maxOf(counts[date] ?: 0, dayIds.size),
                                    isRest = (counts[date] ?: 0) == 0 && date in restDays,
                                    isToday = date == today,
                                    // The compact current week hides the small date, like SGym.
                                    showsDate = page.expanded || start != thisWeek,
                                    highest = highest,
                                    higher = higher,
                                    dateTint = dateTint,
                                    isDark = isDark,
                                    onOpen = if (dayIds.isEmpty()) null else if (dayIds.size == 1) {
                                        { onOpenSession(dayIds.first()) }
                                    } else {
                                        { onPickDaySessions(dayIds) }
                                    },
                                    modifier = Modifier.weight(1f),
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/** A week (its first day) or, expanded, a month (its 1st). */
private data class Page(val start: Long, val expanded: Boolean)

@Composable
private fun HeaderButton(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.88f else 1f, tween(160), label = "press")
    Box(
        modifier
            .size(32.dp)
            .scale(scale)
            .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) { content() }
}

/** A 40dp circle with the day number, a bolt (two for several workouts) or a bed, and the small date below. */
@Composable
private fun DayCell(
    date: LocalDate,
    workouts: Int,
    isRest: Boolean,
    isToday: Boolean,
    showsDate: Boolean,
    highest: Color,
    higher: Color,
    dateTint: Color,
    isDark: Boolean,
    onOpen: (() -> Unit)?,
    modifier: Modifier,
) {
    val hasWorkout = workouts > 0
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.92f else 1f, tween(160), label = "press")
    val idleBorder = if (isDark) Color.White.copy(alpha = 0.34f) else Color(0xFFD8D8D8).copy(alpha = 0.65f)
    val dateText = DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL).format(date)
    Column(
        modifier
            .clearAndSetSemantics {
                contentDescription = dateText + when {
                    workouts > 1 -> ", $workouts workouts"
                    hasWorkout -> ", workout"
                    isRest -> ", rest day"
                    else -> ""
                }
                if (onOpen != null) {
                    role = Role.Button
                    onClick { onOpen(); true }
                }
            },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Spacer(Modifier.weight(1f))
        val circle = Modifier
            .size(Circle)
            .scale(scale)
            .then(if (hasWorkout) Modifier.shadow(3.dp, CircleShape, ambientColor = highest, spotColor = highest) else Modifier)
            .then(
                when {
                    hasWorkout && isToday -> Modifier.background(highest, CircleShape)
                    hasWorkout -> Modifier
                        .background(DashboardSurface, CircleShape)
                        .background(higher.copy(alpha = 0.14f), CircleShape)
                        .border(1.5.dp, higher, CircleShape)
                    isToday -> Modifier.background(MaterialTheme.colorScheme.surfaceContainerLowest, CircleShape)
                    else -> Modifier.border(1.dp, idleBorder, CircleShape)
                },
            )
            .then(if (onOpen != null) Modifier.clickable(interactionSource = interaction, indication = null, onClick = onOpen) else Modifier)
        Box(circle, contentAlignment = Alignment.Center) {
            when {
                hasWorkout -> {
                    val tint = if (isToday) Color.White else higher
                    if (workouts > 1) {
                        Bolt(tint.copy(alpha = 0.45f), 16.dp, Modifier.offset((-3).dp, (-2).dp))
                        Bolt(tint, 16.dp, Modifier.offset(3.dp, 2.dp))
                    } else {
                        Bolt(tint, 18.dp)
                    }
                }
                isRest -> BedGlyph(MaterialTheme.colorScheme.onSurfaceVariant, Modifier.size(20.dp))
                else -> Text(
                    "${date.dayOfMonth}",
                    fontSize = 16.sp,
                    fontWeight = if (isToday) FontWeight.Bold else FontWeight.SemiBold,
                    color = if (isToday) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Text(
            "${date.dayOfMonth}",
            fontSize = 10.sp,
            lineHeight = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = if (isToday) higher else dateTint,
            modifier = Modifier.padding(top = 3.dp).alpha(if ((hasWorkout || isRest) && showsDate) 1f else 0f),
        )
        Spacer(Modifier.weight(1f))
    }
}

@Composable
private fun Bolt(tint: Color, size: Dp, modifier: Modifier = Modifier) {
    Icon(FastIcons.Bolt, contentDescription = null, tint = tint, modifier = modifier.size(size))
}

/** The generated calendar and rest-day glyphs share paths with the exported SVGs. */
@Composable
private fun CalendarGlyph(tint: Color, modifier: Modifier = Modifier) {
    Icon(FastIcons.Calendar, contentDescription = null, tint = tint, modifier = modifier)
}

@Composable
private fun BedGlyph(tint: Color, modifier: Modifier = Modifier) {
    Icon(FastIcons.Bed, contentDescription = null, tint = tint, modifier = modifier)
}

/** A single empty day between two workout days, like iOS. */
private fun restDays(counts: Map<LocalDate, Int>): Set<LocalDate> {
    val active = counts.filterValues { it > 0 }.keys.sorted()
    return active.zipWithNext().mapNotNull { (a, b) -> if (a.plusDays(2) == b) a.plusDays(1) else null }.toSet()
}

/** Every week touching [month], like SGym's month grid. */
private fun monthWeeks(month: YearMonth, firstDay: java.time.DayOfWeek): List<LocalDate> {
    var cursor = month.atDay(1).with(TemporalAdjusters.previousOrSame(firstDay))
    val last = month.atEndOfMonth()
    val weeks = mutableListOf<LocalDate>()
    while (weeks.size < 6 && !cursor.isAfter(last)) {
        weeks += cursor
        cursor = cursor.plusWeeks(1)
    }
    return weeks
}

/** "November" for this year's months, "November, 2025" otherwise. */
private fun monthTitle(date: LocalDate, today: LocalDate): String =
    date.format(DateTimeFormatter.ofPattern(if (date.year == today.year) "LLLL" else "LLLL, yyyy", Locale.getDefault()))

/** The week's month; a week across two months reads "Oct - November". */
private fun calendarTitle(weekStart: LocalDate, today: LocalDate): String {
    val last = weekStart.plusDays(6)
    if (last.month == weekStart.month) return monthTitle(weekStart, today)
    val sameYear = weekStart.year == today.year && last.year == today.year
    val end = last.format(DateTimeFormatter.ofPattern(if (sameYear) "LLLL" else "LLLL, yyyy", Locale.getDefault()))
    return "${weekStart.format(DateTimeFormatter.ofPattern("LLL", Locale.getDefault()))} - $end"
}
