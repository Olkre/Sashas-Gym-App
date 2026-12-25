import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, query, type QueryCtx } from "./_generated/server";
import { getGuestAwareUserId } from "./guest";
import { rankNextExercises, type FriendExercise, type HistoryWorkout } from "./nextExerciseRanking";
import { visibleTrainingUserIds } from "./profilePrivacy";

/**
 * Suggestions for the workout in progress. Works at the level of individual
 * muscles (rear delts, side delts, a part of the leg), not just categories.
 *
 * Rules, all deterministic:
 * - "This week" is the last 7 days of completed sessions plus the current workout.
 * - A set counts toward a muscle when the exercise activates it at 50% or more.
 * - Candidates are muscles the user has trained in the last 90 days, with the
 *   fewest direct sets this week. Muscles already at the weekly threshold are skipped.
 * - Exercises are the ones the user has done most for that muscle in the last
 *   90 days, leaving out exercises already in this workout.
 */

const DAY_MS = 24 * 60 * 60 * 1000;
const WINDOW_DAYS = 7;
const HISTORY_DAYS = 90;
const DIRECT_ACTIVATION_PERCENT = 50;
const WEEKLY_DIRECT_SET_THRESHOLD = 10;
const MAX_MUSCLES = 6;
const MAX_EXERCISES_PER_MUSCLE = 3;
const MAX_SESSIONS = 120;
const MAX_ACTIVATIONS = 4000;

function isMeaningfulSet(metrics: any): boolean {
  if (!metrics || typeof metrics.kind !== "string") return false;
  if (metrics.kind === "strength") return (metrics.reps ?? 0) > 0 || (metrics.weightLb ?? 0) > 0;
  if (metrics.kind === "holds") return (metrics.durationSeconds ?? 0) > 0;
  if (metrics.kind === "cardio") return (metrics.durationMinutes ?? 0) > 0 || (metrics.distanceMiles ?? 0) > 0;
  if (metrics.kind === "activity") return (metrics.durationMinutes ?? 0) > 0;
  return false;
}

/** "3×10@135lb" when every set matches, otherwise the sets separated by commas. */
function describeSets(sets: any[]): string | null {
  const parts = sets.map((set) => {
    const metrics = set.metrics;
    if (metrics.kind === "strength") {
      return `${metrics.reps}${metrics.weightLb ? `@${metrics.weightLb}lb` : ""}`;
    }
    if (metrics.kind === "holds") return `${metrics.durationSeconds}s${metrics.weightLb ? `+${metrics.weightLb}lb` : ""}`;
    if (metrics.kind === "cardio" || metrics.kind === "activity") return `${metrics.durationMinutes ?? 0} min`;
    return "";
  });
  if (parts.length === 0) return null;
  if (parts.every((part) => part === parts[0])) return `${parts.length}×${parts[0]}`;
  return parts.join(", ");
}

type Usage = {
  sessionIds: Set<string>;
  lastStartedAt: number;
  lastSets: any[];
};

/** Direct sets per muscle, and per exercise and muscle, for one workout. */
async function countWorkout(ctx: QueryCtx, session: Doc<"gymSessions">) {
  const exercises = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session", (q) => q.eq("sessionId", session._id))
    .take(100);
  const sets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
    .take(1000);
  // In the order the exercises were done; next-exercise habits depend on it.
  const perExercise = [...exercises].sort((a, b) => a.order - b.order).map((row) => ({
    exerciseId: String(row.exerciseId),
    sets: sets.filter((set) => set.sessionExerciseId === row._id && isMeaningfulSet(set.metrics)),
  }));
  return perExercise;
}

const POPULAR_WINDOW_DAYS = 30;
const POPULAR_SESSION_LIMIT = 300;
const POPULAR_RANKING_LIMIT = 500;
const POPULARITY_KEY = "global-30d";

/**
 * Refreshes the saved ranking of exercises by distinct users over the last 30 days.
 * Runs on a schedule (see crons.ts), so suggestion requests only read one saved row.
 */
export const refreshExercisePopularity = internalMutation({
  args: {},
  returns: v.null(),
  handler: async (ctx) => {
    const since = Date.now() - POPULAR_WINDOW_DAYS * DAY_MS;
    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_status_started_at", (q) => q.eq("status", "completed").gte("startedAt", since))
      .take(POPULAR_SESSION_LIMIT);
    const users = new Map<string, Set<string>>();
    for (const session of sessions) {
      const rows = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .take(100);
      for (const row of rows) {
        const key = String(row.exerciseId);
        const set = users.get(key) ?? new Set<string>();
        set.add(String(session.userId));
        users.set(key, set);
      }
    }
    const ranking = [...users]
      .map(([key, set]) => ({ exerciseId: key as Id<"exercises">, uniqueUsers: set.size }))
      .sort((a, b) => b.uniqueUsers - a.uniqueUsers)
      .slice(0, POPULAR_RANKING_LIMIT);

    const existing = await ctx.db
      .query("exercisePopularityCache")
      .withIndex("by_key", (q) => q.eq("key", POPULARITY_KEY))
      .unique();
    const row = { key: POPULARITY_KEY, ranking, updatedAt: Date.now() };
    if (existing) await ctx.db.replace(existing._id, row);
    else await ctx.db.insert("exercisePopularityCache", row);
    return null;
  },
});

/** The saved ranking as exercise id -> distinct users. Empty until the first refresh runs. */
async function savedPopularity(ctx: QueryCtx): Promise<Map<string, number>> {
  const cache = await ctx.db
    .query("exercisePopularityCache")
    .withIndex("by_key", (q) => q.eq("key", POPULARITY_KEY))
    .unique();
  return new Map((cache?.ranking ?? []).map((row) => [String(row.exerciseId), row.uniqueUsers]));
}

export const suggestions = query({
  args: {
    sessionId: v.optional(v.id("gymSessions")),
  },
  returns: v.object({
    windowDays: v.number(),
    sessionId: v.union(v.string(), v.null()),
    muscles: v.array(v.object({
      muscleId: v.string(),
      name: v.string(),
      categoryName: v.union(v.string(), v.null()),
      weekSets: v.number(),
      sessionSets: v.number(),
      exercises: v.array(v.object({
        exerciseId: v.string(),
        name: v.string(),
        exerciseType: v.string(),
        icon: v.union(v.string(), v.null()),
        activationPercent: v.number(),
        sessionCount: v.number(),
        lastPerformedAt: v.number(),
        lastSets: v.union(v.string(), v.null()),
      })),
    })),
  }),
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return { windowDays: WINDOW_DAYS, sessionId: null, muscles: [] };

    const now = Date.now();
    const windowStart = now - WINDOW_DAYS * DAY_MS;
    const historyStart = now - HISTORY_DAYS * DAY_MS;

    // The workout the user is in: the one passed in, else their live workout.
    let current: Doc<"gymSessions"> | null = null;
    if (args.sessionId) {
      const found = await ctx.db.get(args.sessionId);
      if (found && found.userId === userId) current = found;
    } else {
      current = await ctx.db
        .query("gymSessions")
        .withIndex("by_user_status_started_at", (q) => q.eq("userId", userId).eq("status", "active"))
        .order("desc")
        .first();
    }

    const completed = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "completed").gte("startedAt", historyStart).lte("startedAt", now),
      )
      .order("desc")
      .take(MAX_SESSIONS);

    const muscles = await ctx.db.query("muscleGroups").take(512);
    const categories = await ctx.db.query("muscleGroupCategories").take(256);
    const activations = await ctx.db.query("exerciseMuscleActivations").take(MAX_ACTIVATIONS);
    const categoryName = new Map(categories.map((category) => [String(category._id), category.name]));
    const muscleById = new Map(muscles.map((muscle) => [String(muscle._id), muscle]));

    const activationsByExercise = new Map<string, Array<{ muscleId: string; percent: number }>>();
    for (const activation of activations) {
      const key = String(activation.exerciseId);
      const list = activationsByExercise.get(key) ?? [];
      list.push({ muscleId: String(activation.muscleGroupId), percent: activation.activationPercent ?? 100 });
      activationsByExercise.set(key, list);
    }
    const directMuscles = (exerciseId: string) =>
      (activationsByExercise.get(exerciseId) ?? []).filter((item) => item.percent >= DIRECT_ACTIVATION_PERCENT);

    const weekSets = new Map<string, number>();
    const usage = new Map<string, Map<string, Usage>>();
    const exerciseIdsSeen = new Set<string>();

    // Completed history: newest first, so the first time an exercise shows up is its latest performance.
    for (const session of completed) {
      const rows = await countWorkout(ctx, session);
      for (const row of rows) {
        if (row.sets.length === 0) continue;
        exerciseIdsSeen.add(row.exerciseId);
        for (const muscle of directMuscles(row.exerciseId)) {
          if (session.startedAt >= windowStart) {
            weekSets.set(muscle.muscleId, (weekSets.get(muscle.muscleId) ?? 0) + row.sets.length);
          }
          const byExercise = usage.get(muscle.muscleId) ?? new Map<string, Usage>();
          const entry = byExercise.get(row.exerciseId) ?? { sessionIds: new Set<string>(), lastStartedAt: session.startedAt, lastSets: row.sets };
          entry.sessionIds.add(String(session._id));
          byExercise.set(row.exerciseId, entry);
          usage.set(muscle.muscleId, byExercise);
        }
      }
    }

    // The current workout counts toward this week's totals, but not toward history.
    const sessionSets = new Map<string, number>();
    const inWorkout = new Set<string>();
    if (current) {
      const rows = await countWorkout(ctx, current);
      for (const row of rows) {
        if (row.sets.length === 0) continue;
        inWorkout.add(row.exerciseId);
        for (const muscle of directMuscles(row.exerciseId)) {
          sessionSets.set(muscle.muscleId, (sessionSets.get(muscle.muscleId) ?? 0) + row.sets.length);
          weekSets.set(muscle.muscleId, (weekSets.get(muscle.muscleId) ?? 0) + row.sets.length);
        }
      }
    }

    // Muscles to suggest: under the weekly threshold. Muscles the user has trained come first.
    const exercisesByMuscle = new Map<string, string[]>();
    for (const [exerciseId, list] of activationsByExercise) {
      for (const item of list) {
        if (item.percent < DIRECT_ACTIVATION_PERCENT) continue;
        const bucket = exercisesByMuscle.get(item.muscleId) ?? [];
        bucket.push(exerciseId);
        exercisesByMuscle.set(item.muscleId, bucket);
      }
    }
    const candidates = [...muscleById.keys()]
      .filter((muscleId) => (weekSets.get(muscleId) ?? 0) < WEEKLY_DIRECT_SET_THRESHOLD)
      .filter((muscleId) => usage.has(muscleId) || (exercisesByMuscle.get(muscleId)?.length ?? 0) > 0)
      .sort((a, b) => {
        const personal = Number(usage.has(b)) - Number(usage.has(a));
        if (personal !== 0) return personal;
        const byWeek = (weekSets.get(a) ?? 0) - (weekSets.get(b) ?? 0);
        if (byWeek !== 0) return byWeek;
        return (muscleById.get(a)?.name ?? "").localeCompare(muscleById.get(b)?.name ?? "");
      })
      .slice(0, MAX_MUSCLES);

    const popular = await savedPopularity(ctx);

    const exerciseDocs = new Map<string, Doc<"exercises"> | null>();
    const docFor = async (id: string) => {
      if (!exerciseDocs.has(id)) exerciseDocs.set(id, await ctx.db.get(id as Id<"exercises">));
      return exerciseDocs.get(id) ?? null;
    };
    for (const id of exerciseIdsSeen) await docFor(id);

    const result = [];
    for (const muscleId of candidates) {
      const muscle = muscleById.get(muscleId)!;
      const byExercise = usage.get(muscleId) ?? new Map<string, Usage>();
      const exercises = [...byExercise.entries()]
        .filter(([exerciseId]) => !inWorkout.has(exerciseId))
        .filter(([exerciseId]) => exerciseDocs.get(exerciseId))
        .map(([exerciseId, entry]) => {
          const doc = exerciseDocs.get(exerciseId)!;
          const percent = directMuscles(exerciseId).find((item) => item.muscleId === muscleId)?.percent ?? 100;
          return {
            exerciseId,
            name: doc.name,
            exerciseType: doc.exerciseType,
            icon: doc.icon ?? null,
            activationPercent: percent,
            sessionCount: entry.sessionIds.size,
            lastPerformedAt: entry.lastStartedAt,
            lastSets: describeSets(entry.lastSets),
          };
        })
        .sort((a, b) => b.sessionCount - a.sessionCount || b.lastPerformedAt - a.lastPerformedAt)
        .slice(0, MAX_EXERCISES_PER_MUSCLE);

      // Not trained this muscle yet: suggest what most users do for it.
      if (exercises.length === 0) {
        const options = (exercisesByMuscle.get(muscleId) ?? [])
          .filter((exerciseId) => !inWorkout.has(exerciseId))
          .sort((a, b) => (popular.get(b) ?? 0) - (popular.get(a) ?? 0))
          .slice(0, MAX_EXERCISES_PER_MUSCLE);
        for (const exerciseId of options) {
          const doc = await docFor(exerciseId);
          if (!doc || doc.isArchived) continue;
          const percent = directMuscles(exerciseId).find((item) => item.muscleId === muscleId)?.percent ?? 100;
          exercises.push({
            exerciseId,
            name: doc.name,
            exerciseType: doc.exerciseType,
            icon: doc.icon ?? null,
            activationPercent: percent,
            sessionCount: popular.get(exerciseId) ?? 0,
            lastPerformedAt: 0,
            lastSets: null,
          });
        }
      }
      if (exercises.length === 0) continue;
      result.push({
        muscleId,
        name: muscle.name,
        categoryName: muscle.categoryId ? categoryName.get(String(muscle.categoryId)) ?? null : null,
        weekSets: weekSets.get(muscleId) ?? 0,
        sessionSets: sessionSets.get(muscleId) ?? 0,
        exercises,
      });
    }

    return { windowDays: WINDOW_DAYS, sessionId: current ? String(current._id) : null, muscles: result };
  },
});

const FRIEND_LIMIT = 30;
const FRIEND_ACTIVE_HOURS = 12;
const NEXT_DEFAULT_LIMIT = 4;
const NEXT_MAX_LIMIT = 8;

/**
 * Exercises in followed people's live workouts. Leaves out anyone blocked
 * in either direction and anyone whose training is private.
 */
async function followedExercises(ctx: QueryCtx, userId: Id<"users">, now: number): Promise<FriendExercise[]> {
  const follows = await ctx.db
    .query("userFriends")
    .withIndex("by_user", (q) => q.eq("userId", userId))
    .take(FRIEND_LIMIT);
  if (follows.length === 0) return [];
  const [blocked, blockedBy] = await Promise.all([
    ctx.db.query("userBlocks").withIndex("by_user", (q) => q.eq("userId", userId)).take(500),
    ctx.db.query("userBlocks").withIndex("by_blocked", (q) => q.eq("blockedUserId", userId)).take(500),
  ]);
  const hidden = new Set([
    ...blocked.map((block) => String(block.blockedUserId)),
    ...blockedBy.map((block) => String(block.userId)),
  ]);
  const candidates = follows
    .map((follow) => follow.friendUserId)
    .filter((friendId) => friendId !== userId && !hidden.has(String(friendId)));
  const visible = await visibleTrainingUserIds(ctx, userId, candidates);

  const result: FriendExercise[] = [];
  for (const friendId of candidates) {
    if (!visible.has(String(friendId))) continue;
    const friend = await ctx.db.get(friendId);
    if (!friend) continue;
    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", friendId).eq("status", "active").gte("startedAt", now - FRIEND_ACTIVE_HOURS * 60 * 60 * 1000).lte("startedAt", now),
      )
      .order("desc")
      .take(1);
    for (const session of sessions) {
      const rows = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .take(30);
      for (const row of rows) {
        // The name only; an email address is never used as a display name here.
        result.push({ exerciseId: String(row.exerciseId), personName: friend.name?.trim() || "Member", performedAt: session.startedAt });
      }
    }
  }
  return result;
}

/**
 * What to do next: before the first exercise, or after the one just finished.
 * Picks come from the person's habits, this week's gaps, and what others do,
 * in that order. The rules are in `nextExerciseRanking.ts` and
 * `docs/next-exercise-suggestions.md`.
 *
 * The client says which exercises are in the workout, because a workout
 * logged offline may not have reached the server yet.
 */
export const nextExercise = query({
  args: {
    sessionId: v.optional(v.id("gymSessions")),
    workoutExerciseIds: v.optional(v.array(v.string())),
    afterExerciseId: v.optional(v.string()),
    excludeExerciseIds: v.optional(v.array(v.string())),
    utcOffsetMinutes: v.optional(v.number()),
    limit: v.optional(v.number()),
  },
  returns: v.object({
    anchorExerciseId: v.union(v.string(), v.null()),
    anchorUsualSets: v.number(),
    usualExerciseCount: v.union(v.number(), v.null()),
    items: v.array(v.object({
      exerciseId: v.string(),
      name: v.string(),
      exerciseType: v.string(),
      icon: v.union(v.string(), v.null()),
      source: v.union(v.literal("habit"), v.literal("gap"), v.literal("others")),
      isLive: v.boolean(),
      /** Habit: the exercise this one usually follows; null for the usual opener. */
      afterExerciseId: v.union(v.string(), v.null()),
      afterExerciseName: v.union(v.string(), v.null()),
      /** Habit: true when the opener is the usual one for this weekday. */
      weekday: v.boolean(),
      /** Gap: the muscle that is behind, and its direct sets this week against the target. */
      muscleName: v.union(v.string(), v.null()),
      weekSets: v.union(v.number(), v.null()),
      targetSets: v.union(v.number(), v.null()),
      /** Others: a followed person currently training, and their workout's start. */
      personName: v.union(v.string(), v.null()),
      performedAt: v.union(v.number(), v.null()),
      athletes: v.union(v.number(), v.null()),
      /** The person's own last sets of this exercise, like "3×10@135lb". */
      lastSets: v.union(v.string(), v.null()),
    })),
  }),
  handler: async (ctx, args) => {
    const empty = { anchorExerciseId: null, anchorUsualSets: 3, usualExerciseCount: null, items: [] };
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return empty;

    const now = Date.now();
    let current: Doc<"gymSessions"> | null = null;
    if (args.sessionId) {
      const found = await ctx.db.get(args.sessionId);
      // Someone else's workout is never read.
      if (found && found.userId === userId && found.status === "active") current = found;
    }

    const completed = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "completed").gte("startedAt", now - HISTORY_DAYS * DAY_MS).lte("startedAt", now),
      )
      .order("desc")
      .take(MAX_SESSIONS);
    const history: HistoryWorkout[] = [];
    const lastSets = new Map<string, any[]>();
    for (const session of completed) {
      const rows = (await countWorkout(ctx, session)).filter((row) => row.sets.length > 0);
      for (const row of rows) {
        if (!lastSets.has(row.exerciseId)) lastSets.set(row.exerciseId, row.sets);
      }
      history.push({
        startedAt: session.startedAt,
        exercises: rows.map((row) => ({ exerciseId: row.exerciseId, sets: row.sets.length })),
      });
    }

    const currentRows = current ? await countWorkout(ctx, current) : [];
    const workoutSets = new Map(currentRows.map((row) => [row.exerciseId, row.sets.length]));
    const workoutExerciseIds = (args.workoutExerciseIds ?? currentRows.map((row) => row.exerciseId)).slice(0, 100);

    const muscleRows = await ctx.db.query("muscleGroups").take(512);
    const activationRows = await ctx.db.query("exerciseMuscleActivations").take(MAX_ACTIVATIONS);
    const muscles = new Map(muscleRows.map((muscle) => [
      String(muscle._id),
      { name: muscle.name, categoryId: muscle.categoryId ? String(muscle.categoryId) : null },
    ]));
    const activations = new Map<string, Array<{ muscleId: string; percent: number }>>();
    for (const activation of activationRows) {
      const key = String(activation.exerciseId);
      const list = activations.get(key) ?? [];
      list.push({ muscleId: String(activation.muscleGroupId), percent: activation.activationPercent ?? 100 });
      activations.set(key, list);
    }

    const friends = current ? await followedExercises(ctx, userId, now) : [];

    // Personal history plus followed people's live workouts; no popularity filler.
    const candidateIds = new Set<string>([
      ...history.flatMap((workout) => workout.exercises.map((row) => row.exerciseId)),
      ...friends.map((friend) => friend.exerciseId),
      ...workoutExerciseIds,
    ]);
    const docs = new Map<string, Doc<"exercises">>();
    for (const id of candidateIds) {
      const normalized = ctx.db.normalizeId("exercises", id);
      const doc = normalized ? await ctx.db.get(normalized) : null;
      if (doc) docs.set(id, doc);
    }
    const usable = new Set([...docs].filter(([, doc]) => !doc.isArchived).map(([id]) => id));

    const ranked = rankNextExercises({
      now,
      history,
      workoutExerciseIds,
      workoutSets,
      afterExerciseId: args.afterExerciseId ?? null,
      excluded: new Set((args.excludeExerciseIds ?? []).slice(0, 200)),
      usable,
      activations,
      muscles,
      hasActiveSession: current !== null,
      friends,
      utcOffsetMinutes: args.utcOffsetMinutes === undefined ? null : Math.max(-840, Math.min(840, args.utcOffsetMinutes)),
      limit: Math.max(1, Math.min(args.limit ?? NEXT_DEFAULT_LIMIT, NEXT_MAX_LIMIT)),
    });

    return {
      anchorExerciseId: ranked.anchorExerciseId,
      anchorUsualSets: ranked.anchorUsualSets,
      usualExerciseCount: ranked.usualExerciseCount,
      items: ranked.picks.map((pick) => {
        const doc = docs.get(pick.exerciseId)!;
        const after = pick.source === "habit" ? pick.afterExerciseId : null;
        const sets = lastSets.get(pick.exerciseId);
        return {
          exerciseId: pick.exerciseId,
          name: doc.name,
          exerciseType: doc.exerciseType,
          icon: doc.icon ?? null,
          source: pick.source,
          isLive: pick.source === "others",
          afterExerciseId: after,
          afterExerciseName: after ? docs.get(after)?.name ?? null : null,
          weekday: pick.source === "habit" ? pick.weekday : false,
          muscleName: pick.source === "gap" ? muscles.get(pick.muscleId)?.name ?? null : null,
          weekSets: pick.source === "gap" ? pick.weekSets : null,
          targetSets: pick.source === "gap" ? pick.targetSets : null,
          personName: pick.source === "others" ? pick.personName : null,
          performedAt: pick.source === "others" ? pick.performedAt : null,
          athletes: pick.source === "others" ? pick.athletes : null,
          lastSets: sets ? describeSets(sets) : null,
        };
      }),
    };
  },
});
