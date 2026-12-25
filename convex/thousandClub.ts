import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";

import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { internal } from "./_generated/api";
import { canViewProfileTraining } from "./profilePrivacy";
import { resolveUserSummary } from "./home";

/** Competition-style big three used for the 1000 club total. */
export type ThousandClubLift = "squat" | "bench" | "deadlift";

export type ThousandClubSet = {
  weightLb: number;
  reps: number;
  date?: number;
};

export type ThousandClubLiftStats = {
  lift: ThousandClubLift;
  exerciseId: Id<"exercises"> | null;
  exerciseName: string | null;
  /** Heaviest recorded bar weight (lb), typically a direct 1RM when logged. */
  recordedLb: number | null;
  recordedReps: number | null;
  recordedDate: number | null;
  /**
   * Best Epley estimate across every logged set, including true 1RMs.
   * Never lower than `recordedLb`.
   */
  estimatedLb: number | null;
  /** Source set for the estimate (the set with the highest Epley). */
  volumeWeightLb: number | null;
  volumeReps: number | null;
  estimatedDate: number | null;
};

const LIFT_ORDER: ThousandClubLift[] = ["squat", "bench", "deadlift"];

const liftStatsValidator = v.object({
  lift: v.union(v.literal("squat"), v.literal("bench"), v.literal("deadlift")),
  exerciseId: v.union(v.id("exercises"), v.null()),
  exerciseName: v.union(v.string(), v.null()),
  recordedLb: v.union(v.number(), v.null()),
  recordedReps: v.union(v.number(), v.null()),
  recordedDate: v.optional(v.union(v.number(), v.null())),
  estimatedLb: v.union(v.number(), v.null()),
  volumeWeightLb: v.union(v.number(), v.null()),
  volumeReps: v.union(v.number(), v.null()),
  estimatedDate: v.optional(v.union(v.number(), v.null())),
});

const historyPointValidator = v.object({
  date: v.number(),
  recordedTotalLb: v.union(v.number(), v.null()),
  estimatedTotalLb: v.union(v.number(), v.null()),
  recordedLifts: v.union(v.array(v.number()), v.null()),
  estimatedLifts: v.union(v.array(v.number()), v.null()),
});

/**
 * Epley 1RM — identical to FastGym `HistoryChartView.estimatedOneRepMax`
 * and SGym `ProgressChartLayout.estimatedOneRepMax`.
 */
export function estimatedOneRepMaxLb(weightLb: number, reps: number): number {
  if (!(weightLb > 0) || !(reps > 0)) return 0;
  if (reps <= 1) return weightLb;
  return weightLb * (1 + reps / 30);
}

/**
 * Classify a catalog exercise into squat / bench / deadlift.
 * Prefers competition-style variations and rejects common accessories.
 */
export function classifyThousandClubLift(
  name: string,
  exerciseType?: string,
): ThousandClubLift | null {
  const normalized = name.toLowerCase().replace(/\s+/g, " ").trim();
  if (!normalized) return null;

  if (/\bdeadlift\b/.test(normalized)) {
    if (
      /\b(romanian|stiff|straight.?leg|sumo|trap|hex|landmine|deficit|pause|rack|block|single.?leg|rdl)\b/.test(
        normalized,
      )
    ) {
      return null;
    }
    return "deadlift";
  }

  if (/\bbench\b/.test(normalized) && /\bpress\b/.test(normalized)) {
    if (
      /\b(incline|decline|close.?grip|wide.?grip|floor|pin|board|spoto|reverse|dumbbell|machine|smith|cable|landmine)\b/.test(
        normalized,
      )
    ) {
      return null;
    }
    if (exerciseType && exerciseType !== "barbell" && exerciseType !== "general") {
      return null;
    }
    return "bench";
  }

  if (/\bsquat\b/.test(normalized)) {
    // "heck" is a common typo for hack squat and must not count as the big-three squat.
    if (
      /\b(front|goblet|hack|heck|belt|split|bulgarian|overhead|box|pistol|jump|sissy|zercher|safety|landmine|dumbbell|machine|smith|cable|pendulum)\b/.test(
        normalized,
      )
    ) {
      return null;
    }
    if (exerciseType && exerciseType !== "barbell" && exerciseType !== "general") {
      return null;
    }
    return "squat";
  }

  return null;
}

/** Prefer shorter competition names and barbell equipment when several match. */
export function liftMatchScore(name: string, exerciseType: string): number {
  const normalized = name.toLowerCase().replace(/\s+/g, " ").trim();
  let score = 0;
  if (exerciseType === "barbell") score += 40;
  if (/^(barbell )?(back )?squat$/.test(normalized)) score += 30;
  if (/^(barbell )?bench press$/.test(normalized)) score += 30;
  if (/^(barbell |conventional )?(deadlift)$/.test(normalized)) score += 30;
  if (/back squat/.test(normalized)) score += 10;
  if (/conventional/.test(normalized)) score += 8;
  // Shorter names are usually the primary library entry.
  score += Math.max(0, 24 - normalized.length);
  return score;
}

/**
 * Same pick as the exercise chart's 1RM axis: the set with the highest
 * Epley estimate (true singles count as their own max).
 */
export function pickBestEstimateSet(sets: ThousandClubSet[]): ThousandClubSet | null {
  let best: ThousandClubSet | null = null;
  let bestEstimate = 0;
  for (const set of sets) {
    if (!(set.weightLb > 0) || !(set.reps > 0)) continue;
    const estimate = estimatedOneRepMaxLb(set.weightLb, set.reps);
    if (estimate > bestEstimate + 1e-9) {
      best = set;
      bestEstimate = estimate;
    } else if (
      Math.abs(estimate - bestEstimate) <= 1e-9 &&
      set.date &&
      (!best?.date || set.date > best.date)
    ) {
      best = set;
    }
  }
  return best;
}

/**
 * Direct/recorded value: the heaviest bar weight actually lifted. A heavier
 * multi-rep set beats a lighter single (345 × 2 proves more than 330 × 1).
 * Ties at the same weight go to more reps, then the latest set.
 */
export function pickRecordedSet(sets: ThousandClubSet[]): ThousandClubSet | null {
  let best: ThousandClubSet | null = null;
  for (const set of sets) {
    if (!(set.weightLb > 0) || !(set.reps > 0)) continue;
    if (
      !best ||
      set.weightLb > best.weightLb + 1e-9 ||
      (Math.abs(set.weightLb - best.weightLb) <= 1e-9 &&
        (set.reps > best.reps ||
          (set.reps === best.reps &&
            set.date &&
            (!best.date || set.date > best.date))))
    ) {
      best = set;
    }
  }
  return best;
}

export function buildLiftStats(
  lift: ThousandClubLift,
  exerciseId: Id<"exercises"> | null,
  exerciseName: string | null,
  sets: ThousandClubSet[],
): ThousandClubLiftStats {
  const recorded = pickRecordedSet(sets);
  const recordedLb = recorded ? roundLift(recorded.weightLb) : null;
  const recordedDate = recorded?.date ?? null;
  // Highest Epley across every set, including 1RMs. That is always ≥ the
  // recorded bar weight for the same history, so Estimated never undercuts Normal.
  const source = pickBestEstimateSet(sets);
  const fromSets =
    source != null ? estimatedOneRepMaxLb(source.weightLb, source.reps) : null;
  const estimatedRaw =
    fromSets != null && recordedLb != null
      ? Math.max(fromSets, recordedLb)
      : (fromSets ?? recordedLb);
  const estimatedDate = source?.date ?? recordedDate ?? null;
  return {
    lift,
    exerciseId,
    exerciseName,
    recordedLb,
    recordedReps: recorded ? recorded.reps : null,
    recordedDate,
    estimatedLb:
      estimatedRaw != null && estimatedRaw > 0 ? roundLift(estimatedRaw) : null,
    volumeWeightLb: source ? roundLift(source.weightLb) : null,
    volumeReps: source ? source.reps : null,
    estimatedDate,
  };
}

function roundLift(value: number): number {
  return Math.round(value * 10) / 10;
}

function isClubWeight(value: unknown): value is number {
  return typeof value === "number" && value > 0 && value <= Number.MAX_SAFE_INTEGER;
}

function strengthSet(
  metrics: Doc<"exerciseSets">["metrics"],
  date?: number,
): ThousandClubSet | null {
  if (!metrics || metrics.kind !== "strength") return null;
  const reps =
    typeof metrics.reps === "number" && Number.isFinite(metrics.reps)
      ? metrics.reps
      : 0;
  const weightLb =
    typeof metrics.weightLb === "number" && Number.isFinite(metrics.weightLb)
      ? metrics.weightLb
      : 0;
  if (!(reps > 0) || !isClubWeight(roundLift(weightLb)) ||
    !isClubWeight(roundLift(estimatedOneRepMaxLb(weightLb, reps)))) return null;
  return { weightLb, reps, date: date != null && Number.isFinite(new Date(date).getTime()) ? date : undefined };
}

/**
 * Own-account 1000 club application: squat + bench + deadlift in pounds.
 * `recorded*` are direct logged values; `estimated*` are the best Epley 1RM
 * per lift (including true singles) and are never below recorded.
 * Sets from the current unfinished (active) workout count alongside completed history.
 */
export const getMine = query({
  args: {},
  returns: v.object({
    goalLb: v.number(),
    lifts: v.array(liftStatsValidator),
    recordedTotalLb: v.union(v.number(), v.null()),
    estimatedTotalLb: v.union(v.number(), v.null()),
    historyPoints: v.optional(v.array(historyPointValidator)),
  }),
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return emptySummary();
    return calculateSummary(ctx, userId);
  },
});

function emptySummary() {
  return { goalLb: 1000, lifts: LIFT_ORDER.map(lift => buildLiftStats(lift, null, null, [])),
    recordedTotalLb: null, estimatedTotalLb: null, historyPoints: [] };
}

async function calculateSummary(ctx: QueryCtx, userId: Id<"users">, includeHistory = true) {
    const completedSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "completed"),
      )
      .order("desc")
      .take(400);
    // Live workout sets should move the club total before the session is finished.
    const activeSession = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "active"),
      )
      .order("desc")
      .first();
    const sessions = activeSession
      ? [...completedSessions, activeSession]
      : completedSessions;

    type Candidate = {
      exerciseId: Id<"exercises">;
      name: string;
      exerciseType: string;
      score: number;
      sets: ThousandClubSet[];
    };
    const candidates: Record<ThousandClubLift, Map<string, Candidate>> = {
      squat: new Map(),
      bench: new Map(),
      deadlift: new Map(),
    };
    // Bound concurrency while avoiding hundreds of serial database round trips.
    const exerciseCache = new Map<string, Doc<"exercises"> | null>();
    for (let offset = 0; offset < sessions.length; offset += 20) {
      const batch = sessions.slice(offset, offset + 20);
      const rows = await Promise.all(batch.map(session => ctx.db.query("sessionExercises")
        .withIndex("by_session", q => q.eq("sessionId", session._id)).collect()));
      const exerciseIds = [...new Set(rows.flat().map(row => row.exerciseId))];
      await Promise.all(exerciseIds.map(async id => {
        if (!exerciseCache.has(id)) exerciseCache.set(id, await ctx.db.get(id));
      }));
      const matching = rows.flatMap((group, index) => group.flatMap(row => {
        const exercise = exerciseCache.get(row.exerciseId);
        const lift = exercise && !exercise.isArchived ? classifyThousandClubLift(exercise.name, exercise.exerciseType) : null;
        return exercise && lift ? [{ row, exercise, lift, date: batch[index].startedAt }] : [];
      }));
      const setsByRow = await Promise.all(matching.map(({ row }) => ctx.db.query("exerciseSets")
        .withIndex("by_session_exercise_order", q => q.eq("sessionExerciseId", row._id)).collect()));
      matching.forEach(({ exercise, lift, date }, index) => {
        const strengthSets = setsByRow[index].map(set => strengthSet(set.metrics, date))
          .filter((set): set is ThousandClubSet => set != null);
        if (!strengthSets.length) return;
        const key = String(exercise._id);
        const existing = candidates[lift].get(key);
        if (existing) existing.sets.push(...strengthSets);
        else candidates[lift].set(key, { exerciseId: exercise._id, name: exercise.name,
          exerciseType: exercise.exerciseType, score: liftMatchScore(exercise.name, exercise.exerciseType), sets: strengthSets });
      });
    }

    const chosenLifts: Array<{ candidate: Candidate; lift: ThousandClubLift } | null> =
      LIFT_ORDER.map((lift) => {
        const options = Array.from(candidates[lift].values());
        if (options.length === 0) return null;
        options.sort((a, b) => {
          if (b.score !== a.score) return b.score - a.score;
          if (b.sets.length !== a.sets.length) return b.sets.length - a.sets.length;
          const aBest = pickRecordedSet(a.sets)?.weightLb ?? 0;
          const bBest = pickRecordedSet(b.sets)?.weightLb ?? 0;
          return bBest - aBest;
        });
        return { candidate: options[0]!, lift };
      });

    const lifts = chosenLifts.map((entry, index) => {
      const lift = LIFT_ORDER[index];
      if (!entry) return buildLiftStats(lift, null, null, []);
      const chosen = entry.candidate;
      return buildLiftStats(lift, chosen.exerciseId, chosen.name, chosen.sets);
    });

    const sum = (values: Array<number | null>) => {
      if (values.some((value) => value == null)) return null;
      const total = roundLift(values.reduce<number>((total, value) => total + (value ?? 0), 0));
      return isClubWeight(total) ? total : null;
    };
    const summary = {
      goalLb: 1000,
      lifts,
      recordedTotalLb: sum(lifts.map((lift) => lift.recordedLb)),
      estimatedTotalLb: sum(lifts.map((lift) => lift.estimatedLb)),
    };
    if (!includeHistory) return summary;

    // Progression history points across the chosen big three lifts
    const historyPoints: Array<{
      date: number;
      recordedTotalLb: number | null;
      estimatedTotalLb: number | null;
      recordedLifts: number[] | null;
      estimatedLifts: number[] | null;
    }> = [];

    // Group sets by calendar day (UTC midnight)
    type DayItem = { liftIndex: number; set: ThousandClubSet };
    const dayMap = new Map<number, DayItem[]>();

    for (let i = 0; i < chosenLifts.length; i++) {
      const entry = chosenLifts[i];
      if (!entry) continue;
      for (const set of entry.candidate.sets) {
        if (set.date == null) continue;
        const dayKey = Math.floor(set.date / 86_400_000) * 86_400_000;
        const list = dayMap.get(dayKey) ?? [];
        list.push({ liftIndex: i, set });
        dayMap.set(dayKey, list);
      }
    }

    const sortedDays = Array.from(dayMap.keys()).sort((a, b) => a - b);
    const recordedBest: Array<ThousandClubSet | null> = [null, null, null];
    const estimatedBest: Array<ThousandClubSet | null> = [null, null, null];
    let lastRecTotal: number | null = null;
    let lastEstTotal: number | null = null;

    for (const day of sortedDays) {
      for (const item of dayMap.get(day)!) {
        const previousRecorded = recordedBest[item.liftIndex];
        const previousEstimated = estimatedBest[item.liftIndex];
        recordedBest[item.liftIndex] = pickRecordedSet(previousRecorded ? [previousRecorded, item.set] : [item.set]);
        estimatedBest[item.liftIndex] = pickBestEstimateSet(previousEstimated ? [previousEstimated, item.set] : [item.set]);
      }

      const recValues = recordedBest.map((set) => set?.weightLb ?? null);
      const estValues = estimatedBest.map((best, idx) => {
        const rec = recValues[idx];
        const fromEst = best ? estimatedOneRepMaxLb(best.weightLb, best.reps) : null;
        if (fromEst == null && rec == null) return null;
        return fromEst != null && rec != null ? Math.max(fromEst, rec) : (fromEst ?? rec);
      });

      const allRecorded = recValues.every((v) => v != null);
      const allEstimated = estValues.every((v) => v != null);

      const recTotal = sum(recValues);
      const estTotal = sum(estValues);

      const recChanged =
        recTotal != null &&
        (lastRecTotal == null || Math.abs(recTotal - lastRecTotal) >= 0.05);
      const estChanged =
        estTotal != null &&
        (lastEstTotal == null || Math.abs(estTotal - lastEstTotal) >= 0.05);

      if (recChanged || estChanged) {
        lastRecTotal = recTotal;
        lastEstTotal = estTotal;
        historyPoints.push({
          date: day,
          recordedTotalLb: recTotal,
          estimatedTotalLb: estTotal,
          recordedLifts: allRecorded ? recValues.map((v) => roundLift(v!)) : null,
          estimatedLifts: allEstimated ? estValues.map((v) => roundLift(v!)) : null,
        });
      }
    }

    return { ...summary, historyPoints };
}

// Run without a cursor to backfill every account after deploying the rankings table.
// Schedule separate transactions so one unusually large account cannot stop the refresh.
export const refreshRankings = internalMutation({
  args: { cursor: v.optional(v.union(v.string(), v.null())) },
  returns: v.null(),
  handler: async (ctx, args): Promise<null> => {
    const page = await ctx.db.query("users").paginate({ cursor: args.cursor ?? null, numItems: 25 });
    for (const user of page.page) await ctx.scheduler.runAfter(0, internal.thousandClub.refreshRanking, { userId: user._id });
    if (!page.isDone) await ctx.scheduler.runAfter(0, internal.thousandClub.refreshRankings, { cursor: page.continueCursor });
    return null;
  },
});

export const refreshRanking = internalMutation({
  args: { userId: v.id("users") },
  returns: v.null(),
  handler: async (ctx, { userId }): Promise<null> => {
    await recalculateRanking(ctx, userId);
    return null;
  },
});

/**
 * Pull-to-refresh on the 1000 club screen: recompute the signed-in user's
 * leaderboard row from the database now instead of waiting for the hourly cron.
 */
export const refreshMine = mutation({
  args: {},
  returns: v.null(),
  handler: async (ctx): Promise<null> => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;
    await recalculateRanking(ctx, userId);
    return null;
  },
});

async function recalculateRanking(ctx: MutationCtx, userId: Id<"users">): Promise<void> {
  const [user, isPublic, existing] = await Promise.all([
    ctx.db.get(userId),
    canViewProfileTraining(ctx, null, userId),
    ctx.db.query("thousandClubRankings").withIndex("by_user", q => q.eq("userId", userId)).take(25),
  ]);
  const summary = user && isPublic ? await calculateSummary(ctx, userId, false) : null;
  const recordedLb = summary?.recordedTotalLb;
  const estimatedLb = summary?.estimatedTotalLb;
  if (isClubWeight(recordedLb) && isClubWeight(estimatedLb)) {
    const [current, ...duplicates] = existing;
    const liftValues = (mode: "recordedLb" | "estimatedLb") => {
      const squat = summary?.lifts.find(lift => lift.lift === "squat")?.[mode];
      const bench = summary?.lifts.find(lift => lift.lift === "bench")?.[mode];
      const deadlift = summary?.lifts.find(lift => lift.lift === "deadlift")?.[mode];
      return isClubWeight(squat) && isClubWeight(bench) && isClubWeight(deadlift)
        ? { squat, bench, deadlift } : undefined;
    };
    const value = { userId, recordedLb, estimatedLb, recordedLifts: liftValues("recordedLb"),
      estimatedLifts: liftValues("estimatedLb"), updatedAt: Date.now() };
    if (current) await ctx.db.patch(current._id, value);
    else await ctx.db.insert("thousandClubRankings", value);
    await Promise.all(duplicates.map(row => ctx.db.delete(row._id)));
  } else {
    await Promise.all(existing.map(row => ctx.db.delete(row._id)));
  }
  if (existing.length === 25) await ctx.scheduler.runAfter(0, internal.thousandClub.refreshRanking, { userId });
}

export const leaderboard = query({
  args: { estimated: v.boolean() },
  returns: v.array(v.object({ userId: v.id("users"), name: v.string(), imageUrl: v.union(v.string(), v.null()),
    totalLb: v.number(), isSelf: v.boolean(),
    squatLb: v.optional(v.number()), benchLb: v.optional(v.number()), deadliftLb: v.optional(v.number()) })),
  handler: async (ctx, args) => {
    const viewer = await getAuthUserId(ctx);
    if (!viewer) return [];
    const rows = args.estimated
      ? await ctx.db.query("thousandClubRankings")
        .withIndex("by_estimated", q => q.gt("estimatedLb", 0).lte("estimatedLb", Number.MAX_SAFE_INTEGER))
        .order("desc").take(200)
      : await ctx.db.query("thousandClubRankings")
        .withIndex("by_recorded", q => q.gt("recordedLb", 0).lte("recordedLb", Number.MAX_SAFE_INTEGER))
        .order("desc").take(200);

    const candidates = new Map<Id<"users">, { totalLb: number; lifts?: { squat: number; bench: number; deadlift: number } }>();
    for (const row of rows) {
      if (!isClubWeight(row.recordedLb) || !isClubWeight(row.estimatedLb) || row.estimatedLb < row.recordedLb) continue;
      const userId = typeof row.userId === "string" ? ctx.db.normalizeId("users", row.userId) : null;
      if (userId && !candidates.has(userId)) {
        candidates.set(userId, { totalLb: args.estimated ? row.estimatedLb : row.recordedLb,
          lifts: args.estimated ? row.estimatedLifts : row.recordedLifts });
      }
    }

    const entries = await Promise.all(Array.from(candidates, async ([userId, { totalLb, lifts }]) => {
      const [isPublic, blocked, blockedBy, user] = await Promise.all([
        canViewProfileTraining(ctx, null, userId),
        ctx.db.query("userBlocks").withIndex("by_user_blocked", q => q.eq("userId", viewer).eq("blockedUserId", userId)).first(),
        ctx.db.query("userBlocks").withIndex("by_user_blocked", q => q.eq("userId", userId).eq("blockedUserId", viewer)).first(),
        ctx.db.get(userId),
      ]);
      if (!isPublic || blocked || blockedBy || !user) return null;
      const name = (typeof user.name === "string" && user.name.trim()) || "Member";
      // Same photo source as the community leaderboard and profile pages.
      const { userImageUrl: imageUrl } = await resolveUserSummary(ctx, userId);
      const breakdown = lifts && isClubWeight(lifts.squat) && isClubWeight(lifts.bench) && isClubWeight(lifts.deadlift)
        ? { squatLb: lifts.squat, benchLb: lifts.bench, deadliftLb: lifts.deadlift } : {};
      return { userId, name, imageUrl, totalLb, isSelf: userId === viewer, ...breakdown };
    }));
    return entries.filter((entry): entry is NonNullable<typeof entry> => entry !== null).slice(0, 50);
  },
});
