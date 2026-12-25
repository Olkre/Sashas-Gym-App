package space.sgym.core.model

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** Calendar-derived stats use local dates supplied by the timezone-aware API. */
data class YearInTraining(
    val today: LocalDate,
    val workoutDays: Map<LocalDate, Int>,
    val currentStreak: Int,
) {
    val year: Int get() = today.year
    val elapsedDays: Int get() = today.dayOfYear
    val workouts: Int get() = workoutDays.values.sum()
    val activeDays: Int get() = workoutDays.size
    val perWeek: Double get() = workouts * 7.0 / elapsedDays
    val perMonth: Double get() = workouts * (today.lengthOfYear() / 12.0) / elapsedDays
    val monthly: List<Int> get() = (1..12).map { month -> workoutDays.filterKeys { it.monthValue == month }.values.sum() }
    val weekdays: Map<DayOfWeek, Int> get() = DayOfWeek.entries.associateWith { weekday ->
        workoutDays.filterKeys { it.dayOfWeek == weekday }.values.sum()
    }
    val longestStreak: Int get() {
        var longest = 0
        var run = 0
        var previous: LocalDate? = null
        for (day in workoutDays.keys.sorted()) {
            run = if (previous?.plusDays(1) == day) run + 1 else 1
            longest = maxOf(longest, run)
            previous = day
        }
        return longest
    }
    /** Last four weeks versus the four before them, within this year. */
    val recentWorkouts: Int get() = countAge(0, 27)
    val previousWorkouts: Int get() = countAge(28, 55)

    private fun countAge(start: Long, end: Long): Int = workoutDays.filterKeys {
        ChronoUnit.DAYS.between(it, today) in start..end
    }.values.sum()

    companion object {
        fun from(summary: CalendarSummary, today: LocalDate): YearInTraining = YearInTraining(
            today = today,
            workoutDays = summary.workoutDays.filter { (day, count) ->
                day.year == today.year && !day.isAfter(today) && count > 0
            },
            currentStreak = summary.streak,
        )
    }
}
