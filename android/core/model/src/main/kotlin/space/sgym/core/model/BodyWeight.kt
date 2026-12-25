package space.sgym.core.model

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.abs

/** One measurement from the account's shared weight history (`home:weightProgress`). */
data class BodyWeightEntry(val id: String, val weightLb: Double, val recordedAt: Instant)

/** A target weight, kept on this device per account. */
data class BodyWeightGoal(
    val targetLb: Double,
    val startLb: Double,
) {
    fun reached(currentLb: Double): Boolean =
        if (startLb >= targetLb) currentLb <= targetLb + 0.05 else currentLb >= targetLb - 0.05

    fun remainingLb(currentLb: Double): Double =
        if (reached(currentLb)) 0.0 else abs(currentLb - targetLb)

    /** 0 at the start weight, 1 at the target. */
    fun progress(currentLb: Double): Double {
        if (reached(currentLb)) return 1.0
        val total = startLb - targetLb
        if (abs(total) <= 0.05) return 0.0
        return ((startLb - currentLb) / total).coerceIn(0.0, 1.0)
    }

    /** True when [changeLb] moves toward the target. */
    fun isToward(changeLb: Double): Boolean =
        if (startLb >= targetLb) changeLb < 0 else changeLb > 0

    /** When the target is reached at [weeklyRateLb]; null when already there, heading away, barely moving, or >2 years out. */
    fun estimatedDate(currentLb: Double, weeklyRateLb: Double, now: Instant = Instant.now()): Instant? {
        if (reached(currentLb) || abs(weeklyRateLb) < 0.05 || !isToward(weeklyRateLb)) return null
        val weeks = remainingLb(currentLb) / abs(weeklyRateLb)
        if (weeks > 104.0) return null
        return now.plusSeconds((weeks * 7.0 * 86_400.0).toLong())
    }
}

/**
 * Turns raw weigh-ins into one value per day, a 7-day baseline that smooths out daily swings,
 * and the weigh-in streak, matching iOS `BodyWeightTrend`.
 */
class BodyWeightTrend(
    entries: List<BodyWeightEntry>,
    now: Instant = Instant.now(),
    zone: ZoneId = ZoneId.systemDefault(),
) {
    data class Day(
        val date: LocalDate,
        val weightLb: Double,
        val baselineLb: Double,
    )

    data class Period(
        val days: List<Day>,
        val spanDays: Int,
    ) {
        val changeLb: Double? get() = if (days.size > 1) days.last().weightLb - days.first().weightLb else null
        val averageLb: Double get() = days.map { it.weightLb }.average()
        val lowest: Day get() = days.minBy { it.weightLb }
        val highest: Day get() = days.maxBy { it.weightLb }

        /** Least-squares slope per week; needs >=3 weigh-ins spread over >=6 days. */
        val weeklyRateLb: Double?
            get() {
                if (days.size < 3) return null
                val first = days.first().date
                val last = days.last().date
                if (ChronoUnit.DAYS.between(first, last) < 6) return null
                val xs = days.map { ChronoUnit.DAYS.between(first, it.date).toDouble() }
                val ys = days.map { it.weightLb }
                val count = days.size.toDouble()
                val meanX = xs.sum() / count
                val meanY = ys.sum() / count
                val sxx = xs.sumOf { (it - meanX) * (it - meanX) }
                if (sxx <= 0.0) return null
                val sxy = xs.zip(ys).sumOf { (x, y) -> (x - meanX) * (y - meanY) }
                return sxy / sxx * 7.0
            }
    }

    val days: List<Day>
    val streak: Int
    val loggedToday: Boolean
    val lastWeek: List<Boolean>
    val daysSinceLast: Int?
    val hasBaseline: Boolean
    val weeklyChangeLb: Double?

    init {
        val byDay = entries.groupBy { it.recordedAt.atZone(zone).toLocalDate() }
        val raw = byDay.entries
            .map { (date, list) -> date to list.map { it.weightLb }.average() }
            .sortedBy { it.first }

        val built = mutableListOf<Day>()
        val counts = mutableListOf<Int>()
        var first = 0
        for (i in raw.indices) {
            val dayDate = raw[i].first
            while (ChronoUnit.DAYS.between(raw[first].first, dayDate) > 6) first++
            val window = raw.subList(first, i + 1)
            built += Day(
                date = dayDate,
                weightLb = raw[i].second,
                baselineLb = window.map { it.second }.average(),
            )
            counts += window.size
        }
        days = built

        val today = now.atZone(zone).toLocalDate()
        val loggedDates = raw.map { it.first }.toSet()
        loggedToday = today in loggedDates
        lastWeek = (6 downTo 0).map { today.minusDays(it.toLong()) in loggedDates }
        var s = 0
        var offset = if (loggedToday) 0L else 1L
        while (today.minusDays(offset) in loggedDates) {
            s++
            offset++
        }
        streak = s
        daysSinceLast = days.lastOrNull()?.let { maxOf(0, ChronoUnit.DAYS.between(it.date, today).toInt()) }

        hasBaseline = (counts.lastOrNull() ?: 0) >= BASELINE_DAYS
        weeklyChangeLb = if (hasBaseline) {
            val latest = days.last()
            val idx = days.indexOfLast { ChronoUnit.DAYS.between(it.date, latest.date) >= 7 }
            if (idx >= 0 && ChronoUnit.DAYS.between(days[idx].date, latest.date) <= 13 && counts[idx] >= BASELINE_DAYS) {
                latest.baselineLb - days[idx].baselineLb
            } else null
        } else null
    }

    val currentLb: Double? get() = days.lastOrNull()?.let { if (hasBaseline) it.baselineLb else it.weightLb }
    val changeSinceLastLb: Double? get() = if (days.size > 1) days.last().weightLb - days[days.size - 2].weightLb else null
    val daysToBaseline: Int get() = (BASELINE_DAYS - lastWeek.count { it }).coerceAtLeast(0)

    fun period(lastDays: Int?, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Period? {
        val firstLogged = days.firstOrNull()?.date ?: return null
        val today = now.atZone(zone).toLocalDate()
        val start = if (lastDays != null && lastDays > 0) today.minusDays((lastDays - 1).toLong()) else firstLogged
        val inRange = days.filter { !it.date.isBefore(start) }
        if (inRange.isEmpty()) return null
        val effectiveStart = if (start.isAfter(firstLogged)) start else firstLogged
        val span = ChronoUnit.DAYS.between(effectiveStart, today).toInt() + 1
        return Period(days = inRange, spanDays = maxOf(1, span))
    }

    fun change(overDays: Int, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Double? {
        val latest = days.lastOrNull() ?: return null
        val cutoff = now.atZone(zone).toLocalDate().minusDays(overDays.toLong())
        val toleranceDays = maxOf(3, overDays / 4).toDouble()
        val reference = days
            .filter { it.date.isBefore(latest.date) && abs(ChronoUnit.DAYS.between(it.date, cutoff).toDouble()) <= toleranceDays }
            .minByOrNull { abs(ChronoUnit.DAYS.between(it.date, cutoff).toDouble()) }
        return reference?.let { latest.weightLb - it.weightLb }
    }

    companion object {
        const val BASELINE_DAYS = 4
    }
}

object BodyWeight {
    /** The server rejects anything above this. */
    const val MAX_LB = 1_400.0

    /** Typed text in the chosen unit to pounds, or null when it isn't a weight the server accepts. */
    fun parseLb(text: String, unit: WeightUnit): Double? {
        val value = text.trim().replace(',', '.').toDoubleOrNull() ?: return null
        if (!value.isFinite() || value <= 0) return null
        return unit.toLb(value).takeIf { it <= MAX_LB }
    }

    /** Change from the entry before the latest one, in pounds. Entries are oldest first. */
    fun changeSinceLastLb(entries: List<BodyWeightEntry>): Double? =
        if (entries.size < 2) null else entries.last().weightLb - entries[entries.size - 2].weightLb

    /**
     * Average of the last seven days minus the average of the seven days before,
     * or null unless both weeks have a measurement (same rule as iOS `BodyWeightView`).
     */
    fun weeklyAverageChangeLb(entries: List<BodyWeightEntry>, now: Instant): Double? {
        val week = now.minus(Duration.ofDays(7))
        val previous = now.minus(Duration.ofDays(14))
        val recent = entries.filter { it.recordedAt >= week && it.recordedAt <= now }
        val earlier = entries.filter { it.recordedAt >= previous && it.recordedAt < week }
        if (recent.isEmpty() || earlier.isEmpty()) return null
        return recent.map { it.weightLb }.average() - earlier.map { it.weightLb }.average()
    }

    /** Entries from the last [days] days; zero or less keeps everything. */
    fun within(entries: List<BodyWeightEntry>, days: Int, now: Instant): List<BodyWeightEntry> {
        if (days <= 0) return entries
        val start = now.minus(Duration.ofDays(days.toLong()))
        return entries.filter { it.recordedAt >= start }
    }

    /** "+1.2 lb" / "-0.4 kg" for a change given in pounds. */
    fun signed(changeLb: Double, unit: WeightUnit): String =
        "%+.1f %s".format(unit.fromLb(changeLb), unit.symbol)

    /** "↓ 0.6 kg" / "↑ 0.4 kg", or "No change" under a tenth. */
    fun arrowChange(changeLb: Double, unit: WeightUnit): String {
        val value = unit.fromLb(changeLb)
        if (abs(value) < 0.05) return "No change"
        val arrow = if (value < 0) "↓" else "↑"
        return "$arrow %.1f %s".format(abs(value), unit.symbol)
    }

    /** "182.4 lb", always one decimal like iOS. */
    fun display(lb: Double, unit: WeightUnit): String = "%.1f %s".format(unit.fromLb(lb), unit.symbol)
}
