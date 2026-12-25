import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";
import { internalMutation, internalQuery } from "./_generated/server";

export const referenceValidator = v.object({
  kind: v.union(v.literal("session"), v.literal("exercise"), v.literal("plan")),
  id: v.string(), name: v.string(),
  startedAt: v.optional(v.string()), endedAt: v.optional(v.string()),
});
export type CoachReference = { kind: "session" | "exercise" | "plan"; id: string; name: string; startedAt?: string; endedAt?: string };

// Store bounded identifiers, not model-generated memories or chat messages.
export const load = internalQuery({
  args: { conversationId: v.string() }, returns: v.array(referenceValidator),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];
    const row = await ctx.db.query("coachToolContexts").withIndex("by_user_conversation", (q) => q.eq("userId", userId).eq("conversationId", args.conversationId)).unique();
    return row && row.updatedAt > Date.now() - 30 * 86400000 ? row.references : [];
  },
});

export const remember = internalMutation({
  args: { conversationId: v.string(), references: v.array(referenceValidator) }, returns: v.null(),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Sign in to retain Coach references.");
    if (!args.conversationId || args.conversationId.length > 160) throw new Error("Invalid conversation ID.");
    const row = await ctx.db.query("coachToolContexts").withIndex("by_user_conversation", (q) => q.eq("userId", userId).eq("conversationId", args.conversationId)).unique();
    const merged = new Map((row?.references ?? []).map((ref) => [`${ref.kind}:${ref.id}`, ref]));
    for (const ref of args.references.slice(-50)) {
      const key = `${ref.kind}:${ref.id}`;
      merged.delete(key);
      merged.set(key, { ...ref, name: ref.name.slice(0, 160) });
    }
    const data = { references: [...merged.values()].slice(-50), updatedAt: Date.now() };
    if (row) await ctx.db.patch(row._id, data);
    else await ctx.db.insert("coachToolContexts", { userId, conversationId: args.conversationId, ...data });
    // Bound storage per user even when a client generates many conversation IDs.
    const oldest = await ctx.db.query("coachToolContexts").withIndex("by_user_updated", (q) => q.eq("userId", userId)).order("desc").take(51);
    for (const stale of oldest.slice(50)) await ctx.db.delete(stale._id);
    return null;
  },
});

export function referencesFromResult(tool: string, result: any): CoachReference[] {
  if (!result || result.error) return [];
  if (tool === "sgym_recent_sessions" && Array.isArray(result)) return result.flatMap((session: any) => typeof session.id === "string" ? [{
    kind: "session" as const, id: session.id, name: String(session.title ?? "Workout"),
    ...(session.startedAt != null ? { startedAt: new Date(session.startedAt).toISOString() } : {}),
    ...(session.endedAt != null ? { endedAt: new Date(session.endedAt).toISOString() } : {}),
  }] : []);
  if (result.exercise?.id && result.exercise?.name) return [{ kind: "exercise", id: result.exercise.id, name: result.exercise.name }];
  if ((tool === "sgym_plan_workout" || tool === "sgym_revise_plan") && result.planId) return [{ kind: "plan", id: result.planId, name: result.title }];
  return [];
}

// Scheduled Coach tasks use only a server-derived owner, without retaining a JWT.
export const loadOwned = internalQuery({
  args: { userId: v.id("users"), conversationId: v.string() }, returns: v.array(referenceValidator),
  handler: async (ctx, args) => {
    if (!await ctx.db.get(args.userId)) return [];
    const row = await ctx.db.query("coachToolContexts").withIndex("by_user_conversation", q => q.eq("userId", args.userId).eq("conversationId", args.conversationId)).unique();
    return row && row.updatedAt > Date.now() - 30 * 86400000 ? row.references : [];
  },
});
export const rememberOwned = internalMutation({
  args: { userId: v.id("users"), conversationId: v.string(), references: v.array(referenceValidator) }, returns: v.null(),
  handler: async (ctx, args) => {
    const userId = args.userId;
    if (!await ctx.db.get(userId)) throw new Error("Account unavailable.");
    if (!args.conversationId || args.conversationId.length > 160) throw new Error("Invalid conversation ID.");
    const row = await ctx.db.query("coachToolContexts").withIndex("by_user_conversation", (q) => q.eq("userId", userId).eq("conversationId", args.conversationId)).unique();
    const merged = new Map((row?.references ?? []).map((ref) => [`${ref.kind}:${ref.id}`, ref]));
    for (const ref of args.references.slice(-50)) {
      const key = `${ref.kind}:${ref.id}`;
      merged.delete(key);
      merged.set(key, { ...ref, name: ref.name.slice(0, 160) });
    }
    const data = { references: [...merged.values()].slice(-50), updatedAt: Date.now() };
    if (row) await ctx.db.patch(row._id, data);
    else await ctx.db.insert("coachToolContexts", { userId, conversationId: args.conversationId, ...data });
    // Bound storage per user even when a client generates many conversation IDs.
    const oldest = await ctx.db.query("coachToolContexts").withIndex("by_user_updated", (q) => q.eq("userId", userId)).order("desc").take(51);
    for (const stale of oldest.slice(50)) await ctx.db.delete(stale._id);
    return null;
  },
});
