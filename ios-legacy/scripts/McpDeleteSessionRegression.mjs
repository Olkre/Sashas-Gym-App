import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const sessions = fs.readFileSync("convex/sessions.ts", "utf8");
const mcp = fs.readFileSync("convex/mcp.ts", "utf8");
const catalog = fs.readFileSync("convex/mcpCatalog.ts", "utf8");
const users = fs.readFileSync("convex/users.ts", "utf8");
const context = {
  v: new Proxy({}, { get: () => () => ({}) }),
  mutation: definition => definition,
  internalMutation: definition => definition,
  getAuthUserId: async ctx => ctx.authUserId ?? null,
  userIdFromSubject: subject => subject.split("|")[0] || null,
  mcpCallerValidator: {},
  deleteSessionInvites: async (ctx, sessionId) => {
    for (const index of ["hostSessionId", "friendSessionId"]) {
      const invites = await ctx.db.query("sessionInvites").withIndex("unused", q => q.eq(index, sessionId)).take(100);
      for (const invite of invites) await ctx.db.delete(invite._id);
    }
  },
};
vm.createContext(context);
const deletion = sessions.slice(sessions.indexOf("export async function deleteSessionForUser"), sessions.indexOf("export const setSessionRestTimer"));
const handler = mcp.slice(mcp.indexOf("export const deleteSession ="), mcp.indexOf("export const sessionDetails ="));
const purge = users.slice(users.indexOf("    // Account deletion must also erase"), users.indexOf("    const profiles =", users.indexOf("    // Account deletion must also erase")));
vm.runInContext(stripTypeScriptTypes(deletion.replaceAll("export ", "").replace("const deleteSession =", "const appDeleteSession =") + handler.replaceAll("export ", "") + `\nglobalThis.handlers = { deleteSession, appDeleteSession, purge: async (ctx, userId) => { ${purge} } };`), context);

function database() {
  const session = { _id: "workout", _creationTime: 1, userId: "owner", status: "completed", title: "Push", notes: "Keep me", startedAt: 1, endedAt: 2, createdAt: 1, updatedAt: 2, imageStorageId: "photo" };
  const tables = {
    users: [{ _id: "owner" }, { _id: "other" }],
    gymSessions: [session, { ...session, _id: "partner", userId: "other", imageStorageId: "partnerPhoto" }],
    sessionExercises: [{ _id: "exercise", _creationTime: 1, sessionId: "workout", exerciseId: "bench", order: 1, notes: "Slow", createdAt: 1, updatedAt: 2 }],
    exerciseSets: [{ _id: "set", _creationTime: 1, sessionId: "workout", sessionExerciseId: "exercise", order: 1, metrics: { kind: "strength", reps: 8, weightLb: 135 }, notes: "Good", createdAt: 1, updatedAt: 2 }],
    sessionInvites: [{ _id: "invite", hostSessionId: "workout", friendSessionId: "partner" }],
    exerciseRecommendationCaches: [{ _id: "cache", userId: "owner", sessions: [{ sessionId: "workout" }, { sessionId: "keep" }] }],
    recentlyDeletedSessions: [],
  };
  const events = [];
  const storageDeletes = [];
  const ctx = {
    authUserId: "owner", tables, events, storageDeletes,
    storage: { delete: async id => storageDeletes.push(id) },
    db: {
      get: async id => Object.values(tables).flat().find(row => row._id === id) ?? null,
      insert: async (table, doc) => {
        events.push(`insert:${table}`);
        if (ctx.failBackup) throw new Error("Backup failed");
        const id = `backup${tables[table].length}`;
        tables[table].push(structuredClone({ _id: id, ...doc }));
        return id;
      },
      delete: async id => {
        events.push(`delete:${id}`);
        for (const [table, rows] of Object.entries(tables)) tables[table] = rows.filter(row => row._id !== id);
      },
      patch: async (id, patch) => Object.assign(await ctx.db.get(id), structuredClone(patch)),
      query: table => {
        const matches = [];
        const chain = {
          withIndex: (_name, configure) => {
            const q = { eq: (key, value) => { matches.push(row => row[key] === value); return q; } };
            configure(q); return chain;
          },
          take: async limit => tables[table].filter(row => matches.every(fn => fn(row))).slice(0, limit),
          unique: async () => (await chain.take(1))[0] ?? null,
        };
        return chain;
      },
    },
  };
  return ctx;
}
const invoke = (ctx, subject = "owner|token", sessionId = "workout") => context.handlers.deleteSession.handler(ctx, { caller: { subject }, sessionId });
for (const [subject, sessionId, error] of [["", "workout", /Unauthorized/], ["missing", "workout", /Unauthorized/], ["other", "workout", /Session not found/], ["owner", "missing", /Session not found/]]) {
  const ctx = database();
  await assert.rejects(() => invoke(ctx, subject, sessionId), error);
  assert.equal(ctx.events.length, 0, "Rejected callers must write nothing");
}
for (const status of ["completed", "active", "cancelled"]) {
  const ctx = database();
  ctx.tables.gymSessions[0].status = status;
  const original = structuredClone({ session: ctx.tables.gymSessions[0], sessionExercises: ctx.tables.sessionExercises, exerciseSets: ctx.tables.exerciseSets });
  const result = await invoke(ctx);
  assert.equal(result.ok, true);
  assert.equal(result.backupId, "backup0");
  const backup = ctx.tables.recentlyDeletedSessions[0];
  for (const key of Object.keys(original)) assert.deepEqual(backup[key], original[key]);
  assert.equal(backup.userId, "owner");
  assert.equal(backup.originalSessionId, "workout");
  assert.equal(typeof backup.deletedAt, "number");
  assert.equal(ctx.events[0], "insert:recentlyDeletedSessions", "Back up before removing any rows");
  assert.deepEqual(ctx.tables.gymSessions.map(row => row._id), ["partner"]);
  assert.equal(ctx.tables.sessionExercises.length, 0);
  assert.equal(ctx.tables.exerciseSets.length, 0);
  assert.equal(ctx.tables.sessionInvites.length, 0);
  assert.deepEqual(ctx.tables.exerciseRecommendationCaches[0].sessions, [{ sessionId: "keep" }]);
  assert.deepEqual(ctx.storageDeletes, [], "Retain backup photo");
  await assert.rejects(() => invoke(ctx), /Session not found/);
  assert.equal(ctx.tables.recentlyDeletedSessions.length, 1, "Retry cannot duplicate backup");
  ctx.tables.recentlyDeletedSessions.push({ _id: "otherBackup", userId: "other", session: { imageStorageId: "otherPhoto" } });
  await context.handlers.purge(ctx, "owner");
  assert.deepEqual(ctx.tables.recentlyDeletedSessions.map(row => row._id), ["otherBackup"]);
  assert.deepEqual(ctx.storageDeletes, ["photo"], "Account deletion purges retained photo");
}
{
  const ctx = database(); ctx.failBackup = true;
  const before = JSON.stringify(ctx.tables);
  await assert.rejects(() => invoke(ctx), /Backup failed/);
  assert.equal(JSON.stringify(ctx.tables), before, "Backup failure preserves all live data");
}
{
  const ctx = database();
  ctx.tables.exerciseSets = Array.from({ length: 5001 }, (_, i) => ({ _id: `set${i}`, sessionId: "workout" }));
  await assert.rejects(() => invoke(ctx), /too large/);
  assert.equal(ctx.events.length, 0, "Oversized session cannot be partially deleted");
}
{
  const ctx = database();
  await context.handlers.appDeleteSession.handler(ctx, { sessionId: "workout" });
  assert.equal(ctx.tables.recentlyDeletedSessions.length, 1, "App deletion also backs up");
}
assert.match(catalog, /name: "sgym_delete_session"[\s\S]*?fn: internal\.mcp\.deleteSession/);
assert.match(handler, /deleteSession = internalMutation/, "Untrusted clients cannot inject a caller");
assert.match(catalog, /name: "sgym_delete_session"[\s\S]*?identityArg: "caller"[\s\S]*?destructiveHint: true/);
console.log("PASS: MCP/app session deletion, ownership, backups, photos, partner isolation, cache cleanup, failure, limits, and account purge");
