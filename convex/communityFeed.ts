import { getAuthUserId } from "@convex-dev/auth/server";
import { paginationOptsValidator, paginationResultValidator } from "convex/server";
import { v } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { hasMeaningfulSetMetrics, resolveUserSummary, usersAreHiddenFromEachOther } from "./home";
import { canViewProfileTraining } from "./profilePrivacy";
import { workoutReaction, workoutReactionCounts, type WorkoutReaction } from "./workoutReactionSchema";

const record = v.object({
  exerciseName: v.string(),
  weightLb: v.number(),
  reps: v.number(),
  kind: v.union(v.literal("weight"), v.literal("reps")),
});

const post = v.object({
  id: v.id("gymSessions"),
  userId: v.id("users"),
  userName: v.string(),
  userImageUrl: v.union(v.string(), v.null()),
  title: v.union(v.string(), v.null()),
  startedAt: v.number(),
  durationMinutes: v.union(v.number(), v.null()),
  setsCount: v.number(),
  exercisesCount: v.number(),
  exerciseNames: v.array(v.string()),
  records: v.array(record),
  recentRecords: v.boolean(),
  counts: workoutReactionCounts,
  myReaction: v.union(workoutReaction, v.null()),
  canReact: v.boolean(),
});

const emptyCounts = { like: 0, strong: 0, fire: 0 };

type Lift = { weightLb: number; reps: number };
type Lifts = Map<Id<"exercises">, Lift[]>;

function liftsByExercise(rows: Doc<"sessionExercises">[], sets: Doc<"exerciseSets">[]): Lifts {
  const exerciseIds = new Map(rows.map((row) => [row._id, row.exerciseId]));
  const lifts: Lifts = new Map();
  for (const set of sets) {
    const id = exerciseIds.get(set.sessionExerciseId);
    const metrics = set.metrics;
    if (!id || metrics?.kind !== "strength" ||
        !Number.isFinite(metrics.weightLb) || metrics.weightLb <= 0 ||
        !Number.isFinite(metrics.reps) || Math.round(metrics.reps) <= 0) continue;
    const performances = lifts.get(id) ?? [];
    performances.push({ weightLb: metrics.weightLb, reps: Math.round(metrics.reps) });
    lifts.set(id, performances);
  }
  return lifts;
}

// Match Fast Gym's strength PR comparison, including heavier and interpolated rep benchmarks.
function findRecords(current: Lift[], history: Lift[]) {
  const bestByWeight = new Map<number, number>();
  for (const { weightLb, reps } of history) {
    const key = [...bestByWeight.keys()].find((weight) => Math.abs(weight - weightLb) < 0.001) ?? weightLb;
    bestByWeight.set(key, Math.max(reps, bestByWeight.get(key) ?? 0));
  }
  const weights = [...bestByWeight].sort(([a], [b]) => a - b);
  const best = weights.at(-1);
  if (!best) return [];
  const ordered = current.slice().sort((a, b) => b.weightLb - a.weightLb || b.reps - a.reps);
  const heaviest = ordered[0];
  if (heaviest.weightLb > best[0]) return [{ ...heaviest, kind: "weight" as const }];

  const repRecord = ordered.find(({ weightLb, reps }) => {
    const lighter = weights.findLast(([weight]) => weight < weightLb - 0.001);
    const heavier = weights.find(([weight]) => weight > weightLb + 0.001);
    const comparable = weights.filter(([weight]) => weight >= weightLb - 0.001).map(([, count]) => count);
    if (lighter && heavier) {
      const progress = (weightLb - lighter[0]) / (heavier[0] - lighter[0]);
      comparable.push(Math.max(1, Math.round(lighter[1] + progress * (heavier[1] - lighter[1]))));
    }
    return comparable.length > 0 && reps > Math.max(...comparable);
  });
  return repRecord ? [{ ...repRecord, kind: "reps" as const }] : [];
}

async function workoutRows(ctx: QueryCtx, sessionId: Id<"gymSessions">, exerciseLimit: number, setLimit: number) {
  const [rows, sets] = await Promise.all([
    ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).take(exerciseLimit + 1),
    ctx.db.query("exerciseSets").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).take(setLimit + 1),
  ]);
  return { rows, sets, truncated: rows.length > exerciseLimit || sets.length > setLimit };
}

type WorkoutRows = Awaited<ReturnType<typeof workoutRows>>;

async function personalRecords(
  ctx: QueryCtx, session: Doc<"gymSessions">, current: Lifts, names: Map<Id<"exercises">, string>,
  loadHistory: (id: Id<"gymSessions">) => Promise<WorkoutRows>,
) {
  if (!current.size) return { records: [], recentRecords: false };
  const historyLimit = 24;
  const earlier = await ctx.db.query("gymSessions").withIndex("by_user_status_started_at", (q) =>
    q.eq("userId", session.userId).eq("status", "completed").lt("startedAt", session.startedAt),
  ).order("desc").take(historyLimit + 1);
  const history = await Promise.all(earlier.slice(0, historyLimit).map((row) => loadHistory(row._id)));
  // A partial workout could hide a stronger set and mislabel the achievement.
  if (history.some((workout) => workout.truncated)) return { records: [], recentRecords: true };
  const benchmarks: Lifts = new Map();
  for (const workout of history) {
    for (const [id, lifts] of liftsByExercise(workout.rows, workout.sets)) {
      if (!current.has(id)) continue;
      const previous = benchmarks.get(id) ?? [];
      previous.push(...lifts);
      benchmarks.set(id, previous);
    }
  }
  const records = [...current].flatMap(([id, lifts]) => {
    const exerciseName = names.get(id);
    return exerciseName ? findRecords(lifts, benchmarks.get(id) ?? []).map((lift) => ({ exerciseName, ...lift })) : [];
  });
  return { records, recentRecords: earlier.length > historyLimit };
}

function reactionFor(ctx: QueryCtx, sessionId: Id<"gymSessions">, userId: Id<"users">) {
  return ctx.db.query("workoutReactions").withIndex("by_session_and_user", (q) => q.eq("sessionId", sessionId).eq("userId", userId)).unique();
}

async function isVisible(ctx: QueryCtx, viewerId: Id<"users">, ownerId: Id<"users">) {
  // Private workouts are absent even in the owner's feed, so it reflects what is shared.
  return await canViewProfileTraining(ctx, null, ownerId) &&
    (viewerId === ownerId || !(await usersAreHiddenFromEachOther(ctx, viewerId, ownerId)));
}

export const list = query({
  args: { paginationOpts: paginationOptsValidator },
  returns: paginationResultValidator(post),
  handler: async (ctx, { paginationOpts }) => {
    const viewer = await getAuthUserId(ctx);
    if (!viewer || !await ctx.db.get(viewer)) return { page: [], isDone: true, continueCursor: "" };
    const result = await ctx.db.query("gymSessions").withIndex("by_status_started_at", (q) => q.eq("status", "completed"))
      .order("desc").paginate({ ...paginationOpts, numItems: Math.max(1, Math.min(6, Math.floor(paginationOpts.numItems))), maximumRowsRead: 6 });
    const owners = new Map([...new Set(result.page.map((session) => session.userId))].map((id) =>
      [id, isVisible(ctx, viewer, id)] as const));
    const visible = (await Promise.all(result.page.map(async (session) =>
      await owners.get(session.userId) && await ctx.db.get(session.userId) ? session : null)))
      .filter((session) => session !== null);
    const currentWorkouts = new Map(visible.map((session) => [session._id, workoutRows(ctx, session._id, 40, 160)]));
    const historyWorkouts = new Map<Id<"gymSessions">, Promise<WorkoutRows>>();
    function loadHistory(id: Id<"gymSessions">) {
      let history = historyWorkouts.get(id);
      if (!history) {
        const current = currentWorkouts.get(id);
        history = current
          ? current.then(({ rows, sets }) => ({ rows, sets, truncated: rows.length > 20 || sets.length > 60 }))
          : workoutRows(ctx, id, 20, 60);
        historyWorkouts.set(id, history);
      }
      return history;
    }
    const page = await Promise.all(visible.map(async (session) => {
      const [author, workout, reaction] = await Promise.all([
        resolveUserSummary(ctx, session.userId),
        currentWorkouts.get(session._id)!,
        reactionFor(ctx, session._id, viewer),
      ]);
      const ids = [...new Set(workout.rows.map((row) => row.exerciseId))];
      const exercises = await Promise.all(ids.map((id) => ctx.db.get(id)));
      const names = new Map(exercises.flatMap((exercise) => exercise ? [[exercise._id, exercise.name] as const] : []));
      const duration = session.totalDurationMinutes ?? (session.endedAt === undefined ? null : (session.endedAt - session.startedAt) / 60000);
      const records = !workout.truncated
        ? await personalRecords(ctx, session, liftsByExercise(workout.rows, workout.sets), names, loadHistory)
        : { records: [], recentRecords: true };
      return {
        id: session._id, userId: session.userId,
        userName: author.userName === author.userEmail ? "Member" : author.userName,
        userImageUrl: author.userImageUrl,
        title: session.title?.trim() || null,
        startedAt: session.startedAt,
        durationMinutes: duration !== null && Number.isFinite(duration) && duration > 0 ? Math.max(1, Math.round(duration)) : null,
        setsCount: session.totalSets ?? workout.sets.filter((set) => hasMeaningfulSetMetrics(set.metrics)).length,
        exercisesCount: workout.rows.length,
        exerciseNames: [...names.values()].slice(0, 5),
        ...records,
        counts: session.reactionCounts ?? emptyCounts,
        myReaction: reaction?.reaction ?? null,
        canReact: viewer !== session.userId,
      };
    }));
    return { ...result, page };
  },
});

async function changeCounts(ctx: MutationCtx, session: Doc<"gymSessions">, previous?: WorkoutReaction, next?: WorkoutReaction) {
  const counts = { ...(session.reactionCounts ?? emptyCounts) };
  if (previous) counts[previous] = Math.max(0, counts[previous] - 1);
  if (next) counts[next] += 1;
  await ctx.db.patch(session._id, { reactionCounts: counts });
  return counts;
}

export const setReaction = mutation({
  args: { sessionId: v.id("gymSessions"), reaction: v.optional(workoutReaction) },
  returns: v.object({ counts: workoutReactionCounts, myReaction: v.union(workoutReaction, v.null()) }),
  handler: async (ctx, { sessionId, reaction }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId || !await ctx.db.get(userId)) throw new Error("Sign in to react");
    const session = await ctx.db.get(sessionId);
    if (!session || session.status !== "completed" || session.userId === userId ||
        !await isVisible(ctx, userId, session.userId) || !await ctx.db.get(session.userId)) {
      throw new Error("Workout unavailable");
    }

    const existing = await reactionFor(ctx, sessionId, userId);
    if (existing?.reaction === reaction) {
      return { counts: session.reactionCounts ?? emptyCounts, myReaction: reaction ?? null };
    }
    if (existing && reaction) await ctx.db.patch(existing._id, { reaction });
    else if (existing) await ctx.db.delete(existing._id);
    else if (reaction) await ctx.db.insert("workoutReactions", { sessionId, userId, ownerId: session.userId, reaction });
    const counts = await changeCounts(ctx, session, existing?.reaction, reaction);
    return { counts, myReaction: reaction ?? null };
  },
});

export const purgeReactions = internalMutation({
  args: { target: v.union(v.object({ sessionId: v.id("gymSessions") }), v.object({ userId: v.id("users") })) },
  returns: v.null(),
  handler: async (ctx, { target }) => {
    const batchSize = 100;
    let rows: Doc<"workoutReactions">[];
    if ("sessionId" in target) {
      rows = await ctx.db.query("workoutReactions").withIndex("by_session_and_user", (q) =>
        q.eq("sessionId", target.sessionId)).take(batchSize);
    } else {
      rows = await ctx.db.query("workoutReactions").withIndex("by_user", (q) => q.eq("userId", target.userId)).take(batchSize);
      if (rows.length < batchSize) {
        const received = await ctx.db.query("workoutReactions").withIndex("by_owner", (q) =>
          q.eq("ownerId", target.userId)).take(batchSize - rows.length);
        rows.push(...received);
      }
    }
    for (const row of rows) {
      const session = await ctx.db.get(row.sessionId);
      if (session) await changeCounts(ctx, session, row.reaction);
      await ctx.db.delete(row._id);
    }
    if (rows.length === batchSize) await ctx.scheduler.runAfter(0, internal.communityFeed.purgeReactions, { target });
    return null;
  },
});
