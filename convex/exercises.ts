import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";

import { internalMutation, mutation, query } from "./_generated/server";
import { ukrainianExerciseTranslation } from "./exerciseTranslationsUk";

const exerciseTypeValidator = v.union(
  v.literal("machine"),
  v.literal("dumbbell"),
  v.literal("barbell"),
  v.literal("smith"),
  v.literal("cable"),
  v.literal("calisthenics"),
  v.literal("holds"),
  v.literal("general"),
  v.literal("cardio"),
  v.literal("activity"),
);

/** List all exercises with category names and whether they have muscle activations. No auth required so it can be run via `convex run exercises:listAllExercisesWithCategoriesAndActivations --prod`. */
export const listAllExercisesWithCategoriesAndActivations = query({
  args: {},
  handler: async (ctx) => {
    const [exercises, activations, muscleGroups, categories] = await Promise.all([
      ctx.db.query("exercises").collect(),
      ctx.db.query("exerciseMuscleActivations").collect(),
      ctx.db.query("muscleGroups").collect(),
      ctx.db.query("muscleGroupCategories").withIndex("by_order").collect(),
    ]);

    const muscleById = new Map(muscleGroups.map((m) => [String(m._id), m]));
    const categoryById = new Map(categories.map((c) => [String(c._id), c]));

    const activationsByExercise = new Map<string, typeof activations>();
    for (const a of activations) {
      const key = String(a.exerciseId);
      const list = activationsByExercise.get(key) ?? [];
      list.push(a);
      activationsByExercise.set(key, list);
    }

    return exercises
      .sort((a, b) => a.name.localeCompare(b.name))
      .map((ex) => {
        const ukrainian = ukrainianExerciseTranslation(String(ex._id), ex.name, ex.description);
        const acts = activationsByExercise.get(String(ex._id)) ?? [];
        const categoryNames = new Set<string>();
        for (const a of acts) {
          const muscle = muscleById.get(String(a.muscleGroupId));
          const cat = muscle?.categoryId
            ? categoryById.get(String(muscle.categoryId))
            : null;
          if (cat) categoryNames.add(cat.name);
        }
        return {
          id: ex._id,
          name: ex.name,
          exerciseType: ex.exerciseType,
          description: ex.description ?? null,
          ukrainian,
          icon: ex.icon ?? null,
          isArchived: ex.isArchived,
          categories: Array.from(categoryNames).sort(),
          hasMuscleActivations: acts.length > 0,
          activationCount: acts.length,
          muscleActivations: acts.flatMap((activation) => {
            const muscle = muscleById.get(String(activation.muscleGroupId));
            if (!muscle) return [];
            return [{
              muscleGroupId: muscle._id,
              muscleName: muscle.name,
              activationPercent: Number(activation.activationPercent ?? 0),
            }];
          }),
        };
      });
  },
});

/** List all muscle groups (id, name) for scripts. No auth. */
export const listMuscleGroupNames = query({
  args: {},
  handler: async (ctx) => {
    const muscles = await ctx.db.query("muscleGroups").collect();
    return muscles.map((m) => ({ id: m._id, name: m.name })).sort((a, b) => a.name.localeCompare(b.name));
  },
});

/**
 * Set exercise type (equipment category: barbell, smith, machine, etc.) by name.
 * Internal so it remains available to the dashboard and CLI without exposing a
 * client-callable content mutation.
 */
export const setExerciseTypeByName = internalMutation({
  args: {
    exerciseName: v.string(),
    exerciseType: exerciseTypeValidator,
  },
  handler: async (ctx, args) => {
    const exercise = await ctx.db
      .query("exercises")
      .withIndex("by_name", (q) => q.eq("name", args.exerciseName))
      .first();
    if (!exercise || exercise.isArchived) {
      throw new Error(`Exercise not found: ${args.exerciseName}`);
    }
    const now = Date.now();
    await ctx.db.patch(exercise._id, {
      exerciseType: args.exerciseType,
      updatedAt: now,
      updatedById: undefined,
    });
    return { ok: true, exerciseId: exercise._id };
  },
});

/**
 * Set muscle activations for an exercise by name. Resolves muscle group names to IDs.
 * Internal so one-off admin scripts can use it without exposing a
 * client-callable content mutation.
 */
export const setActivationsByNames = internalMutation({
  args: {
    exerciseName: v.string(),
    activations: v.array(
      v.object({
        muscleGroupName: v.string(),
        activationPercent: v.optional(v.number()),
      }),
    ),
  },
  handler: async (ctx, args) => {
    const exercise = await ctx.db
      .query("exercises")
      .withIndex("by_name", (q) => q.eq("name", args.exerciseName))
      .first();
    if (!exercise || exercise.isArchived) {
      throw new Error(`Exercise not found: ${args.exerciseName}`);
    }

    const now = Date.now();
    const existing = await ctx.db
      .query("exerciseMuscleActivations")
      .withIndex("by_exercise", (q) => q.eq("exerciseId", exercise._id))
      .collect();
    for (const a of existing) {
      await ctx.db.delete(a._id);
    }

    const seen = new Set<string>();
    for (const { muscleGroupName, activationPercent } of args.activations) {
      const muscle = await ctx.db
        .query("muscleGroups")
        .withIndex("by_name", (q) => q.eq("name", muscleGroupName))
        .first();
      if (!muscle) {
        throw new Error(`Muscle group not found: ${muscleGroupName}`);
      }
      if (seen.has(String(muscle._id))) continue;
      seen.add(String(muscle._id));
      await ctx.db.insert("exerciseMuscleActivations", {
        exerciseId: exercise._id,
        muscleGroupId: muscle._id,
        activationPercent: activationPercent ?? 100,
        createdAt: now,
        createdById: undefined,
      });
    }
    return { ok: true, exerciseId: exercise._id };
  },
});

export const listMuscleGroupsForPicker = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];

    const [categories, muscles] = await Promise.all([
      ctx.db.query("muscleGroupCategories").withIndex("by_order").collect(),
      ctx.db.query("muscleGroups").collect(),
    ]);

    const byCategory = new Map<string, (typeof muscles)[number][]>();
    for (const m of muscles) {
      const key = m.categoryId ? String(m.categoryId) : "_none";
      const list = byCategory.get(key) ?? [];
      list.push(m);
      byCategory.set(key, list);
    }

    return categories.map((cat) => ({
      id: cat._id,
      name: cat.name,
      muscles: (byCategory.get(String(cat._id)) ?? []).map((m) => ({
        id: m._id,
        name: m.name,
      })),
    }));
  },
});

export const createExercise = mutation({
  args: {
    name: v.string(),
    description: v.optional(v.string()),
    exerciseType: exerciseTypeValidator,
    muscleActivations: v.optional(
      v.array(
        v.object({
          muscleGroupId: v.id("muscleGroups"),
          activationPercent: v.optional(v.number()),
        }),
      ),
    ),
    icon: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const name = args.name.trim();
    if (!name) {
      throw new Error("Exercise name is required");
    }

    const now = Date.now();

    const existing = await ctx.db
      .query("exercises")
      .withIndex("by_name", (q) => q.eq("name", name))
      .first();

    if (existing && !existing.isArchived) {
      return existing;
    }

    const id = await ctx.db.insert("exercises", {
      name,
      description: args.description?.trim() || undefined,
      exerciseType: args.exerciseType,
      icon: args.icon?.trim() || undefined,
      isArchived: false,
      createdAt: now,
      createdById: userId,
      updatedAt: now,
      updatedById: userId,
    });

    const created = await ctx.db.get(id);
    if (!created) {
      throw new Error("Failed to create exercise");
    }

    // Adopt this user's draft illustration atomically with the exercise. A
    // pending generator then follows the existing revision protection rules.
    if (args.icon?.startsWith("generated:")) {
      const jobId = ctx.db.normalizeId("exerciseIconJobs", args.icon.slice("generated:".length));
      const job = jobId ? await ctx.db.get(jobId) : null;
      if (job && !job.exerciseId && job.userId === userId) {
        await ctx.db.patch(job._id, { exerciseId: id, baseIcon: args.icon, baseIconRevision: 0, acknowledged: false });
      }
    }

    const activations = args.muscleActivations ?? [];
    const seen = new Set<string>();
    for (const a of activations) {
      const key = `${a.muscleGroupId}`;
      if (seen.has(key)) continue;
      seen.add(key);
      await ctx.db.insert("exerciseMuscleActivations", {
        exerciseId: id,
        muscleGroupId: a.muscleGroupId,
        activationPercent: a.activationPercent ?? 100,
        createdAt: now,
        createdById: userId,
      });
    }

    return created;
  },
});

export const updateExercise = mutation({
  args: {
    exerciseId: v.id("exercises"),
    name: v.string(),
    description: v.optional(v.string()),
    exerciseType: exerciseTypeValidator,
    muscleActivations: v.optional(
      v.array(
        v.object({
          muscleGroupId: v.id("muscleGroups"),
          activationPercent: v.optional(v.number()),
        }),
      ),
    ),
    icon: v.optional(v.string()),
    preserveIcon: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const existingExercise = await ctx.db.get(args.exerciseId);
    if (!existingExercise || existingExercise.isArchived) {
      throw new Error("Exercise not found");
    }

    const name = args.name.trim();
    if (!name) {
      throw new Error("Exercise name is required");
    }

    const duplicate = await ctx.db
      .query("exercises")
      .withIndex("by_name", (q) => q.eq("name", name))
      .first();
    if (duplicate && !duplicate.isArchived && duplicate._id !== args.exerciseId) {
      throw new Error("Exercise name already exists");
    }

    const now = Date.now();
    await ctx.db.patch(args.exerciseId, {
      name,
      description: args.description?.trim() || undefined,
      exerciseType: args.exerciseType,
      ...(args.preserveIcon ? {} : { icon: args.icon?.trim() || undefined, iconRevision: (existingExercise.iconRevision ?? 0) + 1 }),
      updatedAt: now,
      updatedById: userId,
    });

    const existingActivations = await ctx.db
      .query("exerciseMuscleActivations")
      .withIndex("by_exercise", (q) => q.eq("exerciseId", args.exerciseId))
      .collect();
    await Promise.all(existingActivations.map((activation) => ctx.db.delete(activation._id)));

    const activations = args.muscleActivations ?? [];
    const seen = new Set<string>();
    for (const activation of activations) {
      const key = `${activation.muscleGroupId}`;
      if (seen.has(key)) continue;
      seen.add(key);
      await ctx.db.insert("exerciseMuscleActivations", {
        exerciseId: args.exerciseId,
        muscleGroupId: activation.muscleGroupId,
        activationPercent: activation.activationPercent ?? 100,
        createdAt: now,
        createdById: userId,
      });
    }

    return await ctx.db.get(args.exerciseId);
  },
});
