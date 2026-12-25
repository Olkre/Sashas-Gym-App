import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const source = fs.readFileSync("convex/mcp.ts", "utf8");
const catalog = fs.readFileSync("convex/mcpCatalog.ts", "utf8");
assert.match(catalog, /fn: internal\.mcp\.workoutRecommendation/);
assert.match(source, /export const workoutRecommendation = internalQuery\(/, "Caller identities must only enter through the authenticated gateway/coach");
const identityStart = source.indexOf("function userIdFromSubject");
const helpers = source.slice(source.indexOf("function appLink"), source.indexOf("\n}", identityStart) + 2);
const implementation = source.slice(source.indexOf("const RECOMMENDATION_WINDOW_DAYS"), source.indexOf("/** Shared data provider")).replace("export const", "const");
const now = Date.now();
const day = 86400000;
const sandbox = {
  Date: class extends Date { static now() { return now; } },
  internalQuery: (definition) => definition,
  mcpCallerValidator: {},
  v: new Proxy({}, { get: () => () => ({}) }),
};
vm.createContext(sandbox);
vm.runInContext(stripTypeScriptTypes(`${helpers}\n${implementation}\nglobalThis.recommend = workoutRecommendation;`), sandbox);

function fixture() {
  return {
    users: [{ _id: "me" }, { _id: "other" }],
    muscleGroupCategories: [{ _id: "chest", name: "Chest", order: 0, goalSetsPerWeek: 10 }, { _id: "arms", name: "Arms", order: 1, goalSetsPerWeek: 10 }],
    muscleGroups: [{ _id: "pecs", categoryId: "chest" }, { _id: "triceps", categoryId: "arms" }],
    userGoals: [],
    exercises: [{ _id: "bench", name: "Bench", exerciseType: "barbell", isArchived: false }],
    exerciseMuscleActivations: [{ exerciseId: "bench", muscleGroupId: "pecs", activationPercent: 100 }, { exerciseId: "bench", muscleGroupId: "triceps", activationPercent: 60 }],
    gymSessions: [], sessionExercises: [], exerciseSets: [],
  };
}
function log(tables, { id = "workout", exerciseId = "bench", userId = "me", days = 3, reps = [12, 8], weightLb = 100, status = "completed", metrics } = {}) {
  tables.gymSessions.push({ _id: id, userId, status, startedAt: now - days * day });
  tables.sessionExercises.push({ _id: `se-${id}`, sessionId: id, exerciseId });
  for (const [order, value] of (metrics ?? reps.map((rep) => ({ kind: "strength", reps: rep, weightLb }))).entries()) {
    tables.exerciseSets.push({ sessionId: id, sessionExerciseId: `se-${id}`, order, metrics: value });
  }
}
async function run(tables, subject = "me|mcp", options = {}) {
  const reads = [];
  const db = {
    get: async (id) => Object.values(tables).flat().find((row) => row._id === id) ?? null,
    query: (table) => {
      const predicates = [];
      let direction = "asc";
      let index;
      const chain = {
        withIndex: (name, configure) => {
          index = name;
          assert.notEqual(name, "by_exercise", "Recommendations must not read other users' exercise history");
          const bounds = {};
          for (const [op, compare] of Object.entries({ eq: (a, b) => a === b, gte: (a, b) => a >= b, lte: (a, b) => a <= b })) {
            bounds[op] = (key, value) => { predicates.push((row) => compare(row[key], value)); return bounds; };
          }
          configure?.(bounds);
          return chain;
        },
        order: (value) => { direction = value; return chain; },
        take: async (limit) => {
          assert(Number.isInteger(limit) && limit > 0);
          const rows = (tables[table] ?? []).filter((row) => predicates.every((predicate) => predicate(row)))
            .sort((a, b) => ((a.startedAt ?? a.order ?? 0) - (b.startedAt ?? b.order ?? 0)) * (direction === "desc" ? -1 : 1)).slice(0, limit);
          reads.push({ table, index, count: rows.length });
          return rows;
        },
      };
      return chain;
    },
  };
  const result = await sandbox.recommend.handler({ db }, { caller: { subject }, ...options });
  return { result, reads };
}

let tables = fixture();
log(tables);
log(tables, { id: "foreign", userId: "other", days: 0, weightLb: 999 });
log(tables, { id: "active", status: "active", days: 0 });
log(tables, { id: "cancelled", status: "cancelled", days: 0 });
log(tables, { id: "future", days: -1 });
log(tables, { id: "old", days: 91 });
log(tables, { id: "blank", days: 0, reps: [0], weightLb: 0 });
let { result, reads } = await run(tables);
assert.equal(result.plan.length, 1, "Overlapping muscle categories must not duplicate an exercise");
assert.equal(result.plan[0].suggestedWeightLb, 100, "One high-rep set must not trigger a load increase");
assert.equal(result.plan[0].suggestedReps, 9);
assert.equal(result.plan[0].link, "https://sgym.fyi/app/exercises/bench");
assert.equal(result.plan[0].suggestedSets, 2, "Preserve the logged set count");
assert.equal(result.focus.find((item) => item.name === "Chest").currentSets, 2);
assert.equal(result.completedSessionsAnalyzed, 2);
assert.equal(reads.filter((read) => read.table === "exerciseSets").length, 2, "Fetch each owned session's sets once");
assert.equal(reads.find((read) => read.table === "gymSessions").index, "by_user_status_started_at");
assert.equal((await run(tables, "")).result, null);
assert.equal((await run(tables, "deleted|mcp")).result, null);

tables = fixture();
log(tables, { reps: [12, 12] });
result = (await run(tables)).result;
assert.equal(result.plan[0].suggestedWeightLb, 105);
assert.equal(result.plan[0].suggestedReps, 8);

tables = fixture();
log(tables, { days: 1 });
result = (await run(tables)).result;
assert.equal(result.plan.length, 1, "Recent options remain available for the receiver to prioritize");
assert.equal(result.plan[0].trainedRecently, true);
assert(result.focus.every((item) => item.trainedRecently), "Flag primary and secondary category training");
assert.equal(result.plan[0].categoryActivations.length, 2);
assert.equal(result.plan[0].lastPerformance.length, 2);
assert.equal(result.plan[0].sessionCount, 1);

tables = fixture();
log(tables, { days: 2 });
assert.equal((await run(tables)).result.plan.length, 1, "The guard ends at exactly 48 hours");

for (const [type, metric, expected] of [["holds", "durationSeconds", 30], ["cardio", "durationMinutes", 15], ["activity", "durationMinutes", 15]]) {
  tables = fixture();
  tables.exercises[0].exerciseType = type;
  log(tables, { metrics: [{ kind: type, [metric]: expected }, { kind: type, [metric]: expected + 5 }] });
  const plan = (await run(tables)).result.plan[0];
  assert.equal(plan.suggestedReps, null);
  assert.equal(plan.suggestedWeightLb, null);
  assert.equal(plan[type === "holds" ? "suggestedDurationSeconds" : "suggestedDurationMinutes"], expected);
}

tables = fixture();
assert.equal((await run(tables)).result.plan[0].suggestedWeightLb, null, "No invented starting weight without logs");
tables.exercises[0].isArchived = true;
assert.equal((await run(tables)).result.plan.length, 0);

tables = fixture();
tables.userGoals.push({ userId: "me", goalType: "muscle", categoryId: "chest", isActive: true, targetValue: 0 }, { userId: "me", goalType: "muscle", categoryId: "arms", isActive: true, targetValue: 0 });
result = (await run(tables)).result;
assert.equal(result.focus.length, 2, "Return zero-target categories as evidence too");
assert(result.focus.every((item) => item.targetSets === 0));
assert.equal(result.plan.length, 1);

tables = fixture();
tables.exercises = Array.from({ length: 130 }, (_, i) => ({ _id: `option-${i}`, name: `Option ${i}`, exerciseType: "dumbbell", isArchived: false }));
tables.exerciseMuscleActivations = tables.exercises.map((exercise) => ({ exerciseId: exercise._id, muscleGroupId: "pecs", activationPercent: 100 }));
result = (await run(tables)).result;
assert.equal(result.plan.length, 100, "Return a broad default option set");
assert.equal(result.coverage.totalCandidates, 130);
assert.equal(result.coverage.truncated, true);
result = (await run(tables, "me|mcp", { maxExercises: 200 })).result;
assert.equal(result.plan.length, 130);
assert.equal(result.coverage.truncated, false);
assert.equal((await run(tables, "me|mcp", { maxExercises: 10 })).result.plan.length, 10);
for (const maxExercises of [0, -1, 201, 1.5, NaN]) {
  await assert.rejects(() => run(tables, "me|mcp", { maxExercises }), /maxExercises/);
}

tables = fixture();
for (let i = 0; i < 121; i++) log(tables, { id: `dense-${i}`, days: 3 });
await assert.rejects(() => run(tables), /read limit exceeded/);
tables = fixture();
tables.exercises = Array.from({ length: 1001 }, (_, i) => ({ _id: `exercise-${i}`, name: `Exercise ${i}`, isArchived: false }));
await assert.rejects(() => run(tables), /read limit exceeded/);
console.log("MCP recommendation regression passed: caller isolation, bounded reads, recovery, duplicate prevention, progressive overload, timed metrics, empty history, and archived exercises.");
