import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";
import { internal } from "./_generated/api";
import { internalMutation, query } from "./_generated/server";

export const byRun = query({
  args: { streamId: v.string() },
  handler: async (ctx, { streamId }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];
    return ctx.db
      .query("agentLabProgress")
      .withIndex("by_user_stream", (q) => q.eq("userId", userId).eq("streamId", streamId))
      .collect();
  },
});

export const update = internalMutation({
  args: {
    userId: v.id("users"),
    streamId: v.string(),
    harness: v.string(),
    content: v.string(),
    activity: v.optional(v.string()),
    status: v.union(v.literal("running"), v.literal("complete"), v.literal("error")),
    reset: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const existing = await ctx.db
      .query("agentLabProgress")
      .withIndex("by_user_stream", (q) => q.eq("userId", args.userId).eq("streamId", args.streamId))
      .filter((q) => q.eq(q.field("harness"), args.harness))
      .first();
    const now = Date.now();
    if (existing) {
      await ctx.db.patch(existing._id, {
        content: args.reset ? args.content : existing.content + args.content,
        ...(args.activity === undefined ? {} : { activity: args.activity }),
        status: args.status,
        updatedAt: now,
      });
      if (args.status !== "running") await ctx.scheduler.runAfter(60 * 60 * 1000, internal.agentLabProgress.remove, { id: existing._id });
      return existing._id;
    }
    const id = await ctx.db.insert("agentLabProgress", {
      userId: args.userId,
      streamId: args.streamId,
      harness: args.harness,
      content: args.content,
      ...(args.activity === undefined ? {} : { activity: args.activity }),
      status: args.status,
      updatedAt: now,
    });
    await ctx.scheduler.runAfter(60 * 60 * 1000, internal.agentLabProgress.remove, { id });
    return id;
  },
});

export const remove = internalMutation({
  args: { id: v.id("agentLabProgress") },
  handler: async (ctx, { id }) => {
    const progress = await ctx.db.get(id);
    const retentionMs = progress?.status === "running" ? 10 * 60 * 1000 : 60 * 60 * 1000;
    if (progress && Date.now() - progress.updatedAt >= retentionMs) {
      await ctx.db.delete(id);
    }
  },
});
