import type { Id, Doc } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";
import { isCountableSetMetrics } from "./muscleOverview";
import {
  canonicalMuscleIds,
  muscleDefinitions,
  type BodyMap,
} from "./bodymapModel";

const DAY = 86400000;
/** ISO UTC date-only boundaries or explicit UTC timestamps; end is exclusive. */
export function bodymapPeriod(
  period?: { start: string; end: string },
  days = 7,
  now = Date.now(),
) {
  const parse = (value: string) => {
    if (!/^\d{4}-\d{2}-\d{2}(?:T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z)?$/.test(value))
      throw new Error("Periods require ISO UTC dates or timestamps.");
    const stamp = Date.parse(value);
    if (
      !Number.isFinite(stamp) ||
      new Date(stamp).toISOString().slice(0, 10) !== value.slice(0, 10)
    )
      throw new Error("Invalid period date.");
    return stamp;
  };
  if (!Number.isFinite(days) || days < 1 || days > 31)
    throw new Error("days must be between 1 and 31.");
  const end = period ? parse(period.end) : now;
  const start = period ? parse(period.start) : end - days * DAY;
  if (end <= start || end - start > 31 * DAY)
    throw new Error("A period must be positive and at most 31 days.");
  return {
    start,
    end,
    days: (end - start) / DAY,
    period: {
      start: new Date(start).toISOString(),
      end: new Date(end).toISOString(),
    },
  };
}

/** Bounded, owner-scoped reads. Fail on overflow rather than return partial comparisons. */
export async function loadBodymapActivation(
  ctx: QueryCtx,
  userId: Id<"users">,
  window: ReturnType<typeof bodymapPeriod>,
  budget = { used: 0 },
): Promise<BodyMap> {
  const bounded = <T>(rows: T[], limit: number) => {
    if (rows.length > limit)
      throw new Error("Body-map read limit exceeded. Choose a shorter period.");
    return rows;
  };
  const sessions = bounded(
    await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q
          .eq("userId", userId)
          .eq("status", "completed")
          .gte("startedAt", window.start)
          .lt("startedAt", window.end),
      )
      .take(101),
    100,
  );
  const values = new Map(
    muscleDefinitions.map(([id]) => [id, 0] as [string, number]),
  );
  const last = new Map<string, number>();
  const exerciseTotals = new Map<string, Map<string, number>>();
  const muscleCache = new Map<string, Doc<"muscleGroups"> | null>();
  const activationCache = new Map<string, Doc<"exerciseMuscleActivations">[]>();
  let reads = sessions.length;
  for (const session of sessions) {
    const [exercises, sets] = await Promise.all([
      ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .take(101),
      ctx.db
        .query("exerciseSets")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .take(1001),
    ]);
    bounded(exercises, 100);
    bounded(sets, 1000);
    reads += exercises.length + sets.length;
    if (reads > 6000 || budget.used + reads > 12000)
      throw new Error("Body-map read limit exceeded. Choose a shorter period.");
    const counts = new Map<string, number>();
    for (const set of sets)
      if (isCountableSetMetrics(set.metrics))
        counts.set(
          String(set.sessionExerciseId),
          (counts.get(String(set.sessionExerciseId)) ?? 0) + 1,
        );
    for (const exercise of exercises) {
      const count = counts.get(String(exercise._id)) ?? 0;
      if (!count) continue;
      let activations = activationCache.get(String(exercise.exerciseId));
      if (!activations) {
        activations = bounded(
          await ctx.db
            .query("exerciseMuscleActivations")
            .withIndex("by_exercise", (q) =>
              q.eq("exerciseId", exercise.exerciseId),
            )
            .take(101),
          100,
        );
        activationCache.set(String(exercise.exerciseId), activations);
        reads += activations.length;
      }
      const name = (await ctx.db.get(exercise.exerciseId))?.name ?? "Exercise";
      reads++;
      for (const activation of activations) {
        const key = String(activation.muscleGroupId);
        if (!muscleCache.has(key)) {
          muscleCache.set(key, await ctx.db.get(activation.muscleGroupId));
          reads++;
        }
        const muscle = muscleCache.get(key);
        if (!muscle) continue;
        const weighted =
          (count *
            Math.max(0, Math.min(100, activation.activationPercent ?? 100))) /
          100;
        if (!weighted) continue;
        for (const id of canonicalMuscleIds(muscle.name)) {
          values.set(id, (values.get(id) ?? 0) + weighted);
          last.set(id, Math.max(last.get(id) ?? 0, session.startedAt));
          const totals = exerciseTotals.get(id) ?? new Map<string, number>();
          totals.set(name, (totals.get(name) ?? 0) + weighted);
          exerciseTotals.set(id, totals);
        }
      }
      if (reads > 6000 || budget.used + reads > 12000)
        throw new Error(
          "Body-map read limit exceeded. Choose a shorter period.",
        );
    }
  }
  budget.used += reads;
  return {
    title: "Muscle activation",
    gender: "male",
    days: window.days,
    workouts: sessions.length,
    period: window.period,
    data: [...values].map(([muscleId, value]) => ({
      muscleId,
      value,
      label: "Weighted sets",
      metadata: {
        lastTrainedAt: last.has(muscleId)
          ? new Date(last.get(muscleId)!).toISOString()
          : null,
        mostCommonExercise:
          [...(exerciseTotals.get(muscleId) ?? [])].sort(
            (a, b) => b[1] - a[1],
          )[0]?.[0] ?? null,
      },
    })),
  };
}
