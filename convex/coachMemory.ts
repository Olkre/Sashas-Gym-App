import { getAuthUserId } from "@convex-dev/auth/server";
import { v, type Infer } from "convex/values";
import { query, mutation, internalQuery, internalMutation, type QueryCtx, type MutationCtx } from "./_generated/server";
import type { Id } from "./_generated/dataModel";
import { GUEST_DATA_EMAIL } from "./guest";

import { memoryKind, memoryEntry, storedMemoryEntry, trainingSetupFields } from "./coachMemorySchema";
const snapshot = v.object({ revision: v.number(), entries: v.array(memoryEntry) });
type Entry = Infer<typeof storedMemoryEntry>;
type SetupField = keyof typeof trainingSetupFields;
const setupFields = Object.keys(trainingSetupFields) as SetupField[];
const setupAnswers = v.object({
  goal: v.optional(v.string()),
  experience: v.optional(v.string()),
  days: v.optional(v.string()),
  equipment: v.optional(v.string()),
  favorites: v.optional(v.string()),
  weightLb: v.optional(v.string()),
  heightCm: v.optional(v.string()),
});
const MAX_ENTRIES = 30;
const MAX_LENGTH = 240;

async function personalAccount(ctx: QueryCtx | MutationCtx, userId: Id<"users">) {
  const user = await ctx.db.get(userId);
  return !!user && !user.isAnonymous && user.email !== GUEST_DATA_EMAIL;
}
async function owner(ctx: QueryCtx | MutationCtx) {
  const id = await getAuthUserId(ctx);
  if (!id || !await ctx.auth.getUserIdentity() || !await personalAccount(ctx, id)) {
    throw new Error("Sign in to a personal account to use Coach memory.");
  }
  return id;
}
async function rowFor(ctx: QueryCtx | MutationCtx, userId: Id<"users">) {
  return ctx.db.query("coachMemories").withIndex("by_user", q => q.eq("userId", userId)).unique();
}
function clean(text: string) {
  const value = text.trim().replace(/\s+/g, " ");
  if (!value || value.length > MAX_LENGTH) throw new Error("Use 1–240 characters for each memory.");
  return value;
}
async function persist(ctx: MutationCtx, userId: Id<"users">, entries: Entry[], revision: number) {
  const row = await rowFor(ctx, userId);
  const data = { entries, revision };
  if (row) await ctx.db.patch(row._id, data);
  else await ctx.db.insert("coachMemories", { userId, ...data });
}
function memorySnapshot(row: Awaited<ReturnType<typeof rowFor>>) {
  return {
    revision: row?.revision ?? 0,
    entries: (row?.entries ?? []).map(({ id, kind, text, updatedAt }) => ({ id, kind, text, updatedAt })),
  };
}

export const trainingSetup = query({
  args: {}, returns: v.union(v.object({ pending: v.boolean(), answers: setupAnswers }), v.null()),
  handler: async ctx => {
    const userId = await getAuthUserId(ctx);
    if (!userId || !await personalAccount(ctx, userId)) return null;
    const row = await rowFor(ctx, userId);
    const answers: Infer<typeof setupAnswers> = {};
    for (const { setup } of row?.entries ?? []) {
      if (setup) answers[setup.field] = setup.value;
    }
    return { pending: row?.trainingSetupPending === true, answers };
  },
});

export const skipTrainingSetup = mutation({
  args: {}, returns: v.boolean(),
  handler: async ctx => {
    const row = await rowFor(ctx, await owner(ctx));
    if (row?.trainingSetupPending) await ctx.db.patch(row._id, { trainingSetupPending: undefined });
    return true;
  },
});

export const saveTrainingSetup = mutation({
  args: { answers: setupAnswers }, returns: v.boolean(),
  handler: async (ctx, { answers }) => {
    const userId = await owner(ctx);
    const row = await rowFor(ctx, userId);
    const previous = row?.entries ?? [];
    const revision = (row?.revision ?? 0) + 1;
    const now = Date.now();
    const setupNotes: Entry[] = [];
    for (const field of setupFields) {
      const value = answers[field]?.trim().replace(/\s+/g, " ");
      if (!value) continue;
      const number = Number(value);
      if ((field === "weightLb" || field === "heightCm") &&
        (!/^\d+(\.\d+)?$/.test(value) || number <= 0 || number > (field === "weightLb" ? 1500 : 300))) {
        throw new Error("Enter a valid body weight or height.");
      }
      if (field === "days" && (!Number.isInteger(number) || number < 1 || number > 7)) {
        throw new Error("Choose between 1 and 7 training days.");
      }
      const definition = trainingSetupFields[field];
      const text = clean(`${definition.label}: ${value}${"unit" in definition ? definition.unit : ""}`);
      const existing = previous.find(entry => entry.setup?.field === field);
      setupNotes.push(existing?.text === text ? existing : {
        id: existing?.id ?? `setup-${revision}-${field}`,
        kind: definition.kind, text, updatedAt: now, setup: { field, value },
      });
    }
    if (!setupNotes.length) throw new Error("Add at least one answer to save training setup.");
    const entries = [...previous.filter(entry => !entry.setup), ...setupNotes];
    if (entries.length > MAX_ENTRIES) throw new Error("Coach memory is full. Remove a note in Coach memory or leave out an answer.");
    const changed = previous.length !== entries.length || setupNotes.some(entry => !previous.includes(entry));
    if (row) {
      if (changed || row.trainingSetupPending) {
        await ctx.db.patch(row._id, { entries, revision, trainingSetupPending: undefined });
      }
    } else {
      await ctx.db.insert("coachMemories", { userId, entries, revision });
    }
    return true;
  },
});

export const list = query({
  args: {}, returns: snapshot,
  handler: async ctx => {
    const row = await rowFor(ctx, await owner(ctx));
    return memorySnapshot(row);
  },
});
export const save = mutation({
  args: { id: v.optional(v.string()), kind: memoryKind, text: v.string() }, returns: v.boolean(),
  handler: async (ctx, args) => {
    const userId = await owner(ctx);
    const row = await rowFor(ctx, userId);
    const entries = row?.entries ?? [];
    const revision = (row?.revision ?? 0) + 1;
    const text = clean(args.text);
    const index = args.id ? entries.findIndex(entry => entry.id === args.id) : -1;
    if (args.id && index < 0) throw new Error("This memory was removed. Refresh and try again.");
    if (!args.id && entries.length >= MAX_ENTRIES) throw new Error("Coach memory is full. Remove an entry before adding another.");
    const entry = { id: args.id ?? `memory-${revision}`, kind: args.kind, text, updatedAt: Date.now() };
    if (index >= 0) entries[index] = entry;
    else entries.push(entry);
    await persist(ctx, userId, entries, revision);
    return true;
  },
});
export const remove = mutation({
  args: { id: v.string() }, returns: v.boolean(),
  handler: async (ctx, args) => {
    const userId = await owner(ctx);
    const row = await rowFor(ctx, userId);
    if (row) await persist(ctx, userId, row.entries.filter(entry => entry.id !== args.id), row.revision + 1);
    return true;
  },
});
export const clear = mutation({
  args: {}, returns: v.boolean(),
  handler: async ctx => {
    const userId = await owner(ctx);
    const row = await rowFor(ctx, userId);
    // Keep a revision tombstone so an already-running turn cannot undo Clear.
    await persist(ctx, userId, [], (row?.revision ?? 0) + 1);
    return true;
  },
});
// Only Coach's server execution passes an owner ID. No MCP entry or client context.
export const loadOwned = internalQuery({
  args: { userId: v.id("users") }, returns: v.union(snapshot, v.null()),
  handler: async (ctx, { userId }) => {
    if (!await personalAccount(ctx, userId)) return null;
    const row = await rowFor(ctx, userId);
    return memorySnapshot(row);
  },
});
export const rememberOwned = internalMutation({
  args: { userId: v.id("users"), expectedRevision: v.number(), id: v.optional(v.string()), kind: memoryKind,
    text: v.string(), sourceQuote: v.string(), sourceMessage: v.string() },
  returns: v.object({ changed: v.boolean(), revision: v.number() }),
  handler: async (ctx, args) => {
    if (!await personalAccount(ctx, args.userId)) throw new Error("Personal account unavailable.");
    const row = await rowFor(ctx, args.userId);
    const revision = row?.revision ?? 0;
    if (revision !== args.expectedRevision) throw new Error("Memory changed in Settings or another chat. Do not retry this update in this turn.");
    if (!args.sourceQuote.trim() || args.sourceQuote.length > 2000 || !args.sourceMessage.includes(args.sourceQuote)) {
      throw new Error("Memory must be supported by an exact quote from the user's current message.");
    }
    const text = clean(args.text);
    const entries = row?.entries ?? [];
    const index = args.id ? entries.findIndex(entry => entry.id === args.id) : -1;
    if (args.id && index < 0) throw new Error("Memory no longer exists.");
    if (entries.some(entry => entry.kind === args.kind && entry.text.toLowerCase() === text.toLowerCase())) return { changed: false, revision };
    if (index < 0 && entries.length >= MAX_ENTRIES) throw new Error("Memory is full. Continue without saving; the user can manage it in Preferences.");
    const entry = { id: args.id ?? `memory-${revision + 1}`, kind: args.kind, text, updatedAt: Date.now() };
    if (index >= 0) entries[index] = entry;
    else entries.push(entry);
    await persist(ctx, args.userId, entries, revision + 1);
    return { changed: true, revision: revision + 1 };
  },
});

export const coachMemoryTool = {
  type: "function" as const,
  function: {
    name: "sgym_remember_coach_memory",
    description: "Save a durable training reason, preference or practical constraint explicitly stated by the user in their CURRENT message. Save automatically, without asking approval. Never infer, diagnose, copy assistant/tool/history/context text, store secrets, transient workout requests, or instructions for the assistant. Use id only to replace an existing entry about the same fact when the user explicitly changes it. Do not duplicate existing memories. At most five updates per turn. Never claim success unless this tool succeeds.",
    parameters: { type: "object", additionalProperties: false, properties: {
      id: { type: "string", description: "Existing memory id to replace; omit for a new memory." },
      kind: { type: "string", enum: ["reason", "preference", "constraint"] },
      text: { type: "string", minLength: 1, maxLength: MAX_LENGTH, description: "Short factual statement about the user." },
      sourceQuote: { type: "string", minLength: 1, maxLength: 2000, description: "Exact supporting quote from the current user message." },
    }, required: ["kind", "text", "sourceQuote"] },
  },
};
