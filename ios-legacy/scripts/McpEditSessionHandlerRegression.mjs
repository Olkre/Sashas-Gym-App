import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const now = Date.parse("2026-10-08T18:00:00.000Z");
class FixedDate extends Date {
  static now() {
    return now;
  }
}

function loadMcp() {
  const context = {
    Date: FixedDate,
    console,
    api: { mcp: {} },
    components: { mcpGateway: {} },
    internal: { mcp: {} },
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
    sessionDetailsValidator: {},
    appVersionOverviewValidator: {},
    BODYMAP_APP_MIME: "text/html",
    BODYMAP_EXERCISE_TEMPLATE: "ui://sgym/bodymap/exercise/{exerciseName}",
    BODYMAP_FEMALE_EXERCISE_TEMPLATE: "ui://sgym/bodymap/female/exercise/{exerciseName}",
    BODYMAP_FEMALE_RESOURCE_URI: "ui://sgym/bodymap/female",
    BODYMAP_RESOURCE_URI: "ui://sgym/bodymap",
    exerciseMusclesToBodymapInput: () => [],
    renderBodymapHtml: () => "<html></html>",
    weeklyFocusToBodymapMuscles: () => [],
    unfinishedSessionDetailsValidator: { members: [{}, { fields: {} }] },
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
    buildMuscleOverview: () => {
      throw new Error("unused");
    },
    clampDirectSetThreshold: () => 50,
    clampMuscleOverviewDays: () => 7,
    isCountableSetMetrics: () => false,
    muscleIdsWithPositiveActivation: () => [],
    MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT: 120,
    v: new Proxy(
      {},
      {
        get: () => () => ({}),
      },
    ),
  };
  vm.createContext(context);
  const source = (((fs.readFileSync("convex/workoutToolValidators.ts", "utf8") + "\n" + fs.readFileSync("convex/bodymapConfig.ts", "utf8")) + "\n" + fs.readFileSync("convex/mcpCatalog.ts", "utf8")) + "\n" + fs.readFileSync("convex/mcp.ts", "utf8"))
    .replace(/^import[\s\S]*?;\n/gm, "")
    .replace(/^export const /gm, "const ")
    .replace(/^export function /gm, "function ")
    .replace(/^export type /gm, "type ")
    .replace(/^export \{[^\n]*\} from[^\n]*\n/gm, "")
    .replace(/^export \{[\s\S]*?\};\n/gm, "");
  vm.runInContext(
    `${stripTypeScriptTypes(source)}\nglobalThis.handlers = { editSession, logSession, tools };`,
    context,
  );
  return context;
}

function database(seed) {
  const tables = structuredClone(seed);
  let seq = 1;
  const db = {
    get: async (id) => {
      for (const rows of Object.values(tables)) {
        const row = rows.find((item) => item._id === id);
        if (row) return row;
      }
      return null;
    },
    insert: async (table, doc) => {
      const id = `${table}_${seq++}`;
      tables[table] = tables[table] ?? [];
      tables[table].push({ _id: id, ...doc });
      return id;
    },
    patch: async (id, patch) => {
      for (const rows of Object.values(tables)) {
        const row = rows.find((item) => item._id === id);
        if (row) Object.assign(row, patch);
      }
    },
    delete: async (id) => {
      for (const [table, rows] of Object.entries(tables)) {
        tables[table] = rows.filter((item) => item._id !== id);
      }
    },
    query: (table) => {
      const filters = [];
      const chain = {
        withIndex: (_name, configure) => {
          const index = {
            eq: (key, value) => {
              filters.push((row) => row[key] === value);
              return index;
            },
          };
          configure?.(index);
          return chain;
        },
        collect: async () => (tables[table] ?? []).filter((row) => filters.every((fn) => fn(row))),
        take: async (limit) => (await chain.collect()).slice(0, limit),
        unique: async () => {
          const rows = await chain.collect();
          return rows[0] ?? null;
        },
        first: async () => chain.unique(),
      };
      return chain;
    },
  };
  return { db, tables, runQuery: async () => null };
}

const mcp = loadMcp();
assert.ok(
  mcp.handlers.tools.some((tool) => tool.name === "sgym_edit_session"),
  "sgym_edit_session must be in the MCP catalog",
);

const owner = "user_owner";
const other = "user_other";
const sessionId = "session_1";
const seed = {
  users: [{ _id: owner }, { _id: other }],
  gymSessions: [
    {
      _id: sessionId,
      userId: owner,
      status: "completed",
      startedAt: now - 3600000,
      endedAt: now - 1800000,
      title: "Push",
      notes: "old notes",
      totalSets: 1,
      totalVolumeLb: 1350,
      totalDurationMinutes: 30,
      createdAt: now - 3600000,
      updatedAt: now - 1800000,
    },
    {
      _id: "session_active",
      userId: owner,
      status: "active",
      startedAt: now - 600000,
      createdAt: now - 600000,
      updatedAt: now - 600000,
    },
  ],
  sessionExercises: [
    {
      _id: "se_1",
      sessionId,
      exerciseId: "ex_bench",
      order: 1,
      createdAt: now - 3600000,
      updatedAt: now - 3600000,
    },
  ],
  exerciseSets: [
    {
      _id: "set_1",
      sessionId,
      sessionExerciseId: "se_1",
      order: 1,
      metrics: { kind: "strength", reps: 10, weightLb: 135 },
      createdAt: now - 3600000,
      updatedAt: now - 3600000,
    },
  ],
  exercises: [
    {
      _id: "ex_bench",
      name: "Bench Press",
      exerciseType: "barbell",
      isArchived: false,
    },
    {
      _id: "ex_row",
      name: "Barbell Row",
      exerciseType: "barbell",
      isArchived: false,
    },
  ],
  exerciseRecommendationCaches: [],
  exerciseMuscleActivations: [],
  muscleGroups: [],
  muscleGroupCategories: [],
};

{
  const ctx = database(seed);
  await assert.rejects(
    () =>
      mcp.handlers.editSession.handler(ctx, {
        caller: { subject: `${other}|token` },
        sessionId,
        title: "Stolen",
      }),
    /Session not found/,
  );
}

{
  const ctx = database(seed);
  await assert.rejects(
    () =>
      mcp.handlers.editSession.handler(ctx, {
        caller: { subject: `${owner}|token` },
        sessionId: "session_active",
        title: "Live",
      }),
    /Only completed sessions can be edited/,
  );
}

{
  const ctx = database(seed);
  const result = await mcp.handlers.editSession.handler(ctx, {
    caller: { subject: `${owner}|token` },
    sessionId,
    title: "Push Day",
    notes: "corrected notes",
    startedAt: "2026-10-08T16:00:00.000Z",
    durationMinutes: 45,
    exercises: [
      {
        exerciseName: "Barbell Row",
        sets: [{ reps: 8, weightLb: 155 }],
      },
    ],
  });
  assert.equal(result.title, "Push Day");
  assert.equal(result.link, `https://sgym.fyi/app/sessions/${sessionId}`);
  assert.equal(result.notes, "corrected notes");
  assert.equal(result.totalSets, 2, "Edits only change listed exercises");
  assert.equal(result.changedExercises[0].exerciseName, "Barbell Row");
  assert.equal(result.changedExercises[0].change, "added");
  assert.deepEqual(
    ctx.tables.sessionExercises.map((row) => row.exerciseId),
    ["ex_bench", "ex_row"],
  );
  assert.equal(ctx.tables.sessionExercises[1].order, 2);
  assert.equal(ctx.tables.exerciseSets.length, 2);
  assert.equal(ctx.tables.gymSessions.find((row) => row._id === sessionId).title, "Push Day");
}

// A workout with an exercise that was added but never logged.
const withEmpty = structuredClone(seed);
withEmpty.sessionExercises.push({ _id: "se_empty", sessionId, exerciseId: "ex_row", order: 2, createdAt: now, updatedAt: now });
withEmpty.exerciseSets.push({
  _id: "set_2",
  sessionId,
  sessionExerciseId: "se_1",
  order: 2,
  metrics: { kind: "strength", reps: 8, weightLb: 155 },
  createdAt: now,
  updatedAt: now,
});

{
  const ctx = database(withEmpty);
  const result = await mcp.handlers.editSession.handler(ctx, {
    caller: { subject: `${owner}|token` },
    sessionId,
    exercises: [{ exerciseName: "Bench Press", addSets: [{ reps: 6, weightLb: 175 }] }],
  });
  assert.equal(result.changedExercises[0].change, "setsChanged");
  assert.equal(result.totalSets, 3);
  assert.equal(result.totalVolumeLb, 1350 + 1240 + 1050);
  const bench = ctx.tables.exerciseSets.filter((row) => row.sessionExerciseId === "se_1").sort((a, b) => a.order - b.order);
  assert.deepEqual(bench.map((row) => row.metrics.weightLb), [135, 155, 175]);
  assert.ok(ctx.tables.sessionExercises.some((row) => row._id === "se_empty"), "Untouched empty exercises stay and do not block the edit");
}

{
  const ctx = database(withEmpty);
  await mcp.handlers.editSession.handler(ctx, {
    caller: { subject: `${owner}|token` },
    sessionId,
    exercises: [
      {
        exerciseName: "Bench Press",
        updateSets: [
          { setNumber: 1, remove: true, set: null },
          { setNumber: 2, set: { reps: 10, weightLb: 160 } },
        ],
      },
      { exerciseName: "Barbell Row", remove: true, sets: null },
    ],
  });
  const bench = ctx.tables.exerciseSets.filter((row) => row.sessionExerciseId === "se_1");
  assert.equal(bench.length, 1);
  assert.equal(bench[0]._id, "set_2");
  assert.equal(bench[0].order, 1, "Remaining sets are renumbered");
  assert.equal(bench[0].metrics.reps, 10);
  assert.equal(bench[0].metrics.weightLb, 160);
  assert.ok(!ctx.tables.sessionExercises.some((row) => row._id === "se_empty"), "remove: true deletes the exercise");
  assert.equal(ctx.tables.gymSessions.find((row) => row._id === sessionId).totalSets, 1);
}

for (const [label, change, pattern] of [
  ["unknown set number", { exerciseName: "Bench Press", updateSets: [{ setNumber: 3, remove: true, set: null }] }, /has no set 3/],
  ["removing every set", { exerciseName: "Bench Press", updateSets: [{ setNumber: 1, remove: true }, { setNumber: 2, remove: true }] }, /no sets left/],
  ["remove with sets", { exerciseName: "Bench Press", remove: true, sets: [{ reps: 5, weightLb: 100 }] }, /set sets to null/],
  ["empty replacement", { exerciseName: "Bench Press", sets: [] }, /must have 1-50 sets/],
  ["sets mixed with addSets", { exerciseName: "Bench Press", sets: [{ reps: 5, weightLb: 100 }], addSets: [{ reps: 5, weightLb: 100 }] }, /mixes sets/],
  ["removing a missing exercise", { exerciseName: "Barbell Row", remove: true, sets: null }, /nothing to remove/],
]) {
  const ctx = database(label === "removing a missing exercise" ? seed : withEmpty);
  const before = JSON.stringify(ctx.tables);
  await assert.rejects(
    () =>
      mcp.handlers.editSession.handler(ctx, {
        caller: { subject: `${owner}|token` },
        sessionId,
        title: "Should not save",
        exercises: [change],
      }),
    pattern,
    label,
  );
  assert.equal(JSON.stringify(ctx.tables), before, `${label} writes nothing`);
}

{
  const ctx = database(seed);
  await assert.rejects(
    () =>
      mcp.handlers.editSession.handler(ctx, {
        caller: { subject: `${owner}|token` },
        sessionId,
        exercises: [{ exerciseName: "Totally Fake Move", sets: [{ reps: 5, weightLb: 45 }] }],
      }),
    /No session changes were written/,
  );
  assert.equal(ctx.tables.sessionExercises.length, 1);
  assert.equal(ctx.tables.sessionExercises[0].exerciseId, "ex_bench");
  assert.equal(ctx.tables.gymSessions.find((row) => row._id === sessionId).title, "Push");
}

{
  const ctx = database(seed);
  await assert.rejects(
    () =>
      mcp.handlers.editSession.handler(ctx, {
        caller: { subject: `${owner}|token` },
        sessionId,
        exercises: [
          { exerciseName: "Barbell Row", sets: [{ reps: 8, weightLb: 155 }] },
          { exerciseName: "Totally Fake Move", sets: [{ reps: 5, weightLb: 45 }] },
        ],
      }),
    /Could not resolve every exercise/,
  );
  assert.equal(ctx.tables.sessionExercises.length, 1);
  assert.equal(ctx.tables.sessionExercises[0].exerciseId, "ex_bench");
}

console.log("MCP edit session handler regression passed.");
