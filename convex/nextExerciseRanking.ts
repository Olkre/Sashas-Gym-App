/**
 * Ranking rules for `sessionCoach:nextExercise`. Pure functions with no
 * database access, so `ios-legacy/scripts/NextExerciseRankingRegression.mjs`
 * can run them directly. The rules are described in
 * `docs/next-exercise-suggestions.md`.
 */

const HOUR_MS = 60 * 60 * 1000;
const DAY_MS = 24 * HOUR_MS;

export const NEXT_EXERCISE_RULES = {
  /** A set counts toward a muscle when the exercise activates it at this percent or more. */
  directActivationPercent: 50,
  /** Direct sets per muscle per week when the muscle is fully trained. */
  weeklyTargetSets: 10,
  weekDays: 7,
  /** B must have followed A this many times, in this share of the workouts with A. */
  habitMinTimes: 3,
  habitMinShare: 0.4,
  /** A workout this old counts half as much toward a habit. */
  habitHalfLifeDays: 30,
  /** The weekday opener needs fewer repeats: there is one such day a week. */
  weekdayOpenerMinTimes: 2,
  /** A muscle is resting after this many direct sets in an earlier workout within the window. */
  restingSets: 6,
  restingHours: 48,
  /** Without a UTC offset, workouts this recent count as earlier today. */
  sameDayHours: 16,
  /** Hours after training when a muscle counts as fully recovered for the gap score. */
  recoveredHours: 72,
  sameAreaBoost: 1.5,
  /** "Others" only suggests exercises the person has not done for this long. */
  othersUnseenDays: 14,
  defaultUsualSets: 3,
  usualSetsWorkouts: 5,
  usualLengthWorkouts: 10,
  usualLengthMinWorkouts: 3,
  maxGapPicks: 2,
  maxOthersPicks: 1,
  maxChainSteps: 6,
} as const;

/** One completed workout: exercises in the order they were done, with their logged set counts. */
export type HistoryWorkout = {
  startedAt: number;
  exercises: Array<{ exerciseId: string; sets: number }>;
};

export type MuscleActivation = { muscleId: string; percent: number };

export type FriendExercise = { exerciseId: string; personName: string; performedAt: number };

export type NextExerciseInput = {
  now: number;
  /** Completed workouts from the last 90 days, in any order. */
  history: HistoryWorkout[];
  /** Exercises in the workout in progress, in order. Empty before the first exercise. */
  workoutExerciseIds: string[];
  /** Logged sets per exercise in the workout in progress. */
  workoutSets: Map<string, number>;
  /** The exercise just finished. Defaults to the last one in the workout. */
  afterExerciseId: string | null;
  /** Exercises the person dismissed. */
  excluded: Set<string>;
  /** Exercises that exist and are not archived. */
  usable: Set<string>;
  activations: Map<string, MuscleActivation[]>;
  muscles: Map<string, { name: string; categoryId: string | null }>;
  /** True only when the server verified the caller's active workout. */
  hasActiveSession: boolean;
  /** Exercises in followed people's active workouts. */
  friends: FriendExercise[];
  /** The person's offset from UTC, for the weekday opener. Null skips the weekday rule. */
  utcOffsetMinutes: number | null;
  limit: number;
};

export type NextExercisePick =
  | { source: "habit"; exerciseId: string; afterExerciseId: string | null; times: number; weekday: boolean }
  | { source: "gap"; exerciseId: string; muscleId: string; weekSets: number; targetSets: number }
  | { source: "others"; exerciseId: string; personName: string | null; performedAt: number | null; athletes: number };

export type NextExerciseResult = {
  anchorExerciseId: string | null;
  /** Sets after which the anchor counts as finished. */
  anchorUsualSets: number;
  /** How many exercises the person's workouts usually have. Null with too little history. */
  usualExerciseCount: number | null;
  picks: NextExercisePick[];
};

/** The middle value, taking the lower of the two middles so a suggestion shows sooner rather than later. */
function lowerMedian(values: number[]): number {
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.floor((sorted.length - 1) / 2)];
}

/** Days since 1 January 1970 in the person's time zone. */
function localDayOf(timestamp: number, utcOffsetMinutes: number): number {
  return Math.floor((timestamp + utcOffsetMinutes * 60 * 1000) / DAY_MS);
}

/** 0 is Sunday. */
function weekdayOf(timestamp: number, utcOffsetMinutes: number): number {
  const day = Math.floor((timestamp + utcOffsetMinutes * 60 * 1000) / DAY_MS);
  // 1 January 1970 was a Thursday.
  return (((day + 4) % 7) + 7) % 7;
}

export function usualSets(history: HistoryWorkout[], exerciseId: string): number {
  const rules = NEXT_EXERCISE_RULES;
  const counts = [...history]
    .sort((a, b) => b.startedAt - a.startedAt)
    .map((workout) => workout.exercises.find((row) => row.exerciseId === exerciseId)?.sets ?? 0)
    .filter((sets) => sets > 0)
    .slice(0, rules.usualSetsWorkouts);
  return counts.length === 0 ? rules.defaultUsualSets : lowerMedian(counts);
}

export function rankNextExercises(input: NextExerciseInput): NextExerciseResult {
  const rules = NEXT_EXERCISE_RULES;
  const { now, activations, muscles } = input;
  const history = [...input.history]
    .map((workout) => ({ ...workout, exercises: workout.exercises.filter((row) => row.sets > 0) }))
    .filter((workout) => workout.exercises.length > 0 && workout.startedAt <= now)
    .sort((a, b) => b.startedAt - a.startedAt);
  const inWorkout = new Set(input.workoutExerciseIds);
  const anchor = input.afterExerciseId ?? input.workoutExerciseIds[input.workoutExerciseIds.length - 1] ?? null;

  const direct = (exerciseId: string) =>
    (activations.get(exerciseId) ?? []).filter((item) => item.percent >= rules.directActivationPercent);
  const primaryMuscle = (exerciseId: string) => {
    let best: MuscleActivation | null = null;
    for (const item of activations.get(exerciseId) ?? []) {
      if (!best || item.percent > best.percent) best = item;
    }
    return best?.muscleId ?? null;
  };

  // Per-muscle and per-exercise totals from history.
  const weekSets = new Map<string, number>();
  const recentSets = new Map<string, number>();
  const lastTrainedAt = new Map<string, number>();
  const lastDoneAt = new Map<string, number>();
  const sessionsByMuscle = new Map<string, Map<string, number>>();
  const add = (map: Map<string, number>, key: string, amount: number) => map.set(key, (map.get(key) ?? 0) + amount);
  for (const workout of history) {
    for (const row of workout.exercises) {
      if (!lastDoneAt.has(row.exerciseId)) lastDoneAt.set(row.exerciseId, workout.startedAt);
      for (const { muscleId } of direct(row.exerciseId)) {
        if (workout.startedAt >= now - rules.weekDays * DAY_MS) add(weekSets, muscleId, row.sets);
        if (workout.startedAt >= now - rules.restingHours * HOUR_MS) add(recentSets, muscleId, row.sets);
        if (!lastTrainedAt.has(muscleId)) lastTrainedAt.set(muscleId, workout.startedAt);
        const byExercise = sessionsByMuscle.get(muscleId) ?? new Map<string, number>();
        add(byExercise, row.exerciseId, 1);
        sessionsByMuscle.set(muscleId, byExercise);
      }
    }
  }
  // The workout in progress counts toward this week, and its muscles are in use, not resting.
  const musclesToday = new Set<string>();
  const categoriesToday = new Set<string>();
  for (const exerciseId of input.workoutExerciseIds) {
    for (const { muscleId } of direct(exerciseId)) {
      musclesToday.add(muscleId);
      const categoryId = muscles.get(muscleId)?.categoryId;
      if (categoryId) categoriesToday.add(categoryId);
      add(weekSets, muscleId, input.workoutSets.get(exerciseId) ?? 0);
    }
  }

  // Exercises from an earlier workout today, and the muscles they mainly work: the
  // person already did those today, so suggestions move on to something else.
  const offset = input.utcOffsetMinutes;
  const earlierToday = (startedAt: number) =>
    offset === null ? startedAt >= now - rules.sameDayHours * HOUR_MS : localDayOf(startedAt, offset) === localDayOf(now, offset);
  const doneToday = new Set<string>();
  const musclesDoneToday = new Set<string>();
  for (const workout of history) {
    if (!earlierToday(workout.startedAt)) continue;
    for (const row of workout.exercises) {
      doneToday.add(row.exerciseId);
      const muscleId = primaryMuscle(row.exerciseId);
      if (muscleId) musclesDoneToday.add(muscleId);
    }
  }

  const resting = (exerciseId: string) => {
    const muscleId = primaryMuscle(exerciseId);
    if (!muscleId || musclesToday.has(muscleId)) return false;
    if (musclesDoneToday.has(muscleId)) return true;
    return (recentSets.get(muscleId) ?? 0) >= rules.restingSets;
  };
  const picked = new Set<string>();
  const eligible = (exerciseId: string) =>
    input.usable.has(exerciseId) &&
    !inWorkout.has(exerciseId) &&
    !input.excluded.has(exerciseId) &&
    !picked.has(exerciseId) &&
    !doneToday.has(exerciseId) &&
    !resting(exerciseId);

  const picks: NextExercisePick[] = [];
  const take = (pick: NextExercisePick) => {
    picks.push(pick);
    picked.add(pick.exerciseId);
  };
  const weightOf = (workout: HistoryWorkout) =>
    Math.pow(0.5, Math.max(0, now - workout.startedAt) / (rules.habitHalfLifeDays * DAY_MS));

  // 1. Habit: what usually follows the anchor, or the usual opener before the first exercise.
  if (anchor) {
    const contains = new Map<string, number>();
    const follows = new Map<string, Map<string, { times: number; weight: number }>>();
    for (const workout of history) {
      const weight = weightOf(workout);
      const ids = workout.exercises.map((row) => row.exerciseId);
      ids.forEach((id, index) => {
        add(contains, id, weight);
        const next = ids[index + 1];
        if (!next || next === id) return;
        const byNext = follows.get(id) ?? new Map<string, { times: number; weight: number }>();
        const entry = byNext.get(next) ?? { times: 0, weight: 0 };
        entry.times += 1;
        entry.weight += weight;
        byNext.set(next, entry);
        follows.set(id, byNext);
      });
    }
    const usualFollower = (exerciseId: string) => {
      let best: { exerciseId: string; times: number; share: number } | null = null;
      for (const [next, entry] of follows.get(exerciseId) ?? []) {
        const share = entry.weight / (contains.get(exerciseId) ?? 1);
        if (entry.times < rules.habitMinTimes || share < rules.habitMinShare) continue;
        if (!best || share > best.share || (share === best.share && next < best.exerciseId)) {
          best = { exerciseId: next, times: entry.times, share };
        }
      }
      return best;
    };
    // If the usual follower is already in the workout, carry on to what follows it.
    let from = anchor;
    const visited = new Set<string>([anchor]);
    for (let step = 0; step < rules.maxChainSteps; step += 1) {
      const follower = usualFollower(from);
      if (!follower || visited.has(follower.exerciseId)) break;
      if (eligible(follower.exerciseId)) {
        take({ source: "habit", exerciseId: follower.exerciseId, afterExerciseId: from, times: follower.times, weekday: false });
        break;
      }
      if (!inWorkout.has(follower.exerciseId)) break;
      visited.add(follower.exerciseId);
      from = follower.exerciseId;
    }
  } else {
    const opener = (workouts: HistoryWorkout[], minTimes: number) => {
      let total = 0;
      const firsts = new Map<string, { times: number; weight: number }>();
      for (const workout of workouts) {
        const weight = weightOf(workout);
        total += weight;
        const first = workout.exercises[0].exerciseId;
        const entry = firsts.get(first) ?? { times: 0, weight: 0 };
        entry.times += 1;
        entry.weight += weight;
        firsts.set(first, entry);
      }
      let best: { exerciseId: string; times: number; share: number } | null = null;
      for (const [exerciseId, entry] of firsts) {
        const share = entry.weight / total;
        if (entry.times < minTimes || share < rules.habitMinShare) continue;
        if (!best || share > best.share || (share === best.share && exerciseId < best.exerciseId)) {
          best = { exerciseId, times: entry.times, share };
        }
      }
      return best;
    };
    const sameWeekday = offset === null
      ? null
      : opener(history.filter((workout) => weekdayOf(workout.startedAt, offset) === weekdayOf(now, offset)), rules.weekdayOpenerMinTimes);
    const usual = sameWeekday ?? opener(history, rules.habitMinTimes);
    if (usual && eligible(usual.exerciseId)) {
      take({ source: "habit", exerciseId: usual.exerciseId, afterExerciseId: null, times: usual.times, weekday: sameWeekday !== null });
    }
  }

  // 2. Gap: the muscles furthest behind this week that have had time to recover.
  const gaps = [...sessionsByMuscle.keys()]
    .map((muscleId) => {
      const sets = weekSets.get(muscleId) ?? 0;
      const hours = (now - (lastTrainedAt.get(muscleId) ?? 0)) / HOUR_MS;
      const recovery = Math.min(1, Math.max(0, (hours - rules.restingHours) / (rules.recoveredHours - rules.restingHours)));
      const categoryId = muscles.get(muscleId)?.categoryId ?? null;
      const boost = categoryId && categoriesToday.has(categoryId) ? rules.sameAreaBoost : 1;
      return { muscleId, sets, categoryId, score: Math.max(0, rules.weeklyTargetSets - sets) * recovery * boost };
    })
    .filter((gap) => gap.score > 0 && muscles.has(gap.muscleId))
    .sort((a, b) => b.score - a.score || (muscles.get(a.muscleId)!.name).localeCompare(muscles.get(b.muscleId)!.name));
  const gapCategories = new Set<string>();
  const fillingStart = input.workoutExerciseIds.length === 0 && anchor === null;
  const gapLimit = fillingStart ? input.limit : rules.maxGapPicks;
  const exercisesForGap = (muscleId: string) => [...(sessionsByMuscle.get(muscleId) ?? [])]
    .filter(([exerciseId]) => eligible(exerciseId))
    .sort((a, b) => b[1] - a[1] || (lastDoneAt.get(b[0]) ?? 0) - (lastDoneAt.get(a[0]) ?? 0) || a[0].localeCompare(b[0]));
  let gapPicks = 0;
  for (const gap of gaps) {
    if (gapPicks >= gapLimit || picks.length >= input.limit) break;
    // One pick per body area, so two heads of the same muscle don't fill both slots.
    if (gap.categoryId && gapCategories.has(gap.categoryId)) continue;
    const exercise = exercisesForGap(gap.muscleId)[0];
    if (!exercise) continue;
    take({ source: "gap", exerciseId: exercise[0], muscleId: gap.muscleId, weekSets: gap.sets, targetSets: rules.weeklyTargetSets });
    if (gap.categoryId) gapCategories.add(gap.categoryId);
    gapPicks += 1;
  }

  // Starter rows have room for more choices: fill remaining slots with familiar
  // alternatives for recovered muscles after the diverse first pass.
  if (fillingStart) {
    for (const gap of gaps) {
      for (const [exerciseId] of exercisesForGap(gap.muscleId)) {
        if (picks.length >= input.limit) break;
        if (!eligible(exerciseId)) continue;
        take({ source: "gap", exerciseId, muscleId: gap.muscleId, weekSets: gap.sets, targetSets: rules.weeklyTargetSets });
      }
      if (picks.length >= input.limit) break;
    }
  }

  // 3. Others: a single live-training idea, after personal habits and gaps.
  const unseen = (exerciseId: string) => (lastDoneAt.get(exerciseId) ?? 0) < now - rules.othersUnseenDays * DAY_MS;
  const fitsToday = (exerciseId: string) =>
    musclesToday.size === 0 || direct(exerciseId).some((item) => musclesToday.has(item.muscleId));
  const fromOthers = (exerciseId: string) => eligible(exerciseId) && unseen(exerciseId) && fitsToday(exerciseId);
  let othersPicks = 0;
  for (const friend of (input.hasActiveSession ? [...input.friends] : []).sort((a, b) => b.performedAt - a.performedAt)) {
    if (picks.length >= input.limit || othersPicks >= rules.maxOthersPicks) break;
    if (!fromOthers(friend.exerciseId)) continue;
    take({
      source: "others",
      exerciseId: friend.exerciseId,
      personName: friend.personName,
      performedAt: friend.performedAt,
      athletes: 0,
    });
    othersPicks += 1;
  }

  const lengths = history.slice(0, rules.usualLengthWorkouts).map((workout) => workout.exercises.length);
  return {
    anchorExerciseId: anchor,
    anchorUsualSets: anchor ? usualSets(history, anchor) : rules.defaultUsualSets,
    usualExerciseCount: lengths.length >= rules.usualLengthMinWorkouts ? lowerMedian(lengths) : null,
    picks: picks.slice(0, input.limit),
  };
}
