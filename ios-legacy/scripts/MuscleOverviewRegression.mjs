import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const now = Date.parse("2026-10-08T18:00:00.000Z");
const day = 24 * 60 * 60 * 1000;

class FixedDate extends Date {
  static now() {
    return now;
  }
}

function loadSource(path) {
  const source = fs
    .readFileSync(path, "utf8")
    .replace(/^import[\s\S]*?;\n/gm, "")
    .replace(/^export const /gm, "const ")
    .replace(/^export async function /gm, "async function ")
    .replace(/^export function /gm, "function ")
    .replace(/^export type /gm, "type ");
  return stripTypeScriptTypes(source);
}

const overviewContext = { console };
vm.createContext(overviewContext);
vm.runInContext(
  `${loadSource("convex/muscleOverview.ts")}\nglobalThis.overview = { buildMuscleOverview, isCountableSetMetrics, clampMuscleOverviewDays, clampDirectSetThreshold, muscleIdsWithPositiveActivation };`,
  overviewContext,
);
const overview = overviewContext.overview;

const mcpContext = {
  Date: FixedDate,
  console,
  api: { mcp: {} },
  components: { mcpGateway: {} },
  internal: {},
  query: (definition) => definition,
  mutation: (definition) => definition,
  internalQuery: (definition) => definition,
  internalMutation: (definition) => definition,
  McpGateway: class {
    constructor() {}
  },
  defineMcpQuery: (definition) => definition,
  defineMcpMutation: (definition) => definition,
  defineMcpResource: (definition) => definition,
  defineMcpResourceTemplate: (definition) => definition,
  mcpCallerValidator: {},
  BODYMAP_APP_MIME: "text/html",
  BODYMAP_EXERCISE_TEMPLATE: "ui://sgym/bodymap/exercise/{exerciseName}",
  BODYMAP_FEMALE_EXERCISE_TEMPLATE: "ui://sgym/bodymap/female/exercise/{exerciseName}",
  BODYMAP_FEMALE_RESOURCE_URI: "ui://sgym/bodymap/female",
  BODYMAP_RESOURCE_URI: "ui://sgym/bodymap",
  exerciseMusclesToBodymapInput: () => [],
  renderBodymapHtml: () => "<html></html>",
  weeklyFocusToBodymapMuscles: () => [],
  buildMuscleOverview: overview.buildMuscleOverview,
  clampDirectSetThreshold: overview.clampDirectSetThreshold,
  clampMuscleOverviewDays: overview.clampMuscleOverviewDays,
  isCountableSetMetrics: overview.isCountableSetMetrics,
  muscleIdsWithPositiveActivation: overview.muscleIdsWithPositiveActivation,
  MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT: 120,
  unfinishedSessionDetailsValidator: {},
  activeSetDetailsValidator: {},
  loadUnfinishedSessionForUser: async () => ({ hasUnfinished: false }),
  addExerciseToSessionForUser: async () => {
    throw new Error("unused");
  },
  addSetToActiveWorkout: async () => {
    throw new Error("unused");
  },
  updateSetInActiveWorkout: async () => {
    throw new Error("unused");
  },
  removeSetFromActiveWorkout: async () => {
    throw new Error("unused");
  },
  updateActiveExerciseNotes: async () => {
    throw new Error("unused");
  },
  removeExerciseFromActiveWorkout: async () => {
    throw new Error("unused");
  },
  reorderActiveWorkout: async () => {
    throw new Error("unused");
  },
  finishActiveWorkout: async () => {
    throw new Error("unused");
  },
  v: new Proxy({}, { get: () => () => ({}) }),
};
vm.createContext(mcpContext);
vm.runInContext(loadSource("convex/muscleOverviewLoad.ts"), mcpContext);
vm.runInContext(
  `${loadSource("convex/mcp.ts")}\nglobalThis.handlers = { muscleOverview, tools };`,
  mcpContext,
);

function database(seed) {
  const tables = structuredClone(seed);
  const reads = [];
  const db = {
    reads,
    get: async (id) => {
      for (const rows of Object.values(tables)) {
        const row = rows.find((item) => item._id === id);
        if (row) return row;
      }
      return null;
    },
    query(table) {
      const filters = [];
      let descending = false;
      const matching = () => {
        let rows = (tables[table] ?? []).filter((row) =>
          filters.every((filter) => {
            if (filter.op === "eq") return row[filter.key] === filter.value;
            if (filter.op === "gte") return row[filter.key] >= filter.value;
            if (filter.op === "lt") return row[filter.key] < filter.value;
            return false;
          }),
        );
        if (descending) rows = [...rows].sort((a, b) => (b.startedAt ?? 0) - (a.startedAt ?? 0));
        return rows;
      };
      const chain = {
        withIndex(_name, configure) {
          const index = {
            eq(key, value) {
              filters.push({ key, op: "eq", value });
              return index;
            },
            gte(key, value) {
              filters.push({ key, op: "gte", value });
              return index;
            },
            lt(key, value) {
              filters.push({ key, op: "lt", value });
              return index;
            },
          };
          configure?.(index);
          return chain;
        },
        order(direction) {
          descending = direction === "desc";
          return chain;
        },
        async collect() {
          const rows = matching();
          reads.push({ table, filters: filters.map((filter) => ({ ...filter })) });
          return rows;
        },
        async take(limit) {
          const rows = matching().slice(0, limit);
          reads.push({ table, filters: filters.map((filter) => ({ ...filter })), take: limit });
          return rows;
        },
        async first() {
          const rows = await chain.take(1);
          return rows[0] ?? null;
        },
      };
      return chain;
    },
  };
  return db;
}

function readSessions(db, table, sessionId) {
  return db.reads.filter(
    (read) => read.table === table && read.filters.some((filter) => filter.key === "sessionId" && filter.value === sessionId),
  );
}

function muscle(result, name) {
  const row = result.muscles.find((item) => item.name === name);
  assert.ok(row, name);
  return row;
}

function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

assert.equal(overview.isCountableSetMetrics({ kind: "strength", reps: 0, weightLb: 0 }), false);
assert.equal(overview.isCountableSetMetrics({ kind: "strength", reps: 8, weightLb: 0 }), true);
assert.equal(overview.isCountableSetMetrics({ kind: "strength", reps: 0, weightLb: 25 }), true);
assert.equal(overview.isCountableSetMetrics({ kind: "holds", durationSeconds: 0 }), false);
assert.equal(overview.isCountableSetMetrics({ kind: "holds", durationSeconds: 30 }), true);
assert.equal(overview.isCountableSetMetrics({ kind: "cardio", calories: 80 }), false);
assert.equal(overview.isCountableSetMetrics({ kind: "cardio", durationMinutes: 12 }), true);
assert.equal(overview.isCountableSetMetrics({ kind: "activity", effort: 5 }), false);
assert.equal(overview.isCountableSetMetrics({ kind: "activity", durationMinutes: 20 }), true);
assert.equal(overview.isCountableSetMetrics(null), false);
assert.equal(overview.clampMuscleOverviewDays(undefined), 7);
assert.equal(overview.clampMuscleOverviewDays(0), 1);
assert.equal(overview.clampMuscleOverviewDays(14.9), 14);
assert.equal(overview.clampMuscleOverviewDays(999), 365);
assert.equal(overview.clampDirectSetThreshold(undefined), 50);
assert.equal(overview.clampDirectSetThreshold(-4), 0);
assert.equal(overview.clampDirectSetThreshold(140), 100);

const tie = overview.buildMuscleOverview({
  now: 1_000_000,
  days: 7,
  directSetThresholdPercent: 50,
  includeUnfinishedSession: false,
  unfinishedSessionIncluded: false,
  muscles: [
    { id: "chest", name: "Upper Chest", categoryId: "cat_chest" },
    { id: "delt", name: "Front Delts", categoryId: "cat_shoulders" },
    { id: "calves", name: "Calves", categoryId: null },
  ],
  categories: [
    { id: "cat_chest", name: "Chest", order: 1, goalSetsPerWeek: 8 },
    { id: "cat_shoulders", name: "Shoulders", order: 2, goalSetsPerWeek: 6 },
  ],
  goals: [
    { categoryId: "cat_chest", targetValue: 4, updatedAt: 1, isActive: true, goalType: "muscle" },
    { categoryId: "cat_chest", targetValue: 11, updatedAt: 3, isActive: true, goalType: "muscle" },
    { categoryId: "cat_shoulders", targetValue: 99, updatedAt: 4, isActive: false, goalType: "muscle" },
  ],
  activations: [
    { exerciseId: "press", muscleGroupId: "chest", activationPercent: 50 },
    { exerciseId: "press", muscleGroupId: "delt", activationPercent: 50 },
    { exerciseId: "row", muscleGroupId: "lats", activationPercent: 40 },
    { exerciseId: "row", muscleGroupId: "lats", activationPercent: 90 },
  ],
  work: [
    { exerciseId: "press", exerciseName: "Press", meaningfulSets: 3, startedAt: 900_000, inWindow: true },
    { exerciseId: "row", exerciseName: "Row", meaningfulSets: 2, startedAt: 800_000, inWindow: false },
  ],
});
const chest = muscle(tie, "Upper Chest");
const delt = muscle(tie, "Front Delts");
const calves = muscle(tie, "Calves");
assert.equal(chest.categoryCurrentSets, 3);
assert.equal(delt.categoryCurrentSets, 0);
assert.equal(chest.directSets, 3);
assert.equal(delt.directSets, 3);
assert.equal(chest.weightedSets, 1.5);
assert.equal(chest.categoryTargetSets, 11);
assert.equal(chest.categoryRemainingSets, 8);
assert.equal(chest.targetSets, null);
assert.equal(chest.remainingSets, null);
assert.equal(delt.categoryTargetSets, 6);
assert.equal(calves.directSets, 0);
assert.equal(calves.exercises.length, 0);
assert.equal(calves.lastTrainedAt, null);
assert.equal(calves.categoryTargetSets, null);
assert.equal(tie.perMuscleTargetsSupported, false);

const seed = {
  users: [{ _id: "user1" }],
  muscleGroupCategories: [
    { _id: "cat_shoulders", name: "Shoulders", order: 2, goalSetsPerWeek: 6 },
    { _id: "cat_back", name: "Back", order: 1, goalSetsPerWeek: 8 },
    { _id: "cat_legs", name: "Upper Legs", order: 3, goalSetsPerWeek: 10 },
    { _id: "cat_core", name: "Core", order: 4, goalSetsPerWeek: 4 },
  ],
  muscleGroups: [
    { _id: "rear", name: "Rear Delts", categoryId: "cat_shoulders" },
    { _id: "side", name: "Side Delts", categoryId: "cat_shoulders" },
    { _id: "front", name: "Front Delts", categoryId: "cat_shoulders" },
    { _id: "lats", name: "Lats", categoryId: "cat_back" },
    { _id: "quads", name: "Quadriceps", categoryId: "cat_legs" },
    { _id: "abs", name: "Abs", categoryId: "cat_core" },
    { _id: "calves", name: "Calves", categoryId: null },
  ],
  exercises: [
    { _id: "face_pull", name: "Face Pull" },
    { _id: "row", name: "Seated Row" },
    { _id: "squat", name: "Back Squat" },
    { _id: "plank", name: "Plank" },
  ],
  exerciseMuscleActivations: [
    { _id: "a1", exerciseId: "face_pull", muscleGroupId: "rear", activationPercent: 80 },
    { _id: "a2", exerciseId: "face_pull", muscleGroupId: "side", activationPercent: 40 },
    { _id: "a3", exerciseId: "face_pull", muscleGroupId: "front", activationPercent: 20 },
    { _id: "a4", exerciseId: "row", muscleGroupId: "lats", activationPercent: 90 },
    { _id: "a5", exerciseId: "row", muscleGroupId: "rear", activationPercent: 30 },
    { _id: "a6", exerciseId: "squat", muscleGroupId: "quads", activationPercent: 100 },
    { _id: "a7", exerciseId: "plank", muscleGroupId: "abs", activationPercent: 70 },
  ],
  userGoals: [
    { _id: "g1", userId: "user1", isActive: true, goalType: "muscle", targetValue: 9, categoryId: "cat_shoulders", updatedAt: 1 },
    { _id: "g2", userId: "user1", isActive: true, goalType: "muscle", targetValue: 12, categoryId: "cat_shoulders", updatedAt: 5 },
    { _id: "g3", userId: "user1", isActive: false, goalType: "muscle", targetValue: 99, categoryId: "cat_back", updatedAt: 9 },
    { _id: "g4", userId: "user1", isActive: true, goalType: "cardio_time", targetValue: 50, categoryId: "cat_back", updatedAt: 9 },
  ],
  gymSessions: [
    { _id: "recent", userId: "user1", status: "completed", startedAt: now - 2 * day },
    { _id: "blankish", userId: "user1", status: "completed", startedAt: now - 1 * day },
    { _id: "older", userId: "user1", status: "completed", startedAt: now - 10 * day },
    { _id: "oldest", userId: "user1", status: "completed", startedAt: now - 30 * day },
    { _id: "active", userId: "user1", status: "active", startedAt: now - 20 * day },
    { _id: "active_old", userId: "user1", status: "active", startedAt: now - 40 * day },
    { _id: "cancelled", userId: "user1", status: "cancelled", startedAt: now - day },
    { _id: "foreign", userId: "user2", status: "completed", startedAt: now - day },
  ],
  sessionExercises: [
    { _id: "se_recent_face", sessionId: "recent", exerciseId: "face_pull" },
    { _id: "se_recent_row", sessionId: "recent", exerciseId: "row" },
    { _id: "se_plank", sessionId: "recent", exerciseId: "plank" },
    { _id: "se_blank", sessionId: "blankish", exerciseId: "face_pull" },
    { _id: "se_older_squat", sessionId: "older", exerciseId: "squat" },
    { _id: "se_oldest_squat", sessionId: "oldest", exerciseId: "squat" },
    { _id: "se_active_row", sessionId: "active", exerciseId: "row" },
    { _id: "se_active_old", sessionId: "active_old", exerciseId: "squat" },
    { _id: "se_cancelled", sessionId: "cancelled", exerciseId: "squat" },
    { _id: "se_foreign", sessionId: "foreign", exerciseId: "squat" },
  ],
  exerciseSets: [
    { _id: "s1", sessionId: "recent", sessionExerciseId: "se_recent_face", metrics: { kind: "strength", reps: 0, weightLb: 0 } },
    { _id: "s2", sessionId: "recent", sessionExerciseId: "se_recent_face", metrics: { kind: "strength", reps: 12, weightLb: 0 } },
    { _id: "s3", sessionId: "recent", sessionExerciseId: "se_recent_face", metrics: { kind: "strength", reps: 10, weightLb: 40 } },
    { _id: "s4", sessionId: "recent", sessionExerciseId: "se_recent_row", metrics: { kind: "strength", reps: 8, weightLb: 100 } },
    { _id: "s5", sessionId: "recent", sessionExerciseId: "se_recent_row", metrics: { kind: "strength", reps: 8, weightLb: 100 } },
    { _id: "s6", sessionId: "recent", sessionExerciseId: "se_recent_row", metrics: { kind: "strength", reps: 8, weightLb: 100 } },
    { _id: "s7", sessionId: "recent", sessionExerciseId: "se_recent_row", metrics: { kind: "strength", reps: 8, weightLb: 100 } },
    { _id: "h1", sessionId: "recent", sessionExerciseId: "se_plank", metrics: { kind: "holds", durationSeconds: 0 } },
    { _id: "h2", sessionId: "recent", sessionExerciseId: "se_plank", metrics: { kind: "holds", durationSeconds: 45 } },
    { _id: "h3", sessionId: "recent", sessionExerciseId: "se_plank", metrics: { kind: "cardio", calories: 100 } },
    { _id: "s8", sessionId: "blankish", sessionExerciseId: "se_blank", metrics: { kind: "strength", reps: 0, weightLb: 0 } },
    { _id: "s9", sessionId: "older", sessionExerciseId: "se_older_squat", metrics: { kind: "strength", reps: 5, weightLb: 200 } },
    { _id: "s10", sessionId: "older", sessionExerciseId: "se_older_squat", metrics: { kind: "strength", reps: 5, weightLb: 200 } },
    { _id: "s11", sessionId: "older", sessionExerciseId: "se_older_squat", metrics: { kind: "strength", reps: 5, weightLb: 200 } },
    { _id: "s11b", sessionId: "oldest", sessionExerciseId: "se_oldest_squat", metrics: { kind: "strength", reps: 5, weightLb: 180 } },
    { _id: "s12", sessionId: "active", sessionExerciseId: "se_active_row", metrics: { kind: "strength", reps: 10, weightLb: 80 } },
    { _id: "s13", sessionId: "active", sessionExerciseId: "se_active_row", metrics: { kind: "strength", reps: 10, weightLb: 80 } },
    { _id: "s14", sessionId: "active", sessionExerciseId: "se_active_row", metrics: { kind: "strength", reps: 10, weightLb: 80 } },
    { _id: "s15", sessionId: "active_old", sessionExerciseId: "se_active_old", metrics: { kind: "strength", reps: 10, weightLb: 300 } },
    { _id: "s16", sessionId: "cancelled", sessionExerciseId: "se_cancelled", metrics: { kind: "strength", reps: 10, weightLb: 300 } },
    { _id: "s17", sessionId: "foreign", sessionExerciseId: "se_foreign", metrics: { kind: "strength", reps: 10, weightLb: 300 } },
  ],
};

const caller = { subject: "user1|token" };
const handler = mcpContext.handlers.muscleOverview.handler;

const db = database(seed);
const result = await handler({ db }, { caller });
assert.equal(result.days, 7);
assert.equal(result.since, new Date(now - 7 * day).toISOString());
assert.equal(result.directSetThresholdPercent, 50);
assert.equal(result.includeUnfinishedSession, false);
assert.equal(result.unfinishedSessionIncluded, false);
assert.equal(result.perMuscleTargetsSupported, false);
assert.equal(result.categoryTargetPeriodDays, 7);
assert.equal(result.lastTrainedOlderSessionLimit, 120);
assert.match(result.targetsNote, /not individual muscles/);
assert.deepEqual(
  plain(result.muscles.map((item) => item.name)),
  ["Lats", "Front Delts", "Rear Delts", "Side Delts", "Quadriceps", "Abs", "Calves"],
);

const rear = muscle(result, "Rear Delts");
assert.equal(rear.directSets, 2);
assert.equal(rear.weightedSets, 2.8);
assert.equal(rear.targetSets, null);
assert.equal(rear.remainingSets, null);
assert.equal(rear.categoryName, "Shoulders");
assert.equal(rear.categoryTargetSets, 12);
assert.equal(rear.categoryCurrentSets, 2);
assert.equal(rear.categoryRemainingSets, 10);
assert.equal(rear.lastTrainedAt, new Date(now - 2 * day).toISOString());
assert.deepEqual(
  plain(rear.exercises.map((exercise) => [exercise.exerciseName, exercise.activationPercent, exercise.directSets, exercise.weightedSets])),
  [
    ["Face Pull", 80, 2, 1.6],
    ["Seated Row", 30, 0, 1.2],
  ],
);

const side = muscle(result, "Side Delts");
assert.equal(side.directSets, 0);
assert.equal(side.weightedSets, 0.8);
assert.equal(side.exercises.length, 1);
assert.equal(side.exercises[0].exerciseName, "Face Pull");

const front = muscle(result, "Front Delts");
assert.equal(front.directSets, 0);
assert.equal(front.weightedSets, 0.4);

const lats = muscle(result, "Lats");
assert.equal(lats.directSets, 4);
assert.equal(lats.weightedSets, 3.6);
assert.equal(lats.categoryCurrentSets, 4);
assert.equal(lats.categoryTargetSets, 8);
assert.equal(lats.categoryRemainingSets, 4);
assert.deepEqual(plain(lats.exercises.map((exercise) => exercise.exerciseName)), ["Seated Row"]);

const quads = muscle(result, "Quadriceps");
assert.equal(quads.directSets, 0);
assert.equal(quads.weightedSets, 0);
assert.equal(quads.exercises.length, 0);
assert.equal(quads.lastTrainedAt, new Date(now - 10 * day).toISOString());
assert.equal(quads.categoryCurrentSets, 0);
assert.equal(quads.categoryRemainingSets, 10);

const abs = muscle(result, "Abs");
assert.equal(abs.directSets, 1);
assert.equal(abs.weightedSets, 0.7);
assert.equal(abs.exercises[0].exerciseName, "Plank");
assert.equal(abs.categoryCurrentSets, 1);
assert.equal(abs.categoryRemainingSets, 3);

const libraryCalves = muscle(result, "Calves");
assert.equal(libraryCalves.directSets, 0);
assert.equal(libraryCalves.lastTrainedAt, null);
assert.equal(libraryCalves.categoryId, null);
assert.equal(libraryCalves.categoryTargetSets, null);

assert.equal(readSessions(db, "exerciseSets", "oldest").length, 0);
assert.equal(readSessions(db, "exerciseSets", "older").length, 1);
assert.equal(readSessions(db, "exerciseSets", "active").length, 0);
assert.equal(readSessions(db, "exerciseSets", "active_old").length, 0);
assert.equal(readSessions(db, "exerciseSets", "cancelled").length, 0);
assert.equal(readSessions(db, "exerciseSets", "foreign").length, 0);

const included = await handler({ db: database(seed) }, { caller, includeUnfinishedSession: true });
assert.equal(included.includeUnfinishedSession, true);
assert.equal(included.unfinishedSessionIncluded, true);
const includedLats = muscle(included, "Lats");
const includedRear = muscle(included, "Rear Delts");
assert.equal(includedLats.directSets, 7);
assert.equal(includedLats.weightedSets, 6.3);
assert.equal(includedLats.categoryCurrentSets, 7);
assert.equal(includedLats.categoryRemainingSets, 1);
assert.equal(includedRear.directSets, 2);
assert.equal(includedRear.weightedSets, 3.7);
assert.deepEqual(
  plain(includedRear.exercises.map((exercise) => [exercise.exerciseName, exercise.weightedSets])),
  [
    ["Seated Row", 2.1],
    ["Face Pull", 1.6],
  ],
);
assert.equal(muscle(included, "Quadriceps").directSets, 0);

const strict = await handler({ db: database(seed) }, { caller, directSetThresholdPercent: 30 });
assert.equal(muscle(strict, "Rear Delts").directSets, 6);
assert.equal(muscle(strict, "Side Delts").directSets, 2);
assert.equal(muscle(strict, "Front Delts").directSets, 0);
assert.equal(muscle(strict, "Rear Delts").weightedSets, 2.8);

const highThreshold = await handler({ db: database(seed) }, { caller, directSetThresholdPercent: 120 });
assert.equal(highThreshold.directSetThresholdPercent, 100);
assert.equal(muscle(highThreshold, "Lats").directSets, 0);
assert.equal(muscle(highThreshold, "Lats").weightedSets, 3.6);

const shortWindow = await handler({ db: database(seed) }, { caller, days: 1 });
assert.equal(shortWindow.days, 1);
assert.equal(muscle(shortWindow, "Lats").directSets, 0);
assert.equal(muscle(shortWindow, "Abs").directSets, 0);
assert.equal(muscle(shortWindow, "Abs").exercises.length, 0);
assert.equal(muscle(shortWindow, "Rear Delts").lastTrainedAt, new Date(now - 2 * day).toISOString());
assert.equal(muscle(shortWindow, "Quadriceps").lastTrainedAt, new Date(now - 10 * day).toISOString());

const clamped = await handler({ db: database(seed) }, { caller, days: 0 });
assert.equal(clamped.days, 1);

const coveredDb = database({
  users: [{ _id: "user1" }],
  muscleGroupCategories: [{ _id: "cat", name: "Back", order: 1, goalSetsPerWeek: 8 }],
  muscleGroups: [
    { _id: "lats", name: "Lats", categoryId: "cat" },
    { _id: "calves", name: "Calves", categoryId: "cat" },
  ],
  exercises: [{ _id: "row", name: "Row" }],
  exerciseMuscleActivations: [{ _id: "a", exerciseId: "row", muscleGroupId: "lats", activationPercent: 80 }],
  userGoals: [],
  gymSessions: [
    { _id: "recent", userId: "user1", status: "completed", startedAt: now - day },
    { _id: "older", userId: "user1", status: "completed", startedAt: now - 10 * day },
  ],
  sessionExercises: [
    { _id: "se1", sessionId: "recent", exerciseId: "row" },
    { _id: "se2", sessionId: "older", exerciseId: "row" },
  ],
  exerciseSets: [
    { _id: "set1", sessionId: "recent", sessionExerciseId: "se1", metrics: { kind: "strength", reps: 5, weightLb: 50 } },
    { _id: "set2", sessionId: "older", sessionExerciseId: "se2", metrics: { kind: "strength", reps: 5, weightLb: 50 } },
  ],
});
const covered = await handler({ db: coveredDb }, { caller });
assert.equal(muscle(covered, "Lats").directSets, 1);
assert.equal(muscle(covered, "Calves").directSets, 0);
assert.equal(muscle(covered, "Calves").lastTrainedAt, null);
assert.equal(
  coveredDb.reads.some((read) => read.table === "gymSessions" && read.filters.some((filter) => filter.op === "lt")),
  false,
);

assert.equal(await handler({ db: database(seed) }, { caller: { subject: "missing|x" } }), null);
assert.equal(await handler({ db: database(seed) }, { caller: { subject: "" } }), null);

const tool = mcpContext.handlers.tools.find((item) => item.name === "sgym_muscle_overview");
const weekly = mcpContext.handlers.tools.find((item) => item.name === "sgym_weekly_focus");
assert.ok(tool, "sgym_muscle_overview must be in the MCP catalog");
assert.equal(tool.annotations.readOnlyHint, true);
assert.deepEqual(plain(Object.keys(tool.args).sort()), ["caller", "days", "directSetThresholdPercent", "includeUnfinishedSession"]);
assert.ok(weekly, "sgym_weekly_focus must stay registered");
assert.deepEqual(plain(Object.keys(weekly.args).sort()), ["caller", "days"]);
assert.match(fs.readFileSync("convex/MCP.md", "utf8"), /sgym_muscle_overview/);

console.log("Muscle overview regression passed.");
