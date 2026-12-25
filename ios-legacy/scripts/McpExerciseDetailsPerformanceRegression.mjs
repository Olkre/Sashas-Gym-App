import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const source = fs.readFileSync("convex/mcp.ts", "utf8");
const identityStart = source.indexOf("function userIdFromSubject");
const helpers = source.slice(source.indexOf("function appLink"), source.indexOf("\n}", identityStart) + 2);
const resolution = source.slice(source.indexOf("function normalizedSearch"), source.indexOf("export const exercises ="));
const details = source.slice(source.indexOf("export const exerciseDetails ="), source.indexOf("export const exerciseProgress =")).replace("export const", "const");
const sandbox = { query: (definition) => definition, mcpCallerValidator: {}, v: new Proxy({}, { get: () => () => ({}) }) };
vm.createContext(sandbox);
vm.runInContext(stripTypeScriptTypes(`${helpers}\n${resolution}\n${details}\nglobalThis.details = exerciseDetails; globalThis.rank = rankExerciseMatches;`), sandbox);

const tables = {
  users: [{ _id: "me" }, { _id: "other" }],
  exercises: [
    { _id: "bench", name: "Smith Bench Press", exerciseType: "smith", description: "Bench description", isArchived: false },
    ...Array.from({ length: 100 }, (_, i) => ({ _id: `variation-${i}`, name: `Smith Bench Press Variation ${i}`, exerciseType: "smith", isArchived: false })),
    { _id: "old", name: "Old Bench", exerciseType: "smith", isArchived: true },
  ],
  exerciseMuscleActivations: [
    { exerciseId: "bench", muscleGroupId: "pecs", activationPercent: 100 },
    { exerciseId: "bench", muscleGroupId: "triceps", activationPercent: 60 },
    { exerciseId: "bench", muscleGroupId: "missing", activationPercent: 10 },
  ],
  muscleGroups: [{ _id: "pecs", name: "Pecs", categoryId: "upper" }, { _id: "triceps", name: "Triceps", categoryId: "upper" }, ...Array.from({ length: 100 }, (_, i) => ({ _id: `muscle-${i}`, name: `Unused muscle ${i}` }))],
  muscleGroupCategories: [{ _id: "upper", name: "Upper body" }, ...Array.from({ length: 100 }, (_, i) => ({ _id: `category-${i}`, name: `Unused category ${i}` }))],
  gymSessions: [
    { _id: "own", userId: "me", status: "completed", startedAt: 1000 },
    { _id: "foreign", userId: "other", status: "completed", startedAt: 2000 },
  ],
  sessionExercises: [{ _id: "se-own", sessionId: "own", exerciseId: "bench" }],
  exerciseSets: [{ _id: "set-own", sessionExerciseId: "se-own" }],
};
const reads = [];
const db = {
  get: async (id) => { reads.push({ get: id }); return Object.values(tables).flat().find((row) => row._id === id) ?? null; },
  query: (table) => {
    const predicates = [];
    let index;
    const rows = () => (tables[table] ?? []).filter((row) => predicates.every((predicate) => predicate(row)));
    const chain = {
      withIndex: (name, configure) => {
        index = name;
        const bounds = { eq: (key, value) => { predicates.push((row) => row[key] === value); return bounds; } };
        configure?.(bounds);
        return chain;
      },
      collect: async () => { const result = rows(); reads.push({ table, index, count: result.length }); return result; },
      take: async (n) => { const result = rows().slice(0, n); reads.push({ table, index, count: result.length }); return result; },
    };
    return chain;
  },
};
const args = { caller: { subject: "me|mcp" }, exerciseName: "smith bench press" };
const result = await sandbox.details.handler({ db }, args);
assert.equal(result.id, "bench");
assert.equal(result.link, "https://sgym.fyi/app/exercises/bench");
assert.deepEqual(Array.from(result.muscles, (m) => [m.muscle, m.category, m.activationPercent]), [["Pecs", "Upper body", 100], ["Triceps", "Upper body", 60]]);
const historyReads = reads.filter((r) => ["sessionExercises", "exerciseSets", "gymSessions"].includes(r.table) || ["own", "foreign"].includes(r.get));
console.log(`Unique-name history operations: ${historyReads.length}; taxonomy scans: ${reads.filter((r) => ["muscleGroups", "muscleGroupCategories"].includes(r.table)).length}`);
assert.equal(historyReads.length, 0, "A unique name match must not read workout history");
assert(!reads.some((r) => ["muscleGroups", "muscleGroupCategories"].includes(r.table)), "Muscle details must fetch only referenced records");
assert.equal(reads.filter((r) => r.get === "upper").length, 1, "Shared categories are fetched once");
reads.length = 0;
await sandbox.details.handler({ db }, { ...args, exerciseName: "Smith Bench Press" });
assert(!reads.some((r) => r.table === "exercises" && r.index === undefined));
assert.equal(await sandbox.details.handler({ db }, { ...args, caller: { subject: "" } }), null);
assert.equal(await sandbox.details.handler({ db }, { ...args, caller: { subject: "deleted|mcp" } }), null);
assert.notEqual((await sandbox.details.handler({ db }, { ...args, exerciseName: "Old Bench" }))?.id, "old");
assert.equal(await sandbox.details.handler({ db }, { ...args, exerciseName: "zzzzzzzzzzzzzzzz" }), null);

// Equal lexical matches still prefer this user's history, never a different user's.
const duplicates = [
  { _id: "duplicate-a", name: "Cable Curl", exerciseType: "cable", isArchived: false },
  { _id: "duplicate-b", name: "Cable Curl", exerciseType: "cable", isArchived: false },
];
tables.exercises.push(...duplicates);
tables.sessionExercises.push({ _id: "se-foreign", sessionId: "foreign", exerciseId: "duplicate-a" }, { _id: "se-duplicate-own", sessionId: "own", exerciseId: "duplicate-b" });
tables.exerciseSets.push({ _id: "set-duplicate", sessionExerciseId: "se-duplicate-own" });
assert.equal((await sandbox.details.handler({ db }, { ...args, exerciseName: "Cable Curl" })).id, "duplicate-b");
const tied = await sandbox.rank({ db }, "me", "cable curl", tables.exercises, 2, 0.5);
assert.deepEqual(Array.from(tied, (row) => row.exercise._id), ["duplicate-b", "duplicate-a"]);
reads.length = 0;
const ranked = await sandbox.rank({ db }, "me", "smith bench press", tables.exercises, 1, 0.5);
assert.equal(ranked[0].exercise._id, "bench");
assert.equal(ranked[0].usage.sessionCount, 1);
assert.equal(reads.filter((row) => row.table === "sessionExercises").length, 1, "Search only calculates usage for candidates that can reach the result");
console.log("MCP exercise details performance regression passed: unique names skip history, targeted muscles, shared categories, owned tie-breaking, and auth.");
