import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const source = fs.readFileSync("convex/mcp.ts", "utf8");
const helpers = source.slice(source.indexOf("function appLink"), source.indexOf("\n}", source.indexOf("function userIdFromSubject")) + 2);
const resolution = source.slice(source.indexOf("function normalizedSearch"), source.indexOf("export const exercises ="));
const querySource = source.slice(source.indexOf("export const exerciseProgress ="), source.indexOf("export const trainingLoad =")).replace("export const", "const");
const sandbox = { query: (q) => q, mcpCallerValidator: {}, v: new Proxy({}, { get: () => () => ({}) }) };
vm.createContext(sandbox);
vm.runInContext(stripTypeScriptTypes(`${helpers}\n${resolution}\n${querySource}\nglobalThis.progress = exerciseProgress;`), sandbox);

const now = Date.now();
const tables = {
  users: [{ _id: "me" }, { _id: "other" }],
  exercises: [{ _id: "bench", name: "Smith Bench Press", exerciseType: "smith", isArchived: false }, { _id: "archived", name: "Old Bench", exerciseType: "smith", isArchived: true }],
  gymSessions: [
    { _id: "old", userId: "me", status: "completed", startedAt: now - 3 * 86400000 },
    { _id: "new", userId: "me", status: "completed", startedAt: now - 86400000 },
    { _id: "active", userId: "me", status: "active", startedAt: now },
    ...Array.from({ length: 100 }, (_, i) => ({ _id: `foreign-${i}`, userId: "other", status: "completed", startedAt: now })),
  ],
  exerciseMuscleActivations: [], muscleGroups: [], muscleGroupCategories: [],
};
tables.sessionExercises = tables.gymSessions.map((s) => ({ _id: `se-${s._id}`, sessionId: s._id, exerciseId: "bench" }));
tables.exerciseSets = tables.sessionExercises.map((se) => ({ sessionExerciseId: se._id, order: 0, metrics: { kind: "strength", reps: 5, weightLb: se.sessionId === "old" ? 100 : 150 } }));
const reads = [];
const db = {
  get: async (id) => Object.values(tables).flat().find((r) => r._id === id) ?? null,
  query: (table) => {
    const predicates = [];
    let indexName;
    let descending = false;
    const chain = {
      withIndex: (index, configure) => {
        indexName = index;
        if (table === "sessionExercises") assert.notEqual(index, "by_exercise", "The fast path must not calculate candidate usage");
        const bounds = {
          eq: (k, v) => { predicates.push((r) => r[k] === v); return bounds; },
          gte: (k, v) => { predicates.push((r) => r[k] >= v); return bounds; },
          lt: (k, v) => { predicates.push((r) => r[k] < v); return bounds; },
        };
        configure?.(bounds);
        return chain;
      },
      order: (direction) => { descending = direction === "desc"; return chain; },
      collect: async () => {
        const rows = (tables[table] ?? []).filter((r) => predicates.every((f) => f(r)));
        reads.push({ table, indexName, count: rows.length });
        if (table === "exercises") assert(predicates.length, "Canonical names must not scan the catalog");
        return rows.sort((a, b) => descending ? (b.startedAt ?? b.order) - (a.startedAt ?? a.order) : (a.startedAt ?? a.order) - (b.startedAt ?? b.order));
      },
      take: async (n) => (await chain.collect()).slice(0, n),
    };
    return chain;
  },
};
const args = { caller: { subject: "me|mcp" }, exerciseName: "Smith Bench Press", days: 365 };
const named = await sandbox.progress.handler({ db }, args);
assert.equal(named.summary.sessions, 2);
assert.equal(named.exercise.link, "https://sgym.fyi/app/exercises/bench");
assert.equal(named.history[0].link, "https://sgym.fyi/app/sessions/new");
assert.equal(named.summary.totalVolumeLb, 1250);
assert.equal(named.bestStrengthSet.weightLb, 150);
assert.deepEqual(Array.from(named.history, (row) => row.sessionId), ["new", "old"]);
assert.equal(reads.find((r) => r.table === "exercises").count, 1);
assert.equal(reads.find((r) => r.table === "gymSessions").count, 2, "Other users and active sessions are excluded by the index");
reads.length = 0;
const byId = await sandbox.progress.handler({ db }, { ...args, exerciseName: "Old display name", exerciseId: "bench", limit: 1 });
assert.equal(byId.exercise.name, "Smith Bench Press");
assert.equal(byId.history.length, 1);
assert.equal(byId.coverage.matchingSessions, 2);
assert.equal(byId.coverage.truncated, true);
assert(!reads.some((r) => r.table === "exercises"), "Resolved IDs skip all exercise searches");
assert.equal(await sandbox.progress.handler({ db }, { ...args, exerciseId: "archived" }), null);
assert.equal(await sandbox.progress.handler({ db }, { ...args, exerciseId: "missing" }), null);
assert.equal(await sandbox.progress.handler({ db }, { ...args, caller: { subject: "" } }), null);
assert.equal(await sandbox.progress.handler({ db }, { ...args, caller: { subject: "deleted|mcp" } }), null);
await assert.rejects(() => sandbox.progress.handler({ db }, { ...args, exerciseId: "bench", days: -1 }), /positive/);
console.log("MCP progress fast-path regression passed: exact indexed lookup, stable IDs, archived/missing exercises, owned history, coverage, and argument validation.");
