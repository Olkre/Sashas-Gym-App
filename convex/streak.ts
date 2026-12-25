const MAX_REST_DAYS_BETWEEN_WORKOUTS = 1;

/**
 * Counts the current workout streak from distinct local calendar days.
 * An empty current day is intentionally excluded; a rest day can only bridge
 * two workout days inside the streak.
 */
export function calculateWorkoutStreak(
  daysWithSessions: ReadonlySet<number>,
  startDayNumber: number,
): number {
  const workoutDays = Array.from(daysWithSessions)
    .filter((day) => day >= startDayNumber)
    .sort((a, b) => b - a);
  if (workoutDays.length === 0) return 0;

  let streak = 1;
  for (let index = 1; index < workoutDays.length; index += 1) {
    const gap = workoutDays[index - 1] - workoutDays[index];
    if (gap - 1 > MAX_REST_DAYS_BETWEEN_WORKOUTS) break;

    // Each pair of workouts gets its own rest-day allowance. Include the
    // bridged rest day in the count, however often this pattern repeats.
    streak += gap;
  }

  return streak;
}
