import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

const context = {
  console,
  api: { mcp: {} },
  components: { mcpGateway: {} },
  internal: { mcp: {} },
  getAuthUserId: async () => "user_owner",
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
  paginationOptsValidator: {},
  paginationResultValidator: () => ({}),
  BODYMAP_APP_MIME: "text/html",
  BODYMAP_EXERCISE_TEMPLATE: "ui://sgym/bodymap/exercise/{exerciseName}",
  BODYMAP_FEMALE_EXERCISE_TEMPLATE: "ui://sgym/bodymap/female/exercise/{exerciseName}",
  BODYMAP_FEMALE_RESOURCE_URI: "ui://sgym/bodymap/female",
  BODYMAP_RESOURCE_URI: "ui://sgym/bodymap",
  exerciseMusclesToBodymapInput: () => [],
  renderBodymapHtml: () => "<html></html>",
  weeklyFocusToBodymapMuscles: () => [],
  buildMuscleOverview: () => {
    throw new Error("unused");
  },
  clampDirectSetThreshold: () => 50,
  clampMuscleOverviewDays: () => 7,
  isCountableSetMetrics: () => false,
  muscleIdsWithPositiveActivation: () => [],
  evaluateBadgesForUser: async () => {},
  appVersionOverviewValidator: {},
  MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT: 120,
  v: new Proxy({
    object: (fields) => ({ fields }),
    union: (...members) => ({ members }),
  }, { get: (validators, name) => validators[name] ?? (() => ({})) }),
  ConvexError: class ConvexError extends Error {
    constructor(data) {
      super(typeof data === "string" ? data : JSON.stringify(data));
      this.name = "ConvexError";
      this.data = data;
    }
  },
};
vm.createContext(context);

function load(path, names) {
  const source = stripTypeScriptTypes(
    ((path === "convex/mcp.ts" ? ((fs.readFileSync("convex/workoutToolValidators.ts", "utf8") + "\n" + fs.readFileSync("convex/bodymapConfig.ts", "utf8")) + "\n" + fs.readFileSync("convex/mcpCatalog.ts", "utf8")) + "\n" : "") + fs.readFileSync(path, "utf8"))
      .replace(/^import[\s\S]*?;\n/gm, "")
      .replace(/^export const /gm, "const ")
      .replace(/^export async function /gm, "async function ")
      .replace(/^export function /gm, "function ")
      .replace(/^export type /gm, "type ")
      .replace(/^export \{[^\n]*\} from[^\n]*\n/gm, "")
      .replace(/^export \{[\s\S]*?\};\n/gm, ""),
  );
  vm.runInContext(
    `(function(){\n${source}\nObject.assign(globalThis, { ${names.join(", ")} });\n})();`,
    context,
  );
}

load("convex/sessionInvites.ts", [
  "finishSessionInvites",
  "mirrorInvitedExercise",
  "deleteSessionInvites",
  "propagateLinkedExerciseRemoval",
  "applyLinkedExerciseReorder",
  "linkedCommitShouldSkipExercise",
  "mergeMetricFields",
  "mergeNotes",
  "sessionHasActiveLink",
]);
load("convex/sessions.ts", [
  "dropExercisesWithoutLoggedSets",
  "insertEmptySetForUser",
  "updateSetForUser",
  "removeSetForUser",
  "removeExerciseFromSessionForUser",
  "updateSessionExerciseNotesForUser",
  "reorderSessionExercisesForUser",
  "setHasLoggedWork",
  "commitMetricsKind",
  "createEmptyMetrics",
  "assertCommitSetMetrics",
  "addExerciseToSessionForUser",
]);
load("convex/workoutToolValidators.ts", ["sessionSetSuggestion"]);
load("convex/home.ts", [
  "loadUnfinishedSessionForUser",
  "describeWorkoutSet",
  "completeSessionForUser",
  "unfinishedSessionDetailsValidator",
  "activeSetDetailsValidator",
  "createActiveSessionForUser",
  "createSession",
]);
load("convex/activeWorkout.ts", [
  "NO_ACTIVE_WORKOUT",
  "addSetToActiveWorkout",
  "updateSetInActiveWorkout",
  "removeSetFromActiveWorkout",
  "updateActiveExerciseNotes",
  "removeExerciseFromActiveWorkout",
  "reorderActiveWorkout",
  "finishActiveWorkout",
]);
load("convex/mcp.ts", [
  "tools",
  "unfinishedSession",
  "startSession",
  "addExerciseToUnfinishedSession",
  "addSetToUnfinishedSession",
  "updateSetInUnfinishedSession",
  "removeSetFromUnfinishedSession",
  "updateUnfinishedExerciseNotes",
  "removeExerciseFromUnfinishedSession",
  "reorderUnfinishedSession",
  "finishUnfinishedSession",
]);

const docs = fs.readFileSync("convex/MCP.md", "utf8");
const toolNames = [
  "sgym_unfinished_session",
  "sgym_start_session",
  "sgym_add_exercise_to_unfinished_session",
  "sgym_add_set_to_unfinished_session",
  "sgym_suggest_sets_in_unfinished_session",
  "sgym_update_set_in_unfinished_session",
  "sgym_remove_set_from_unfinished_session",
  "sgym_update_unfinished_exercise_notes",
  "sgym_remove_exercise_from_unfinished_session",
  "sgym_reorder_unfinished_session",
  "sgym_finish_unfinished_session",
];
for (const name of toolNames) {
  assert.ok(context.tools.some((tool) => tool.name === name), `${name} must be registered`);
  assert.match(docs, new RegExp(name), `MCP.md must document ${name}`);
}
assert.equal(context.NO_ACTIVE_WORKOUT, "No active workout. Call sgym_start_session first.");
const startTool = context.tools.find((tool) => tool.name === "sgym_start_session");
assert.equal(startTool.annotations.idempotentHint, true);
assert.match(startTool.description, /linked workout partners/);
const addExerciseTool = context.tools.find((tool) => tool.name === "sgym_add_exercise_to_unfinished_session");
assert.match(addExerciseTool.description, /sgym_start_session/);
assert.doesNotMatch(addExerciseTool.description, /ask before starting one/);
assert.match(docs, /No active workout\. Call sgym_start_session first\./);

const owner = "user_owner";
const other = "user_other";
const idle = "user_idle";
const seed = {
  users: [{ _id: owner }, { _id: other }, { _id: idle }],
  exercises: [
    { _id: "ex_bench", name: "Bench Press", exerciseType: "barbell", isArchived: false },
    { _id: "ex_row", name: "Barbell Row", exerciseType: "barbell", isArchived: false },
  ],
  gymSessions: [
    {
      _id: "session_active",
      userId: owner,
      status: "active",
      startedAt: Date.now() - 600000,
      title: "Push",
      totalSets: 2,
      createdAt: Date.now() - 600000,
      updatedAt: Date.now() - 600000,
    },
    {
      _id: "session_done",
      userId: owner,
      status: "completed",
      startedAt: Date.now() - 86400000,
      totalSets: 1,
      createdAt: Date.now() - 86400000,
      updatedAt: Date.now() - 86400000,
    },
    {
      _id: "session_other",
      userId: other,
      status: "active",
      startedAt: Date.now() - 600000,
      totalSets: 1,
      createdAt: Date.now() - 600000,
      updatedAt: Date.now() - 600000,
    },
  ],
  sessionExercises: [
    { _id: "se_bench", sessionId: "session_active", exerciseId: "ex_bench", order: 1, createdAt: 1, updatedAt: 1 },
    { _id: "se_row", sessionId: "session_active", exerciseId: "ex_row", order: 2, notes: "keep elbows in", createdAt: 2, updatedAt: 2 },
    { _id: "se_done", sessionId: "session_done", exerciseId: "ex_bench", order: 1, createdAt: 3, updatedAt: 3 },
    { _id: "se_other", sessionId: "session_other", exerciseId: "ex_bench", order: 1, createdAt: 4, updatedAt: 4 },
  ],
  exerciseSets: [
    { _id: "set_bench", sessionId: "session_active", sessionExerciseId: "se_bench", order: 1, metrics: { kind: "strength", reps: 0, weightLb: 0 }, createdAt: 1, updatedAt: 1 },
    { _id: "set_row", sessionId: "session_active", sessionExerciseId: "se_row", order: 1, metrics: { kind: "strength", reps: 8, weightLb: 95 }, notes: "paused", createdAt: 2, updatedAt: 2 },
    { _id: "set_done", sessionId: "session_done", sessionExerciseId: "se_done", order: 1, metrics: { kind: "strength", reps: 5, weightLb: 135 }, createdAt: 3, updatedAt: 3 },
    { _id: "set_other", sessionId: "session_other", sessionExerciseId: "se_other", order: 1, metrics: { kind: "strength", reps: 3, weightLb: 45 }, createdAt: 4, updatedAt: 4 },
  ],
  exerciseRecommendationCaches: [],
  sessionInvites: [],
};

function database(source) {
  const tables = structuredClone(source);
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
        if (!row) continue;
        for (const [key, value] of Object.entries(patch)) {
          if (value === undefined) delete row[key];
          else row[key] = value;
        }
      }
    },
    delete: async (id) => {
      for (const [table, rows] of Object.entries(tables)) {
        tables[table] = rows.filter((item) => item._id !== id);
      }
    },
    query: (table) => {
      const filters = [];
      let direction = "asc";
      const matching = () => (tables[table] ?? []).filter((row) => filters.every((fn) => fn(row)));
      const sortValue = (row) => (typeof row.order === "number" ? row.order : row.startedAt ?? 0);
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
        order: (next) => {
          direction = next;
          return chain;
        },
        collect: async () => [...matching()].sort((a, b) => direction === "desc" ? sortValue(b) - sortValue(a) : sortValue(a) - sortValue(b)),
        take: async (limit) => (await chain.collect()).slice(0, limit),
        first: async () => (await chain.collect())[0] ?? null,
        unique: async () => chain.first(),
      };
      return chain;
    },
  };
  return { db, tables };
}

const caller = { subject: `${owner}|token` };
const stranger = { subject: `${idle}|token` };

{
  const ctx = database(seed);
  const result = await context.unfinishedSession.handler(ctx, { caller });
  assert.equal(result.hasUnfinished, true);
  assert.equal(result.link, "https://sgym.fyi/app/sessions/session_active");
  const unrelated = await context.unfinishedSession.handler(ctx, { caller: stranger });
  assert.equal(unrelated.hasUnfinished, false);
  assert.equal(unrelated.link, undefined);
  assert.equal(result.session.id, "session_active");
  assert.equal(result.session.status, "active");
  assert.equal(typeof result.session.startedAt, "number");
  assert.equal(typeof result.session.durationMinutes, "number");
  assert.equal(result.session.title, "Push");
  assert.deepEqual(Array.from(result.session.exercises, (exercise) => exercise.name), ["Bench Press", "Barbell Row"]);
  assert.equal(result.session.exercises[0].exerciseId, "ex_bench");
  assert.equal(result.session.exercises[0].sets[0].completed, false);
  assert.equal(result.session.exercises[1].sets[0].reps, 8);
  assert.equal(result.session.exercises[1].sets[0].weightLb, 95);
  assert.equal(result.session.exercises[1].sets[0].completed, true);
  assert.equal(result.session.exercises[1].sets[0].notes, "paused");
  assert.equal(result.session.exercises[1].notes, "keep elbows in");
  assert.equal(result.session.exercises[1].order, 2);
}

{
  const ctx = database(seed);
  await assert.rejects(
    () => context.addSetToUnfinishedSession.handler(ctx, { caller: { subject: "missing|token" }, exerciseName: "Bench Press", reps: 5 }),
    /Unauthorized/,
  );
  await assert.rejects(
    () => context.addSetToUnfinishedSession.handler(ctx, { caller: stranger, exerciseName: "Bench Press", reps: 5 }),
    (error) => error.name === "ConvexError" && error.message === context.NO_ACTIVE_WORKOUT,
  );
  assert.equal(ctx.tables.exerciseSets.length, seed.exerciseSets.length);
}

{
  const ctx = database(seed);
  const blank = await context.addSetToUnfinishedSession.handler(ctx, { caller, exerciseName: "Bench Press" });
  assert.equal(blank.inserted, false);
  assert.equal(blank.set.setId, "set_bench");
  const added = await context.addSetToUnfinishedSession.handler(ctx, {
    caller,
    sessionExerciseId: "se_bench",
    reps: 10,
    weightLb: 135,
    notes: "smooth",
  });
  assert.equal(added.inserted, false);
  assert.equal(added.set.reps, 10);
  assert.equal(added.set.weightLb, 135);
  assert.equal(added.set.completed, true);
  assert.equal(added.set.notes, "smooth");
  assert.equal(added.exerciseName, "Bench Press");
  const benchSets = ctx.tables.exerciseSets.filter((set) => set.sessionExerciseId === "se_bench");
  assert.equal(benchSets.length, 2);
  assert.equal(benchSets.some((set) => set.metrics.reps === 0), true);
  const again = await context.addSetToUnfinishedSession.handler(ctx, { caller, exerciseName: "Bench Press", reps: 8, weightLb: 145 });
  assert.equal(again.set.order, 2);
  assert.equal(ctx.tables.exerciseSets.filter((set) => set.sessionExerciseId === "se_bench").length, 3);
}

{
  const ctx = database(seed);
  const updated = await context.updateSetInUnfinishedSession.handler(ctx, {
    caller,
    exerciseName: "Barbell Row",
    setOrder: 1,
    weightLb: 105,
  });
  assert.equal(updated.set.reps, 8);
  assert.equal(updated.set.weightLb, 105);
  assert.equal(updated.set.notes, "paused");
  assert.equal(updated.appendedEmptySet, true);
  const cleared = await context.updateSetInUnfinishedSession.handler(ctx, {
    caller,
    setId: "set_row",
    completed: false,
  });
  assert.equal(cleared.set.completed, false);
  assert.equal(cleared.set.reps, 0);
  await assert.rejects(
    () => context.updateSetInUnfinishedSession.handler(ctx, { caller, setId: "set_done", reps: 1 }),
    /Set not found in the active workout/,
  );
  assert.equal(ctx.tables.exerciseSets.find((set) => set._id === "set_done").metrics.reps, 5);
  await assert.rejects(
    () => context.updateSetInUnfinishedSession.handler(ctx, { caller, setId: "set_other", reps: 1 }),
    /Set not found in the active workout/,
  );
  assert.equal(ctx.tables.exerciseSets.find((set) => set._id === "set_other").metrics.reps, 3);
  await assert.rejects(
    () => context.updateSetInUnfinishedSession.handler(ctx, { caller, exerciseName: "Bench Press", setOrder: 1, reps: -1 }),
    /nonnegative/,
  );
}

{
  const ctx = database(seed);
  const notes = await context.updateUnfinishedExerciseNotes.handler(ctx, {
    caller,
    exerciseName: "Bench Press",
    notes: "touch the chest",
  });
  assert.equal(notes.notes, "touch the chest");
  assert.equal(ctx.tables.sessionExercises.find((row) => row._id === "se_bench").notes, "touch the chest");
  const cleared = await context.updateUnfinishedExerciseNotes.handler(ctx, {
    caller,
    sessionExerciseId: "se_bench",
    notes: "   ",
  });
  assert.equal(cleared.notes, null);
  assert.equal(ctx.tables.sessionExercises.find((row) => row._id === "se_bench").notes, undefined);
}

{
  const ctx = database(seed);
  const removed = await context.removeSetFromUnfinishedSession.handler(ctx, { caller, setId: "set_row" });
  assert.equal(removed.ok, true);
  assert.equal(ctx.tables.exerciseSets.some((set) => set._id === "set_row"), false);
  await assert.rejects(
    () => context.removeExerciseFromUnfinishedSession.handler(ctx, { caller, exerciseName: "Missing Move" }),
    /was not found/,
  );
  const gone = await context.removeExerciseFromUnfinishedSession.handler(ctx, { caller, sessionExerciseId: "se_bench" });
  assert.equal(gone.exerciseName, "Bench Press");
  assert.equal(ctx.tables.sessionExercises.some((row) => row._id === "se_bench"), false);
  assert.equal(ctx.tables.exerciseSets.some((set) => set.sessionExerciseId === "se_bench"), false);
  assert.equal(ctx.tables.sessionExercises.some((row) => row._id === "se_row"), true);
}

{
  const ctx = database(seed);
  const reordered = await context.reorderUnfinishedSession.handler(ctx, {
    caller,
    exerciseNames: ["Barbell Row", "Bench Press"],
  });
  assert.deepEqual(Array.from(reordered.exercises, (exercise) => exercise.name), ["Barbell Row", "Bench Press"]);
  assert.equal(ctx.tables.sessionExercises.find((row) => row._id === "se_row").order, 1);
  assert.equal(ctx.tables.sessionExercises.find((row) => row._id === "se_bench").order, 2);
  const view = await context.unfinishedSession.handler(ctx, { caller });
  assert.deepEqual(Array.from(view.session.exercises, (exercise) => exercise.name), ["Barbell Row", "Bench Press"]);
  await assert.rejects(
    () => context.reorderUnfinishedSession.handler(ctx, { caller, sessionExerciseIds: ["se_bench"] }),
    /exactly once/,
  );
}

{
  const ctx = database({
    ...seed,
    gymSessions: seed.gymSessions.filter((session) => session._id !== "session_active"),
  });
  await assert.rejects(
    () => context.finishUnfinishedSession.handler(ctx, { caller }),
    (error) => error.name === "ConvexError" && error.message === context.NO_ACTIVE_WORKOUT,
  );
  assert.equal(ctx.tables.exerciseSets.find((set) => set._id === "set_done").metrics.reps, 5);
}

{
  const ctx = database(seed);
  const finished = await context.finishUnfinishedSession.handler(ctx, { caller });
  assert.equal(finished.status, "completed");
  assert.equal(finished.sessionId, "session_active");
  assert.equal(finished.link, "https://sgym.fyi/app/sessions/session_active");
  assert.equal(typeof finished.endedAt, "number");
  assert.equal(ctx.tables.gymSessions.find((session) => session._id === "session_active").status, "completed");
  assert.equal(ctx.tables.exerciseSets.some((set) => set._id === "set_bench"), false);
  assert.equal(ctx.tables.exerciseSets.some((set) => set._id === "set_row"), true);
  assert.equal(ctx.tables.gymSessions.find((session) => session._id === "session_other").status, "active");
  const after = await context.unfinishedSession.handler(ctx, { caller });
  assert.equal(after.hasUnfinished, false);
  await assert.rejects(
    () => context.finishUnfinishedSession.handler(ctx, { caller }),
    (error) => error.name === "ConvexError" && error.message === context.NO_ACTIVE_WORKOUT,
  );
}

{
  const ctx = database(seed);
  const before = ctx.tables.gymSessions.length;
  const existing = await context.createSession.handler(ctx, { startedAt: 1 });
  assert.equal(existing._id, "session_active");
  assert.equal(existing.title, "Push");
  assert.equal(ctx.tables.gymSessions.length, before);
  ctx.tables.sessionInvites.push({
    _id: "invite_live",
    hostUserId: owner,
    friendUserId: other,
    hostSessionId: "session_active",
    friendSessionId: "session_other",
    status: "accepted",
    createdAt: 1,
  });
  const resumed = await context.startSession.handler(ctx, { caller, title: "Should not replace", notes: "nope" });
  assert.equal(resumed.created, false);
  assert.equal(resumed.sessionId, "session_active");
  assert.equal(resumed.startedAt, existing.startedAt);
  assert.equal(resumed.status, "active");
  assert.equal(resumed.title, "Push");
  assert.equal(resumed.link, "https://sgym.fyi/app/sessions/session_active");
  assert.equal(ctx.tables.gymSessions.length, before);
  assert.equal(ctx.tables.sessionInvites[0].hostSessionId, "session_active");
  assert.equal(ctx.tables.sessionInvites[0].friendSessionId, "session_other");
}

{
  const ctx = database({
    ...seed,
    gymSessions: seed.gymSessions.filter((session) => session._id !== "session_active"),
    sessionInvites: [{
      _id: "invite_old",
      hostUserId: owner,
      friendUserId: other,
      hostSessionId: "session_done",
      friendSessionId: "session_other",
      status: "accepted",
      createdAt: 1,
    }],
  });
  await assert.rejects(
    () => context.addExerciseToUnfinishedSession.handler(ctx, { caller, exerciseName: "Running" }),
    (error) => error.name === "ConvexError" && error.message === context.NO_ACTIVE_WORKOUT,
  );
  const startedAt = Date.now() - 26 * 60 * 1000;
  const started = await context.startSession.handler(ctx, {
    caller: stranger,
    title: `  ${"Easy run ".repeat(20)}`,
    notes: "  5K in 26:08  ",
    startedAt,
  });
  assert.equal(started.created, true);
  assert.equal(started.status, "active");
  assert.equal(started.startedAt, startedAt);
  assert.equal(started.title.length, 120);
  assert.equal(started.title.startsWith("Easy run"), true);
  assert.equal(started.notes, "5K in 26:08");
  assert.equal(started.link, `https://sgym.fyi/app/sessions/${started.sessionId}`);
  assert.equal(ctx.tables.gymSessions.find((session) => session._id === started.sessionId).userId, idle);
  const again = await context.startSession.handler(ctx, {
    caller: stranger,
    title: "Other",
    notes: "changed",
    startedAt: Date.now(),
  });
  assert.equal(again.created, false);
  assert.equal(again.sessionId, started.sessionId);
  assert.equal(again.title, started.title);
  assert.equal(again.startedAt, startedAt);
  assert.equal(ctx.tables.gymSessions.filter((session) => session.userId === idle).length, 1);
  assert.equal(ctx.tables.gymSessions.find((session) => session._id === "session_other").status, "active");
  const view = await context.unfinishedSession.handler(ctx, { caller: stranger });
  assert.equal(view.hasUnfinished, true);
  assert.equal(view.session.id, started.sessionId);
  assert.equal(view.link, started.link);
  const blank = await context.startSession.handler(ctx, { caller, title: "   ", notes: "   " });
  assert.equal(blank.created, true);
  assert.equal(blank.title, null);
  assert.equal(blank.notes, null);
  assert.notEqual(blank.sessionId, "session_done");
  assert.equal(ctx.tables.sessionInvites[0].hostSessionId, "session_done");
  assert.equal(ctx.tables.sessionInvites[0].friendSessionId, "session_other");
  await assert.rejects(
    () => context.startSession.handler(ctx, { caller: { subject: "ghost|token" } }),
    /Unauthorized/,
  );
}

console.log("MCP active session regression passed.");
