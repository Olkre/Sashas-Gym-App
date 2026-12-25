import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const source = fs.readFileSync("convex/sessions.ts", "utf8");
const client = fs.readFileSync("ios/FastGym/GymStore.swift", "utf8");
const context = {
  v: new Proxy({}, { get: () => () => ({}) }),
  mutation: definition => definition,
  getAuthUserId: async ctx => ctx.authUserId ?? null,
  deleteSessionInvites: async (ctx, id) => { ctx.invitesDeleted.push(id); },
};
vm.createContext(context);
const start = source.indexOf("export const cancelEmptySession =");
const end = source.indexOf("export const setSessionRestTimer =", start);
const mutation = source.slice(start, end).replace("export const cancelEmptySession =", "const cancelEmptySession =");
vm.runInContext(stripTypeScriptTypes(`${mutation}\nglobalThis.cancelEmptySession = cancelEmptySession;`), context);

function database({ owner = "owner", status = "active", exercises = [], sets = [] } = {}) {
  const rows = { gymSessions: [{ _id: "session", userId: owner, status }], sessionExercises: exercises, exerciseSets: sets };
  const ctx = { authUserId: "owner", rows, invitesDeleted: [], deleted: [] };
  ctx.db = {
    get: async id => rows.gymSessions.find(row => row._id === id) ?? null,
    delete: async id => { ctx.deleted.push(id); rows.gymSessions = rows.gymSessions.filter(row => row._id !== id); },
    query: table => {
      let sessionId;
      const chain = {
        withIndex: (_name, configure) => {
          const q = { eq: (_key, value) => { sessionId = value; return q; } };
          configure(q);
          return chain;
        },
        first: async () => rows[table].find(row => row.sessionId === sessionId) ?? null,
      };
      return chain;
    },
  };
  return ctx;
}

const cancel = (ctx, sessionId = "session") => context.cancelEmptySession.handler(ctx, { sessionId });
for (const [ctx, error] of [
  [database({ owner: "other" }), /Session not found/],
  [database({ status: "completed" }), /Only active workouts/],
  [database({ exercises: [{ sessionId: "session" }] }), /added exercises/],
  [database({ sets: [{ sessionId: "session" }] }), /added exercises/],
]) {
  await assert.rejects(() => cancel(ctx), error);
  assert.deepEqual(ctx.deleted, []);
}

const ctx = database();
assert.equal((await cancel(ctx)).ok, true);
assert.deepEqual(ctx.deleted, ["session"]);
assert.deepEqual(ctx.invitesDeleted, ["session"]);
assert.equal((await cancel(ctx)).ok, true, "Retry after cancellation is safe");
assert.match(client, /sessions:cancelEmptySession/);
console.log("PASS: empty active session cancellation enforces ownership and emptiness, deletes without completing, and safely retries");
