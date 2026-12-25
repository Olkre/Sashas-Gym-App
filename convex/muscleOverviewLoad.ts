import type { Doc, Id } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";
import {
  MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT,
  buildMuscleOverview,
  clampDirectSetThreshold,
  clampMuscleOverviewDays,
  isCountableSetMetrics,
  muscleIdsWithPositiveActivation,
  type MuscleOverviewResult,
} from "./muscleOverview";

const OVERVIEW_DAY_MS = 24 * 60 * 60 * 1000;

export type LoadedMuscleOverview = {
  overview: MuscleOverviewResult<Id<"muscleGroups">, Id<"muscleGroupCategories">, Id<"exercises">>;
  /** Newest contributing session, so a client can show training staleness. */
  updatedAt: number | null;
};

/**
 * Per-muscle rolling window shared by the MCP catalog and GET /dashboard/gym.
 * `now` is supplied by the caller so the gym query stays deterministic.
 */
export async function loadMuscleOverviewForUser(
  ctx: QueryCtx,
  args: {
    userId: Id<"users">;
    now: number;
    days?: number;
    directSetThresholdPercent?: number;
    includeUnfinishedSession?: boolean;
  },
): Promise<LoadedMuscleOverview> {
  const now = args.now;
  const days = clampMuscleOverviewDays(args.days);
  const since = now - days * OVERVIEW_DAY_MS;
  const includeUnfinishedSession = args.includeUnfinishedSession === true;

  const [categories, goals, muscles, activations] = await Promise.all([
    ctx.db.query("muscleGroupCategories").withIndex("by_order").collect(),
    ctx.db
      .query("userGoals")
      .withIndex("by_user_active", (q) => q.eq("userId", args.userId).eq("isActive", true))
      .collect(),
    ctx.db.query("muscleGroups").collect(),
    ctx.db.query("exerciseMuscleActivations").collect(),
  ]);

  const activationsByExercise = new Map<string, Doc<"exerciseMuscleActivations">[]>();
  for (const activation of activations) {
    const key = String(activation.exerciseId);
    const rows = activationsByExercise.get(key) ?? [];
    rows.push(activation);
    activationsByExercise.set(key, rows);
  }

  const libraryIds = new Set(muscles.map((muscle) => String(muscle._id)));
  const eligible = new Set<string>();
  for (const muscleId of muscleIdsWithPositiveActivation(
    activations.map((activation) => ({
      muscleGroupId: activation.muscleGroupId,
      activationPercent: activation.activationPercent ?? null,
    })),
  )) {
    const key = String(muscleId);
    if (libraryIds.has(key)) eligible.add(key);
  }

  const windowSessions = await ctx.db
    .query("gymSessions")
    .withIndex("by_user_status_started_at", (q) =>
      q.eq("userId", args.userId).eq("status", "completed").gte("startedAt", since),
    )
    .collect();
  const activeSession = includeUnfinishedSession
    ? await ctx.db
        .query("gymSessions")
        .withIndex("by_user_status_started_at", (q) => q.eq("userId", args.userId).eq("status", "active"))
        .order("desc")
        .first()
    : null;

  const covered = new Set<string>();
  const work = [];
  let updatedAt: number | null = null;
  const noteSession = (session: Doc<"gymSessions">) => {
    const stamp = typeof session.updatedAt === "number" ? session.updatedAt : session.startedAt;
    if (updatedAt === null || stamp > updatedAt) updatedAt = stamp;
  };
  for (const session of activeSession ? [...windowSessions, activeSession] : windowSessions) {
    const rows = await countableExerciseWork(ctx, session, true);
    noteSession(session);
    for (const row of rows) {
      work.push(row);
      // Sessions before the window can be older than a completed session the
      // lookback still needs to see, so they must not end that search.
      if (session.startedAt >= since) {
        markTrainedMuscles(covered, activationsByExercise, row.exerciseId, row.meaningfulSets);
      }
    }
  }

  if (hasUntrainedMuscle(eligible, covered)) {
    const olderSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", args.userId).eq("status", "completed").lt("startedAt", since),
      )
      .order("desc")
      .take(MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT);
    for (const session of olderSessions) {
      if (!hasUntrainedMuscle(eligible, covered)) break;
      const rows = await countableExerciseWork(ctx, session, false);
      noteSession(session);
      for (const row of rows) {
        work.push(row);
        markTrainedMuscles(covered, activationsByExercise, row.exerciseId, row.meaningfulSets);
      }
    }
  }

  const overview = buildMuscleOverview({
    now,
    days,
    directSetThresholdPercent: clampDirectSetThreshold(args.directSetThresholdPercent),
    includeUnfinishedSession,
    unfinishedSessionIncluded: activeSession !== null,
    muscles: muscles.map((muscle) => ({
      id: muscle._id,
      name: muscle.name,
      categoryId: muscle.categoryId ?? null,
    })),
    categories: categories.map((category) => ({
      id: category._id,
      name: category.name,
      order: category.order,
      goalSetsPerWeek: category.goalSetsPerWeek,
    })),
    goals: goals.flatMap((goal) =>
      goal.categoryId
        ? [
            {
              categoryId: goal.categoryId,
              targetValue: goal.targetValue,
              updatedAt: goal.updatedAt,
              isActive: goal.isActive,
              goalType: goal.goalType,
            },
          ]
        : [],
    ),
    activations: activations.map((activation) => ({
      exerciseId: activation.exerciseId,
      muscleGroupId: activation.muscleGroupId,
      activationPercent: activation.activationPercent ?? null,
    })),
    work,
  });

  return { overview, updatedAt };
}

async function countableExerciseWork(ctx: QueryCtx, session: Doc<"gymSessions">, inWindow: boolean) {
  const [sessionExercises, sets] = await Promise.all([
    ctx.db.query("sessionExercises").withIndex("by_session", (q) => q.eq("sessionId", session._id)).collect(),
    ctx.db.query("exerciseSets").withIndex("by_session", (q) => q.eq("sessionId", session._id)).collect(),
  ]);
  const countableBySessionExercise = new Map<string, number>();
  for (const set of sets) {
    if (!isCountableSetMetrics(set.metrics)) continue;
    const key = String(set.sessionExerciseId);
    countableBySessionExercise.set(key, (countableBySessionExercise.get(key) ?? 0) + 1);
  }
  const byExercise = new Map<string, { exerciseId: Id<"exercises">; meaningfulSets: number }>();
  for (const row of sessionExercises) {
    const count = countableBySessionExercise.get(String(row._id)) ?? 0;
    if (count === 0) continue;
    const key = String(row.exerciseId);
    const existing = byExercise.get(key);
    if (existing) {
      existing.meaningfulSets += count;
    } else {
      byExercise.set(key, { exerciseId: row.exerciseId, meaningfulSets: count });
    }
  }
  const work: Array<{
    exerciseId: Id<"exercises">;
    exerciseName: string;
    meaningfulSets: number;
    startedAt: number;
    inWindow: boolean;
  }> = [];
  for (const entry of byExercise.values()) {
    let exerciseName = "";
    if (inWindow) {
      const exercise = await ctx.db.get(entry.exerciseId);
      exerciseName = exercise?.name ?? "Exercise";
    }
    work.push({
      exerciseId: entry.exerciseId,
      exerciseName,
      meaningfulSets: entry.meaningfulSets,
      startedAt: session.startedAt,
      inWindow,
    });
  }
  return work;
}

function markTrainedMuscles(
  covered: Set<string>,
  activationsByExercise: Map<string, Doc<"exerciseMuscleActivations">[]>,
  exerciseId: Id<"exercises">,
  meaningfulSets: number,
) {
  if (meaningfulSets <= 0) return;
  for (const activation of activationsByExercise.get(String(exerciseId)) ?? []) {
    if ((activation.activationPercent ?? 100) > 0) covered.add(String(activation.muscleGroupId));
  }
}

function hasUntrainedMuscle(eligible: Set<string>, covered: Set<string>): boolean {
  for (const id of eligible) {
    if (!covered.has(id)) return true;
  }
  return false;
}
