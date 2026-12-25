import { getAuthUserId } from "@convex-dev/auth/server";
import { createThread, listMessages, saveMessages } from "@convex-dev/agent";
import { paginationOptsValidator } from "convex/server";
import { v, type Infer } from "convex/values";
import { components, internal } from "./_generated/api";
import { query, mutation, internalMutation, internalQuery, type QueryCtx, type MutationCtx } from "./_generated/server";
import type { Id } from "./_generated/dataModel";
import { sharedMessageValidator, sharedRunStatus } from "./sharedCoachSchema";

type Message = Infer<typeof sharedMessageValidator>;
const scopedMessageValidator = v.object({ ...sharedMessageValidator.fields, scopeUserId: v.id("users") });
const pageOfMessages = v.object({ page: v.array(scopedMessageValidator), isDone: v.boolean(), continueCursor: v.string(),
  pending: v.union(sharedMessageValidator, v.null()), running: v.boolean(), error: v.union(v.string(), v.null()) });
async function owner(ctx: QueryCtx | MutationCtx) {
  const id = await getAuthUserId(ctx);
  if (!id || !await ctx.auth.getUserIdentity() || !await ctx.db.get(id)) throw new Error("Sign in to use Coach.");
  return id;
}
async function conversation(ctx: QueryCtx | MutationCtx, userId: Id<"users">, clientId: string) {
  return ctx.db.query("coachConversations").withIndex("by_user_client", q => q.eq("userId", userId).eq("clientId", clientId)).unique();
}
function decodeMessage(doc: { message?: { providerOptions?: Record<string, Record<string, unknown>> } } | null): Message | null {
  const raw = doc?.message?.providerOptions?.sgym?.serialized;
  return typeof raw === "string" ? JSON.parse(raw) as Message : null;
}
async function append(ctx: MutationCtx, threadId: string, userId: Id<"users">, message: Message) {
  const saved = await saveMessages(ctx, components.agent, { threadId, userId,
    messages: [{ role: message.role, content: message.content, providerOptions: { sgym: { serialized: JSON.stringify(message) } } }] });
  return saved.messages[0]._id;
}
export const list = query({
  args: { paginationOpts: paginationOptsValidator },
  returns: v.object({ page: v.array(v.object({ scopeUserId: v.id("users"), id: v.string(), title: v.string(), updatedAt: v.number(), model: v.string(), running: v.boolean() })), isDone: v.boolean(), continueCursor: v.string() }),
  handler: async (ctx, args) => {
    const userId = await owner(ctx);
    const result = await ctx.db.query("coachConversations").withIndex("by_user_deleted_updated", q => q.eq("userId", userId).eq("deleted", false))
      .order("desc").paginate({ ...args.paginationOpts, numItems: Math.min(50, Math.max(1, args.paginationOpts.numItems)) });
    return { page: await Promise.all(result.page.map(async row => ({ scopeUserId: userId, id: row.clientId, title: row.title, updatedAt: row.updatedAt, model: row.model,
      running: row.activeRunId ? (await ctx.db.get(row.activeRunId))?.status === "running" : false }))), isDone: result.isDone, continueCursor: result.continueCursor };
  },
});
export const messages = query({
  args: { clientId: v.string(), paginationOpts: paginationOptsValidator }, returns: pageOfMessages,
  handler: async (ctx, args) => {
    const userId = await owner(ctx);
    const row = await conversation(ctx, userId, args.clientId);
    if (!row || row.deleted) return { page: [], isDone: true, continueCursor: "", pending: null, running: false, error: null };
    const result = await listMessages(ctx, components.agent, { threadId: row.agentThreadId, paginationOpts: { ...args.paginationOpts, numItems: Math.min(50, Math.max(1, args.paginationOpts.numItems)) } });
    const run = row.activeRunId ? await ctx.db.get(row.activeRunId) : null;
    return { page: result.page.map(decodeMessage).filter((m): m is Message => m !== null).map(m => ({ ...m, scopeUserId: userId })), isDone: result.isDone, continueCursor: result.continueCursor,
      pending: run?.status === "running" ? run.snapshot ?? null : null, running: run?.status === "running", error: run?.error ?? null };
  },
});
export const begin = internalMutation({
  args: { clientId: v.string(), requestId: v.string(), message: v.string(), model: v.string(), context: v.optional(v.string()), timeZone: v.optional(v.string()) },
  returns: v.object({ runId: v.id("coachRuns"), existing: v.boolean(), status: sharedRunStatus }),
  handler: async (ctx, args) => {
    const userId = await owner(ctx);
    if (!args.clientId || args.clientId.length > 160 || !args.requestId || args.requestId.length > 160 || !args.message.trim() || args.message.length > 16000 || (args.context?.length ?? 0) > 32000) throw new Error("Invalid Coach request.");
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify([args.clientId, args.requestId, args.message, args.model, args.context ?? null, args.timeZone ?? null])));
    const fingerprint = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("");
    let row = await conversation(ctx, userId, args.clientId);
    if (row?.deleted) throw new Error("This chat was deleted. Start a new chat.");
    const previous = await ctx.db.query("coachRuns").withIndex("by_user_request", q => q.eq("userId", userId).eq("requestId", args.requestId)).unique();
    if (previous) {
      if (previous.fingerprint !== fingerprint || previous.conversationId !== row?._id) throw new Error("This request ID was already used for another turn.");
      return { runId: previous._id, existing: true, status: previous.status };
    }
    if (row?.activeRunId && (await ctx.db.get(row.activeRunId))?.status === "running") throw new Error("This chat is already running. Wait for it to finish.");
    const now = Date.now();
    if (!row) {
      const title = args.message.replace(/\s+/g, " ").slice(0, 48);
      const agentThreadId = await createThread(ctx, components.agent, { userId, title });
      const id = await ctx.db.insert("coachConversations", { userId, clientId: args.clientId, agentThreadId, title, updatedAt: now, deleted: false, model: args.model });
      row = (await ctx.db.get(id))!;
    }
    const promptMessageId = await append(ctx, row.agentThreadId, userId, { id: args.requestId, role: "user", content: args.message });
    const snapshot: Message = { id: `${args.requestId}:assistant`, role: "assistant", content: "", startedAt: now, tools: [], timing: { model: args.model, spans: [] } };
    const runId = await ctx.db.insert("coachRuns", { userId, conversationId: row._id, requestId: args.requestId, fingerprint,
      status: "running", model: args.model, createdAt: now, updatedAt: now, promptMessageId, snapshot, context: args.context, timeZone: args.timeZone });
    await ctx.db.patch(row._id, { activeRunId: runId, updatedAt: now, model: args.model });
    await ctx.scheduler.runAfter(0, internal.sharedCoachWorker.execute, { runId });
    await ctx.scheduler.runAfter(300_000, internal.sharedCoach.expire, { runId });
    return { runId, existing: false, status: "running" as const };
  },
});
export const execution = internalQuery({
  args: { runId: v.id("coachRuns") },
  returns: v.object({ history: v.array(v.object({ role: v.union(v.literal("user"), v.literal("assistant")), content: v.string() })), snapshot: v.union(sharedMessageValidator, v.null()), status: sharedRunStatus }),
  handler: async (ctx, { runId }) => {
    const userId = await owner(ctx);
    const run = await ctx.db.get(runId);
    const row = run ? await ctx.db.get(run.conversationId) : null;
    if (!run || run.userId !== userId || !row || row.deleted) throw new Error("Chat unavailable.");
    const result = await listMessages(ctx, components.agent, { threadId: row.agentThreadId, paginationOpts: { cursor: null, numItems: 31 } });
    const history = result.page.filter(m => m._id !== run.promptMessageId).map(decodeMessage).filter((m): m is Message => m !== null).reverse().slice(-30).map(m => ({ role: m.role, content: m.content }));
    const saved = run.assistantMessageId ? await ctx.runQuery(components.agent.messages.getMessagesByIds, { messageIds: [run.assistantMessageId] }) : [];
    return { history, snapshot: run.snapshot ?? decodeMessage(saved[0] ?? null), status: run.status };
  },
});
export const publish = internalMutation({
  args: { runId: v.id("coachRuns"), snapshot: sharedMessageValidator }, returns: v.boolean(),
  handler: async (ctx, args) => {
    const run = await ctx.db.get(args.runId);
    const row = run ? await ctx.db.get(run.conversationId) : null;
    if (!run || run.status !== "running" || !row || row.deleted || !await ctx.db.get(run.userId)) return false;
    if (args.snapshot.content.length > 200_000 || (args.snapshot.tools?.length ?? 0) > 36 || JSON.stringify(args.snapshot).length > 450_000) throw new Error("Coach response is too large to save.");
    await ctx.db.patch(run._id, { snapshot: args.snapshot, updatedAt: Date.now() });
    return true;
  },
});
async function finishRun(ctx: MutationCtx, runId: Id<"coachRuns">, status: "completed" | "failed" | "cancelled" | "interrupted", snapshot?: Message, error?: string) {
  const run = await ctx.db.get(runId);
  const row = run ? await ctx.db.get(run.conversationId) : null;
  if (!run || run.status !== "running" || !row || row.deleted || !await ctx.db.get(run.userId)) return;
  const final = snapshot ?? run.snapshot;
  if (!final) throw new Error("Missing Coach response.");
  const now = Date.now();
  const message: Message = { ...final, tools: final.tools?.map(t => t.status === "running" ? { ...t, status: "error", error: error ?? "Interrupted", endedAt: now } : t),
    timing: { model: run.model, spans: [], totalMs: now - run.createdAt } };
  const assistantMessageId = await append(ctx, row.agentThreadId, run.userId, message);
  await ctx.db.patch(runId, { status, assistantMessageId, snapshot: undefined, error, updatedAt: now });
  await ctx.db.patch(row._id, { updatedAt: now });
}
export const finish = internalMutation({
  args: { runId: v.id("coachRuns"), status: v.union(v.literal("completed"), v.literal("failed")), snapshot: sharedMessageValidator, error: v.optional(v.string()) }, returns: v.null(),
  handler: async (ctx, args) => { await finishRun(ctx, args.runId, args.status, args.snapshot, args.error); return null; },
});
export const expire = internalMutation({
  args: { runId: v.id("coachRuns") }, returns: v.null(),
  handler: async (ctx, { runId }) => { await finishRun(ctx, runId, "interrupted", undefined, "This run was interrupted. Tools will not be replayed automatically."); return null; },
});
export const cancel = mutation({
  args: { clientId: v.string() }, returns: v.null(),
  handler: async (ctx, args) => {
    const row = await conversation(ctx, await owner(ctx), args.clientId);
    if (row && !row.deleted && row.activeRunId) await finishRun(ctx, row.activeRunId, "cancelled", undefined, "Stopped");
    return null;
  },
});
export const remove = mutation({
  args: { clientId: v.string() }, returns: v.null(),
  handler: async (ctx, args) => {
    const row = await conversation(ctx, await owner(ctx), args.clientId);
    if (!row || row.deleted) return null;
    await ctx.db.patch(row._id, { deleted: true, title: "Deleted chat", updatedAt: Date.now() });
    await ctx.runMutation(components.agent.threads.deleteAllForThreadIdAsync, { threadId: row.agentThreadId });
    await ctx.scheduler.runAfter(0, internal.sharedCoach.purgeRuns, { conversationId: row._id });
    return null;
  },
});
export const purgeRuns = internalMutation({
  args: { conversationId: v.id("coachConversations") }, returns: v.null(),
  handler: async (ctx, args) => {
    const rows = await ctx.db.query("coachRuns").withIndex("by_conversation", q => q.eq("conversationId", args.conversationId)).take(50);
    for (const row of rows) await ctx.db.delete(row._id);
    if (rows.length === 50) await ctx.scheduler.runAfter(0, internal.sharedCoach.purgeRuns, args);
    return null;
  },
});
export const purgeAccount = internalMutation({
  args: { userId: v.id("users") }, returns: v.null(),
  handler: async (ctx, args) => {
    const rows = await ctx.db.query("coachConversations").withIndex("by_user_client", q => q.eq("userId", args.userId)).take(20);
    for (const row of rows) {
      if (!row.deleted) await ctx.runMutation(components.agent.threads.deleteAllForThreadIdAsync, { threadId: row.agentThreadId });
      await ctx.scheduler.runAfter(0, internal.sharedCoach.purgeRuns, { conversationId: row._id });
      await ctx.db.delete(row._id);
    }
    if (rows.length === 20) await ctx.scheduler.runAfter(0, internal.sharedCoach.purgeAccount, args);
    return null;
  },
});
export const ensureActive = internalQuery({
  args: { runId: v.id("coachRuns") }, returns: v.boolean(),
  handler: async (ctx, { runId }) => {
    const userId = await owner(ctx);
    const run = await ctx.db.get(runId);
    const row = run ? await ctx.db.get(run.conversationId) : null;
    return Boolean(run && run.userId === userId && run.status === "running" && row && !row.deleted);
  },
});

export const state = query({
  args: { clientId: v.string() },
  returns: v.object({ scopeUserId: v.id("users"), deleted: v.boolean(), running: v.boolean(), pending: v.union(sharedMessageValidator, v.null()), error: v.union(v.string(), v.null()) }),
  handler: async (ctx, args) => {
    const userId = await owner(ctx);
    const row = await conversation(ctx, userId, args.clientId);
    const run = row && !row.deleted && row.activeRunId ? await ctx.db.get(row.activeRunId) : null;
    return { scopeUserId: userId, deleted: row?.deleted ?? false, running: run?.status === "running", pending: run?.status === "running" ? run.snapshot ?? null : null, error: run?.error ?? null };
  },
});

export const claim = internalMutation({
  args: { runId: v.id("coachRuns") }, returns: v.boolean(),
  handler: async (ctx, { runId }) => {
    const run = await ctx.db.get(runId);
    const row = run ? await ctx.db.get(run.conversationId) : null;
    if (!run || run.workerClaimed || run.status !== "running" || !row || row.deleted || !await ctx.db.get(run.userId)) return false;
    await ctx.db.patch(runId, { workerClaimed: true });
    return true;
  },
});
export const workerActive = internalQuery({
  args: { runId: v.id("coachRuns") }, returns: v.boolean(),
  handler: async (ctx, { runId }) => {
    const run = await ctx.db.get(runId);
    const row = run ? await ctx.db.get(run.conversationId) : null;
    return Boolean(run && run.status === "running" && row && !row.deleted && await ctx.db.get(run.userId));
  },
});
export const workerInput = internalQuery({
  args: { runId: v.id("coachRuns") },
  returns: v.union(v.null(), v.object({ userId: v.id("users"), clientId: v.string(), model: v.string(), message: v.string(),
    context: v.optional(v.string()), timeZone: v.optional(v.string()), snapshot: sharedMessageValidator,
    history: v.array(v.object({ role: v.union(v.literal("user"), v.literal("assistant")), content: v.string() })) })),
  handler: async (ctx, { runId }) => {
    const run = await ctx.db.get(runId);
    const row = run ? await ctx.db.get(run.conversationId) : null;
    if (!run || !run.workerClaimed || run.status !== "running" || !row || row.deleted || !run.snapshot || !await ctx.db.get(run.userId)) return null;
    const docs = await ctx.runQuery(components.agent.messages.getMessagesByIds, { messageIds: [run.promptMessageId] });
    const prompt = decodeMessage(docs[0] ?? null);
    if (!prompt) throw new Error("Coach prompt is missing.");
    const recent = await listMessages(ctx, components.agent, { threadId: row.agentThreadId, paginationOpts: { cursor: null, numItems: 31 } });
    return { userId: run.userId, clientId: row.clientId, model: run.model, message: prompt.content, snapshot: run.snapshot, context: run.context, timeZone: run.timeZone,
      history: recent.page.filter(m => m._id !== run.promptMessageId).map(decodeMessage).filter((m): m is Message => m !== null).reverse().slice(-30).map(m => ({ role: m.role, content: m.content })) };
  },
});
export const watch = internalQuery({
  args: { runId: v.id("coachRuns") }, returns: v.object({ status: sharedRunStatus, snapshot: v.union(sharedMessageValidator, v.null()), error: v.union(v.string(), v.null()) }),
  handler: async (ctx, { runId }) => {
    const userId = await owner(ctx);
    const run = await ctx.db.get(runId);
    const row = run ? await ctx.db.get(run.conversationId) : null;
    if (!run || run.userId !== userId || !row || row.deleted) return { status: "cancelled" as const, snapshot: null, error: "This chat was stopped or deleted." };
    const docs = run.assistantMessageId ? await ctx.runQuery(components.agent.messages.getMessagesByIds, { messageIds: [run.assistantMessageId] }) : [];
    return { status: run.status, snapshot: run.snapshot ?? decodeMessage(docs[0] ?? null), error: run.error ?? null };
  },
});
