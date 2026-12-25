import { getAuthUserId } from "@convex-dev/auth/server";
import { ConvexError, v } from "convex/values";
import { internal } from "./_generated/api";
import { internalMutation, internalQuery, mutation, query } from "./_generated/server";

const terminal = (status: string) => !["queued", "generating"].includes(status);
const jobArgs = { jobId: v.id("exerciseIconJobs") };

/** The library is shared: use the same signed-in edit permission as updateExercise. */
export const start = mutation({
  args: { exerciseId: v.id("exercises"), description: v.optional(v.string()) },
  returns: v.id("exerciseIconJobs"),
  handler: async (ctx, { exerciseId, description }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId || !await ctx.db.get(userId)) throw new Error("Unauthorized");
    if (!process.env.OPENROUTER_API_KEY && !process.env.openrouter) throw new Error("Icon generation is not configured yet.");
    const exercise = await ctx.db.get(exerciseId);
    if (!exercise || exercise.isArchived) throw new Error("Exercise not found");
    const promptDescription = (description ?? exercise.description)?.trim().slice(0, 2000) || undefined;
    for (const status of ["queued", "generating"] as const) {
      const active = await ctx.db.query("exerciseIconJobs")
        .withIndex("by_exercise_status", q => q.eq("exerciseId", exerciseId).eq("status", status)).first();
      if (active) {
        if (active.userId === userId && active.description === promptDescription) return active._id;
        throw new Error("An icon is already being generated for this exercise.");
      }
    }
    const recent = await ctx.db.query("exerciseIconJobs")
      .withIndex("by_user_created", q => q.eq("userId", userId).gte("createdAt", Date.now() - 86_400_000)).take(6);
    if (recent.length >= 6) throw new ConvexError("You can generate up to 6 exercise icons per day. Try again tomorrow.");
    if (recent.some(job => !terminal(job.status))) throw new Error("Please wait for your current icon to finish.");
    const jobId = await ctx.db.insert("exerciseIconJobs", {
      userId, exerciseId, name: exercise.name, description: promptDescription,
      exerciseType: exercise.exerciseType, baseIcon: exercise.icon, baseIconRevision: exercise.iconRevision ?? 0,
      status: "queued", createdAt: Date.now(), acknowledged: false,
    });
    await ctx.scheduler.runAfter(0, internal.exerciseIconGeneration.generate, { jobId });
    await ctx.scheduler.runAfter(9 * 60_000, internal.exerciseIcons.expire, { jobId });
    return jobId;
  },
});

/** Generate before an exercise exists. Saving adopts the generated job token;
 * merely opening/closing a sheet never creates a catalog exercise. */
export const startDraft = mutation({
  args: { name: v.string(), exerciseType: v.string(), description: v.optional(v.string()) },
  returns: v.id("exerciseIconJobs"),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId || !await ctx.db.get(userId)) throw new Error("Unauthorized");
    const name = args.name.trim();
    const description = args.description?.trim().slice(0, 2000) || undefined;
    if (!name || name.length > 160 || args.exerciseType.length > 30) throw new Error("Invalid exercise");
    if (!process.env.OPENROUTER_API_KEY && !process.env.openrouter) throw new Error("Icon generation is not configured yet.");
    const recent = await ctx.db.query("exerciseIconJobs").withIndex("by_user_created", q => q.eq("userId", userId).gte("createdAt", Date.now() - 86_400_000)).take(6);
    const running = recent.find(job => !terminal(job.status));
    if (running && !running.exerciseId && running.name === name && running.exerciseType === args.exerciseType && running.description === description) return running._id;
    if (running) throw new Error("Please wait for your current icon to finish.");
    if (recent.length >= 6) throw new ConvexError("You can generate up to 6 exercise icons per day. Try again tomorrow.");
    const jobId = await ctx.db.insert("exerciseIconJobs", { userId, name, description, exerciseType: args.exerciseType, baseIconRevision: 0, status: "queued", createdAt: Date.now(), acknowledged: true });
    await ctx.scheduler.runAfter(0, internal.exerciseIconGeneration.generate, { jobId });
    await ctx.scheduler.runAfter(9 * 60_000, internal.exerciseIcons.expire, { jobId });
    await ctx.scheduler.runAfter(24 * 60 * 60_000, internal.exerciseIcons.cleanupDraft, { jobId });
    return jobId;
  },
});

export const draftState = query({
  args: jobArgs,
  returns: v.union(v.null(), v.object({ status: v.string(), icon: v.union(v.string(), v.null()), error: v.union(v.string(), v.null()) })),
  handler: async (ctx, { jobId }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;
    const job = await ctx.db.get(jobId);
    if (!job || job.userId !== userId || job.exerciseId) return null;
    return { status: job.status, icon: job.status === "succeeded" ? `generated:${jobId}` : null, error: job.error ?? null };
  },
});

export const cleanupDraft = internalMutation({
  args: jobArgs, returns: v.null(),
  handler: async (ctx, { jobId }) => {
    const job = await ctx.db.get(jobId);
    if (!job || job.exerciseId) return null;
    const used = await ctx.db.query("exercises").withIndex("by_icon", q => q.eq("icon", `generated:${jobId}`)).first();
    if (used) return null;
    if (job.storageId) await ctx.storage.delete(job.storageId);
    await ctx.db.delete(jobId);
    return null;
  },
});

export const list = query({
  args: {},
  returns: v.array(v.object({
    id: v.id("exerciseIconJobs"), exerciseId: v.union(v.id("exercises"), v.null()), name: v.string(),
    status: v.string(), createdAt: v.number(), completedAt: v.union(v.number(), v.null()), icon: v.union(v.string(), v.null()), baseIcon: v.union(v.string(), v.null()),
    error: v.union(v.string(), v.null()),
  })),
  handler: async ctx => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];
    const jobs = await ctx.db.query("exerciseIconJobs")
      .withIndex("by_user_acknowledged", q => q.eq("userId", userId).eq("acknowledged", false)).take(50);
    return jobs.map(job => ({
      id: job._id, exerciseId: job.exerciseId ?? null, name: job.name, status: job.status, createdAt: job.createdAt,
      completedAt: job.completedAt ?? null,
      icon: job.status === "succeeded" ? `generated:${job._id}` : null,
      baseIcon: job.baseIcon ?? null, error: job.error ?? null,
    }));
  },
});

/** Historical timing only; acknowledged and draft jobs still contribute. */
export const generationTiming = query({
  args: {},
  returns: v.object({ sampleCount: v.number(), medianDurationMs: v.union(v.number(), v.null()) }),
  handler: async ctx => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return { sampleCount: 0, medianDurationMs: null };
    const jobs = await ctx.db.query("exerciseIconJobs")
      .withIndex("by_user_created", q => q.eq("userId", userId))
      .order("desc").take(50);
    const durations = jobs.filter(job => job.status === "succeeded" && job.completedAt !== undefined && job.completedAt > job.createdAt)
      .map(job => job.completedAt! - job.createdAt).sort((a, b) => a - b);
    const middle = Math.floor(durations.length / 2);
    const median = durations.length === 0 ? null : durations.length % 2
      ? durations[middle] : (durations[middle - 1] + durations[middle]) / 2;
    return { sampleCount: durations.length, medianDurationMs: median };
  },
});

export const acknowledge = mutation({
  args: jobArgs,
  returns: v.null(),
  handler: async (ctx, { jobId }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const job = await ctx.db.get(jobId);
    if (!job || job.userId !== userId) throw new Error("Job not found");
    if (terminal(job.status)) await ctx.db.patch(jobId, { acknowledged: true });
    return null;
  },
});

export const claim = internalMutation({
  args: jobArgs,
  returns: v.union(v.null(), v.object({
    _id: v.id("exerciseIconJobs"), _creationTime: v.number(),
    userId: v.id("users"), exerciseId: v.optional(v.id("exercises")), name: v.string(),
    description: v.optional(v.string()), exerciseType: v.string(), baseIcon: v.optional(v.string()),
    baseIconRevision: v.number(),
    status: v.union(v.literal("queued"), v.literal("generating"), v.literal("succeeded"), v.literal("failed"), v.literal("superseded")),
    storageId: v.optional(v.id("_storage")), error: v.optional(v.string()),
    createdAt: v.number(), completedAt: v.optional(v.number()), acknowledged: v.boolean(),
  })),
  handler: async (ctx, { jobId }) => {
    const job = await ctx.db.get(jobId);
    if (!job || job.status !== "queued") return null;
    await ctx.db.patch(jobId, { status: "generating" });
    return job;
  },
});

export const finish = internalMutation({
  args: { ...jobArgs, storageId: v.optional(v.id("_storage")), error: v.optional(v.string()) },
  returns: v.null(),
  handler: async (ctx, { jobId, storageId, error }) => {
    const job = await ctx.db.get(jobId);
    // A watchdog or a previous invocation may already have completed the job.
    if (!job || terminal(job.status)) {
      if (storageId && job?.storageId !== storageId) await ctx.storage.delete(storageId);
      return null;
    }
    const exercise = job.exerciseId ? await ctx.db.get(job.exerciseId) : null;
    const user = await ctx.db.get(job.userId);
    if (!job.exerciseId) {
      if (storageId && user) await ctx.db.patch(jobId, { status: "succeeded", storageId, completedAt: Date.now() });
      else {
        if (storageId) await ctx.storage.delete(storageId);
        await ctx.db.patch(jobId, { status: "failed", error: error ?? "Couldn’t generate an icon.", completedAt: Date.now() });
      }
      return null;
    }
    const stale = !exercise || exercise.isArchived || !user || exercise.icon !== job.baseIcon
      || exercise.name !== job.name || exercise.exerciseType !== job.exerciseType
      || (exercise.iconRevision ?? 0) !== job.baseIconRevision;
    if (storageId && !stale) {
      await ctx.db.patch(job.exerciseId, { icon: `generated:${jobId}`, iconRevision: (exercise.iconRevision ?? 0) + 1, updatedAt: Date.now(), updatedById: job.userId });
      await ctx.db.patch(jobId, { status: "succeeded", storageId, completedAt: Date.now() });
    } else {
      if (storageId) await ctx.storage.delete(storageId);
      await ctx.db.patch(jobId, {
        status: stale ? "superseded" : "failed", completedAt: Date.now(),
        error: stale ? "The exercise changed while generating. Your newer changes were kept." : (error ?? "Couldn’t generate an icon. Try again."),
      });
    }
    return null;
  },
});

export const expire = internalMutation({
  args: jobArgs,
  returns: v.null(),
  handler: async (ctx, { jobId }) => {
    const job = await ctx.db.get(jobId);
    if (job && !terminal(job.status)) await ctx.db.patch(jobId, {
      status: "failed", completedAt: Date.now(), error: "Icon generation timed out. Please try again.",
    });
    return null;
  },
});

/** Only successfully published exercise artwork is publicly readable. */
export const publishedImage = internalQuery({
  args: { id: v.string() },
  returns: v.union(v.string(), v.null()),
  handler: async (ctx, { id }) => {
    const jobId = ctx.db.normalizeId("exerciseIconJobs", id);
    if (!jobId) return null;
    const job = await ctx.db.get(jobId);
    return job?.status === "succeeded" && job.storageId ? await ctx.storage.getUrl(job.storageId) : null;
  },
});
