import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";
import { paginationOptsValidator, paginationResultValidator } from "convex/server";
import type { Doc } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";
import { internalMutation, mutation, query } from "./_generated/server";
import { buildMuscleOverview, clampDirectSetThreshold } from "./muscleOverview";
import { cleanPlanExercise, identifyPlanExercises, plannedExerciseValidator, plannedSetValidator, type PlanExercise } from "./planRevision";
import { validateWorkoutPlan } from "./workoutToolValidators";

export const plannedWorkoutValidator = v.object({
  id: v.id("plannedWorkouts"),
  title: v.string(),
  plannedBy: v.string(),
  userQuestion: v.string(),
  scheduledFor: v.union(v.string(), v.null()),
  comments: v.union(v.string(), v.null()),
  exercises: v.array(plannedExerciseValidator),
  createdAt: v.number(),
});

const planDetailValidator = v.object({
  ...plannedWorkoutValidator.fields,
  tracks: v.array(v.union(v.null(), v.object({
    id: v.id("exercises"), name: v.string(), exerciseType: v.string(),
  }))),
  coverage: v.array(v.object({ muscleId: v.id("muscleGroups"), name: v.string(), directSets: v.number() })),
  workingSets: v.number(),
  prescribedSets: v.number(),
  warmupSets: v.number(),
  timedTargets: v.number(),
  directSetThresholdPercent: v.number(),
  editVersion: v.number(),
});

const catalogReadLimit = 4000;
const nameKey = (name: string) => name.trim().toLowerCase();
const shortNameKey = (name: string) => nameKey(name.replace(/\s*\([^)]*\)\s*$/, ""))
  .normalize("NFD").replace(/\p{M}/gu, "").replace(/\s+/g, " ");

async function resolvePlanExercises(ctx: QueryCtx, exercises: Doc<"plannedWorkouts">["exercises"]) {
  const catalog = exercises.some((exercise) => !exercise.exerciseId)
    ? await ctx.db.query("exercises").withIndex("by_name").take(catalogReadLimit + 1) : [];
  const active = catalog.filter((exercise) => !exercise.isArchived);
  return Promise.all(exercises.map(async ({ exerciseName, exerciseId }) => {
    if (exerciseId) {
      const exercise = await ctx.db.get(exerciseId);
      return exercise && !exercise.isArchived ? exercise : null;
    }
    if (catalog.length > catalogReadLimit) {
      // A truncated catalog can't establish uniqueness for a shortened name.
      const matches = await ctx.db.query("exercises")
        .withIndex("by_name", (q) => q.eq("name", exerciseName.trim())).take(20);
      const available = matches.filter((match) => !match.isArchived);
      return matches.length < 20 && available.length === 1 ? available[0] : null;
    }
    const exact = active.filter((exercise) => nameKey(exercise.name) === nameKey(exerciseName));
    if (exact.length) return exact.length === 1 ? exact[0] : null;
    const short = shortNameKey(exerciseName);
    const matches = short ? active.filter((exercise) => shortNameKey(exercise.name) === short) : [];
    return matches.length === 1 ? matches[0] : null;
  }));
}

async function describePlan(ctx: QueryCtx, plan: Doc<"plannedWorkouts">) {
  const matches = await resolvePlanExercises(ctx, plan.exercises);
  let workingSets = 0;
  let prescribedSets = 0;
  let warmupSets = 0;
  let timedTargets = 0;
  const work = plan.exercises.flatMap((exercise, index) => {
    const match = matches[index];
    const working = exercise.sets.filter((set) => set.reps !== undefined && set.role === "working").length;
    const prescribed = exercise.sets.filter((set) => set.reps !== undefined && set.role === undefined).length;
    workingSets += working;
    prescribedSets += prescribed;
    warmupSets += exercise.sets.filter((set) => set.role === "warmup").length;
    timedTargets += exercise.sets.filter((set) => set.reps === undefined && set.role !== "warmup").length;
    const strength = working + prescribed;
    return match && strength ? [{
      exerciseId: match._id, exerciseName: match.name, meaningfulSets: strength, startedAt: 0, inWindow: true,
    }] : [];
  });
  const activations = (await Promise.all([...new Set(work.map((row) => row.exerciseId))].map((id) =>
    ctx.db.query("exerciseMuscleActivations").withIndex("by_exercise", (q) => q.eq("exerciseId", id)).collect(),
  ))).flat();
  const muscles = await Promise.all([...new Set(activations.map((row) => row.muscleGroupId))].map((id) => ctx.db.get(id)));
  const overview = buildMuscleOverview({
    now: 0, days: 7, directSetThresholdPercent: clampDirectSetThreshold(undefined),
    includeUnfinishedSession: false, unfinishedSessionIncluded: false, work,
    categories: [], goals: [], muscles: muscles.flatMap((muscle) => muscle ? [{
      id: muscle._id, name: muscle.name, categoryId: null,
    }] : []),
    activations: activations.map((row) => ({
      exerciseId: row.exerciseId, muscleGroupId: row.muscleGroupId, activationPercent: row.activationPercent ?? null,
    })),
  });
  return {
    tracks: matches.map((match) => match ? { id: match._id, name: match.name, exerciseType: match.exerciseType } : null),
    coverage: overview.muscles.filter((muscle) => muscle.directSets > 0)
      .map(({ id, name, directSets }) => ({ muscleId: id, name, directSets }))
      .sort((a, b) => b.directSets - a.directSets || a.name.localeCompare(b.name)),
    workingSets, prescribedSets, warmupSets, timedTargets, directSetThresholdPercent: overview.directSetThresholdPercent,
  };
}

function plannedWorkoutForLink(plan: Doc<"plannedWorkouts">) {
  return {
    id: plan._id,
    title: plan.title,
    plannedBy: plan.plannedBy ?? "AI agent",
    userQuestion: plan.userQuestion ?? "Plan a workout",
    scheduledFor: plan.scheduledFor ?? null,
    comments: plan.comments ?? null,
    exercises: plan.exercises,
    createdAt: plan.createdAt,
  };
}

/** The newest workout plan waiting to be shown in the coach chat. */
export const latestForChat = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;
    const plan = await ctx.db.query("plannedWorkouts")
      .withIndex("by_user_deletion_library_created", (q) => q.eq("userId", userId).eq("deletionToken", undefined).eq("createdInLibrary", undefined))
      .order("desc")
      .first();
    if (!plan || plan.sourceConversationId) return null;
    return {
      id: plan._id,
      title: plan.title,
      plannedBy: plan.plannedBy ?? "AI agent",
      userQuestion: plan.userQuestion ?? "Plan a workout",
      scheduledFor: plan.scheduledFor,
      comments: plan.comments,
      exercises: plan.exercises,
      createdAt: plan.createdAt,
    };
  },
});

/** Library detail for an owned workout, including links opened by older clients. */
export const getForLink = query({
  args: { plannedWorkoutId: v.id("plannedWorkouts") },
  returns: v.union(planDetailValidator, v.null()),
  handler: async (ctx, { plannedWorkoutId }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;
    const plan = await ctx.db.get(plannedWorkoutId);
    if (!plan || plan.userId !== userId || plan.deletionToken !== undefined) return null;
    return {
      ...plannedWorkoutForLink(plan),
      exercises: identifyPlanExercises(plan.exercises, `v${plan.editVersion ?? 0}`),
      editVersion: plan.editVersion ?? 0,
      ...await describePlan(ctx, plan),
    };
  },
});

/** Owned plan summaries for the web library; never includes another user's plans. */
export const listMine = query({
  args: { paginationOpts: paginationOptsValidator },
  returns: paginationResultValidator(v.object({
    id: v.id("plannedWorkouts"),
    title: v.string(),
    scheduledFor: v.union(v.string(), v.null()),
    createdAt: v.number(),
    exerciseCount: v.number(),
    targetCount: v.number(),
    // The same plan preview as `upcomingForHome`, so iOS can draw each plan's muscles.
    plannedBy: v.union(v.string(), v.null()),
    createdInLibrary: v.boolean(),
    exerciseNames: v.array(v.string()),
    exercises: v.array(v.object({
      exerciseId: v.union(v.id("exercises"), v.null()),
      exerciseName: v.string(),
      sets: v.array(plannedSetValidator),
    })),
  })),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return { page: [], isDone: true, continueCursor: "" };
    const result = await ctx.db.query("plannedWorkouts")
      .withIndex("by_user_deletion_created", q => q.eq("userId", userId).eq("deletionToken", undefined))
      .order("desc")
      .paginate(args.paginationOpts);
    return {
      ...result,
      page: result.page.map(plan => ({
        id: plan._id, title: plan.title, scheduledFor: plan.scheduledFor ?? null,
        createdAt: plan.createdAt, exerciseCount: plan.exercises.length,
        targetCount: plan.exercises.reduce((total, exercise) => total + exercise.sets.length, 0),
        ...planPreview(plan),
      })),
    };
  },
});

/** Who made a plan and its first exercises with their sets, for plan rows. */
function planPreview(plan: Doc<"plannedWorkouts">) {
  return {
    plannedBy: plan.plannedBy ?? null,
    createdInLibrary: plan.createdInLibrary === true,
    exerciseNames: plan.exercises.slice(0, 4).map((exercise) => exercise.exerciseName),
    exercises: plan.exercises.slice(0, 12).map((exercise) => ({
      exerciseId: exercise.exerciseId ?? null, exerciseName: exercise.exerciseName, sets: exercise.sets,
    })),
  };
}

/** A plan's `scheduledFor` as YYYY-MM-DD when it starts with one; other text counts as undated. */
function scheduledDay(scheduledFor: string | undefined) {
  return scheduledFor?.trim().match(/^\d{4}-\d{2}-\d{2}/)?.[0] ?? null;
}

/** Shared ordering for Home and the session suggestion. */
export function orderUpcomingPlans<T extends { scheduledFor?: string; createdAt: number; exercises: unknown[] }>(plans: T[], today: string): T[] {
  const rank = (day: string | null) => day === null ? 2 : day === today ? 0 : 1;
  return plans
    .filter((plan) => plan.exercises.length > 0)
    .map((plan) => ({ plan, day: scheduledDay(plan.scheduledFor) }))
    .filter(({ day }) => day === null || day >= today)
    .sort((a, b) => {
      const byRank = rank(a.day) - rank(b.day);
      if (byRank !== 0) return byRank;
      if (a.day && b.day && a.day !== b.day) return a.day < b.day ? -1 : 1;
      return b.plan.createdAt - a.plan.createdAt;
    })
    .map(({ plan }) => plan);
}

/**
 * Home's "Planned workouts": the owner's plans not yet started or dismissed
 * from the workout screen. Coach, MCP and library plans alike, soonest first:
 * today's plan, then upcoming days in order, then undated plans (newest
 * first). Plans whose day has passed have expired: they stay in the library
 * but leave Home. `today` is the client's local YYYY-MM-DD; without it the
 * server's UTC day is used.
 */
export const upcomingForHome = query({
  args: { limit: v.optional(v.number()), today: v.optional(v.string()) },
  returns: v.array(v.object({
    id: v.id("plannedWorkouts"),
    title: v.string(),
    scheduledFor: v.union(v.string(), v.null()),
    createdAt: v.number(),
    plannedBy: v.union(v.string(), v.null()),
    createdInLibrary: v.boolean(),
    exerciseCount: v.number(),
    targetCount: v.number(),
    exerciseNames: v.array(v.string()),
    exercises: v.array(v.object({
      exerciseId: v.union(v.id("exercises"), v.null()),
      exerciseName: v.string(),
      sets: v.array(plannedSetValidator),
    })),
  })),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];
    const requested = args.limit ?? 5;
    const limit = Number.isFinite(requested) ? Math.max(1, Math.min(10, Math.floor(requested))) : 5;
    const today = scheduledDay(args.today) ?? new Date().toISOString().slice(0, 10);
    const recent = await ctx.db.query("plannedWorkouts")
      .withIndex("by_user_deletion_archived_created", (q) => q.eq("userId", userId).eq("deletionToken", undefined).eq("archivedAt", undefined))
      .order("desc")
      .take(50);
    return orderUpcomingPlans(recent, today)
      .slice(0, limit)
      .map((plan) => ({
        id: plan._id, title: plan.title, scheduledFor: plan.scheduledFor ?? null, createdAt: plan.createdAt,
        exerciseCount: plan.exercises.length,
        targetCount: plan.exercises.reduce((total, exercise) => total + exercise.sets.length, 0),
        ...planPreview(plan),
      }));
  },
});

/** Saves edits made to a plan card in the app (swap, remove, change sets). Owner only. */
export const updateMine = mutation({
  args: { plannedWorkoutId: v.id("plannedWorkouts"), exercises: v.array(plannedExerciseValidator) },
  returns: v.null(),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Sign in to edit this plan.");
    const plan = await ctx.db.get(args.plannedWorkoutId);
    if (!plan || plan.userId !== userId || plan.deletionToken !== undefined) throw new Error("Plan not found.");
    if (args.exercises.some((exercise) => !exercise.exerciseName.trim())) throw new Error("Each exercise needs a name.");
    validateWorkoutPlan(args.exercises);
    // Older Coach cards send only names and original set fields. Keep identities
    // and richer targets when the card leaves the same exercise/set in place.
    const previous = identifyPlanExercises(plan.exercises, `v${plan.editVersion ?? 0}`);
    const exercises = args.exercises.map((incoming) => {
      const index = previous.findIndex((saved) => nameKey(saved.exerciseName) === nameKey(incoming.exerciseName));
      if (index === -1) return incoming;
      const [saved] = previous.splice(index, 1);
      const availableSets = [...saved.sets];
      return {
        ...incoming, planExerciseId: saved.planExerciseId, exerciseId: incoming.exerciseId ?? saved.exerciseId,
        sets: incoming.sets.map((set) => {
          const match = availableSets.findIndex((old) => old.reps === set.reps && old.weightLb === set.weightLb &&
            old.durationMinutes === set.durationMinutes && old.durationSeconds === set.durationSeconds && old.distanceMiles === set.distanceMiles);
          if (match === -1) return set;
          const [old] = availableSets.splice(match, 1);
          return {
            ...set, targetId: set.targetId ?? old.targetId,
            repsMax: set.repsMax ?? old.repsMax, role: set.role ?? old.role,
          };
        }),
      };
    });
    const editVersion = (plan.editVersion ?? 0) + 1;
    await ctx.db.patch(args.plannedWorkoutId, {
      exercises: identifyPlanExercises(exercises.map(cleanPlanExercise), `v${editVersion}`), editVersion,
    });
    return null;
  },
});

/** Creates or edits an owned saved workout from the Plans library. */
export const saveFromLibrary = mutation({
  args: {
    plannedWorkoutId: v.optional(v.id("plannedWorkouts")), expectedVersion: v.optional(v.number()),
    title: v.string(), comments: v.string(), exercises: v.array(plannedExerciseValidator),
  },
  returns: v.id("plannedWorkouts"),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Sign in to save a workout.");
    const existing = args.plannedWorkoutId ? await ctx.db.get(args.plannedWorkoutId) : null;
    if (args.plannedWorkoutId && (existing?.userId !== userId || existing.deletionToken !== undefined)) {
      throw new Error("Plan not found.");
    }
    if (existing && (existing.editVersion ?? 0) !== args.expectedVersion) {
      throw new Error("This workout changed. Reopen it to edit the latest version.");
    }
    const title = args.title.trim().slice(0, 120);
    if (!title) throw new Error("Enter a workout title.");
    validateWorkoutPlan(args.exercises);
    const editVersion = (existing?.editVersion ?? 0) + 1;
    const exercises = identifyPlanExercises(args.exercises.map(cleanPlanExercise), `v${editVersion}`);
    const ids = new Set<string>();
    for (const exercise of exercises) {
      if (!exercise.exerciseName) throw new Error("Each exercise needs a name.");
      for (const id of [exercise.planExerciseId, ...exercise.sets.map((set) => set.targetId)]) {
        if (!id || !/^[A-Za-z0-9-]{1,80}$/.test(id) || ids.has(id)) throw new Error("Invalid or duplicate target or exercise ID.");
        ids.add(id);
      }
      for (const set of exercise.sets) {
        if (set.repsMax !== undefined && (set.reps === undefined || !Number.isSafeInteger(set.repsMax) || set.repsMax < set.reps)) {
          throw new Error("The top of the rep range must be a whole number at or above the starting reps.");
        }
      }
    }
    const matches = await resolvePlanExercises(ctx, exercises);
    const resolved: PlanExercise[] = exercises.map((exercise, index) => {
      const match = matches[index];
      if (!match) return exercise;
      return { ...exercise, exerciseId: match._id, exerciseName: match.name };
    });
    const fields = { title, comments: args.comments.trim().slice(0, 4000) || undefined, exercises: resolved, editVersion };
    if (existing) {
      await ctx.db.patch(existing._id, fields);
      return existing._id;
    }
    return ctx.db.insert("plannedWorkouts", { ...fields, userId, createdAt: Date.now(), plannedBy: "You", createdInLibrary: true });
  },
});

/** The earliest eligible plan for the workout screen, using the same order as Home. */
export const suggestedForSession = query({
  args: { today: v.optional(v.string()) },
  returns: v.union(plannedWorkoutValidator, v.null()),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;
    const today = scheduledDay(args.today) ?? new Date().toISOString().slice(0, 10);
    const recent = await ctx.db.query("plannedWorkouts")
      .withIndex("by_user_deletion_archived_created", (q) => q.eq("userId", userId).eq("deletionToken", undefined).eq("archivedAt", undefined))
      .order("desc")
      .take(50);
    const plan = orderUpcomingPlans(recent, today)[0];
    return plan ? plannedWorkoutForLink(plan) : null;
  },
});

/** Stops suggesting a plan on the workout screen. The plan stays in the library. Owner only. */
export const archiveMine = mutation({
  args: { plannedWorkoutId: v.id("plannedWorkouts") },
  returns: v.null(),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Sign in to dismiss this plan.");
    const plan = await ctx.db.get(args.plannedWorkoutId);
    if (!plan || plan.userId !== userId) throw new Error("Plan not found.");
    if (plan.archivedAt === undefined) await ctx.db.patch(args.plannedWorkoutId, { archivedAt: Date.now() });
    return null;
  },
});

const deletionArgs = { plannedWorkoutId: v.id("plannedWorkouts"), deletionToken: v.string() };

/** Hide a plan while retaining its ID and contents for Undo and existing references. */
export const deleteMine = mutation({
  args: deletionArgs,
  returns: v.null(),
  handler: async (ctx, { plannedWorkoutId, deletionToken }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Sign in to delete this plan.");
    const plan = await ctx.db.get(plannedWorkoutId);
    if (!plan || plan.userId !== userId) throw new Error("Plan not found.");
    if (!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(deletionToken)) {
      throw new Error("Invalid deletion token.");
    }
    if (plan.deletionToken === deletionToken) return null;
    if (plan.deletionToken !== undefined) throw new Error("This plan was already deleted.");
    await ctx.db.patch(plannedWorkoutId, { deletionToken });
    return null;
  },
});

/** Undo one deletion without changing the plan's archived status. */
export const restoreMine = mutation({
  args: deletionArgs,
  returns: v.null(),
  handler: async (ctx, { plannedWorkoutId, deletionToken }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Sign in to restore this plan.");
    const plan = await ctx.db.get(plannedWorkoutId);
    if (!plan || plan.userId !== userId) throw new Error("Plan not found.");
    if (plan.deletionToken === undefined) return null;
    if (plan.deletionToken !== deletionToken) throw new Error("This deletion can no longer be undone.");
    await ctx.db.patch(plannedWorkoutId, { deletionToken: undefined });
    return null;
  },
});

/** Saves a plan generated by "Plan this session" (sessionPlanner.ts) for its authenticated owner. */
export const saveGenerated = internalMutation({
  args: {
    userId: v.id("users"),
    title: v.string(),
    comments: v.optional(v.string()),
    exercises: v.array(plannedExerciseValidator),
  },
  returns: plannedWorkoutValidator,
  handler: async (ctx, args) => {
    validateWorkoutPlan(args.exercises);
    const id = await ctx.db.insert("plannedWorkouts", {
      userId: args.userId,
      title: args.title.trim().slice(0, 120) || "Today's session",
      plannedBy: "SGym Coach",
      userQuestion: "Plan this session",
      comments: args.comments?.trim().slice(0, 4000) || undefined,
      exercises: identifyPlanExercises(args.exercises.map(cleanPlanExercise)),
      createdAt: Date.now(),
    });
    return plannedWorkoutForLink((await ctx.db.get(id))!);
  },
});

/** Saves an "Adjust" revision over an owned plan (sessionPlanner.ts). */
export const saveAdjusted = internalMutation({
  args: {
    userId: v.id("users"),
    plannedWorkoutId: v.id("plannedWorkouts"),
    title: v.string(),
    comments: v.optional(v.string()),
    exercises: v.array(plannedExerciseValidator),
  },
  returns: plannedWorkoutValidator,
  handler: async (ctx, args) => {
    const plan = await ctx.db.get(args.plannedWorkoutId);
    if (!plan || plan.userId !== args.userId || plan.deletionToken !== undefined) throw new Error("Plan not found.");
    validateWorkoutPlan(args.exercises);
    await ctx.db.patch(args.plannedWorkoutId, {
      title: args.title.trim().slice(0, 120) || plan.title,
      comments: args.comments?.trim().slice(0, 4000) || undefined,
      exercises: identifyPlanExercises(args.exercises.map(cleanPlanExercise), `v${(plan.editVersion ?? 0) + 1}`),
      editVersion: (plan.editVersion ?? 0) + 1,
    });
    return plannedWorkoutForLink((await ctx.db.get(args.plannedWorkoutId))!);
  },
});
