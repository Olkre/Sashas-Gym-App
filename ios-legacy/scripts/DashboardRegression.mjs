import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";
import { stripTypeScriptTypes } from "node:module";

function same(actual, expected) {
  assert.deepEqual(JSON.parse(JSON.stringify(actual)), JSON.parse(JSON.stringify(expected)));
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

function setHasLoggedWork(metrics) {
  const positive = (value) => typeof value === "number" && Number.isFinite(value) && value > 0;
  if (metrics.kind === "strength") return positive(metrics.reps) || positive(metrics.weightLb);
  if (metrics.kind === "cardio") {
    return positive(metrics.durationMinutes) || positive(metrics.distanceMiles) || positive(metrics.calories) || positive(metrics.effort);
  }
  if (metrics.kind === "activity") return positive(metrics.durationMinutes) || positive(metrics.effort);
  if (metrics.kind === "holds") return positive(metrics.durationSeconds);
  return false;
}

const overviewContext = { console };
vm.createContext(overviewContext);
vm.runInContext(
  `${loadSource("convex/muscleOverview.ts")}\nglobalThis.overview = { buildMuscleOverview, isCountableSetMetrics, clampMuscleOverviewDays, clampDirectSetThreshold, muscleIdsWithPositiveActivation, MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT };`,
  overviewContext,
);

const homeContext = {
  console,
  Date,
  setHasLoggedWork,
  v: new Proxy({}, { get: () => () => ({}) }),
  query: (definition) => definition,
  mutation: (definition) => definition,
  internalQuery: (definition) => definition,
  internalMutation: (definition) => definition,
};
vm.createContext(homeContext);
vm.runInContext(
  `${loadSource("convex/home.ts")}\nglobalThis.homeFns = { loadUnfinishedSessionForUser };`,
  homeContext,
);

const env = {};
const refs = { gym: "gym" };
const context = {
  console,
  crypto,
  process: { env },
  Date,
  URL,
  Request,
  Response,
  TextEncoder,
  Uint8Array,
  internalQuery: (definition) => definition,
  httpAction: (handler) => handler,
  v: new Proxy({}, { get: () => () => ({}) }),
  internal: { dashboard: { gym: refs.gym } },
  loadUnfinishedSessionForUser: (...args) => homeContext.homeFns.loadUnfinishedSessionForUser(...args),
  unfinishedSessionDetailsValidator: {},
  ...overviewContext.overview,
};
vm.createContext(context);
vm.runInContext(loadSource("convex/muscleOverviewLoad.ts"), context);
vm.runInContext(
  `${loadSource("convex/dashboard.ts")}\nglobalThis.fns = { gym };`,
  context,
);
vm.runInContext(
  `${loadSource("convex/dashboardHttp.ts")}\nglobalThis.httpFns = { handleDashboardRequest, registerDashboardRoutes, dashboardReadAuthorized };`,
  context,
);

const { gym } = context.fns;
const { handleDashboardRequest, registerDashboardRoutes } = context.httpFns;

function createDb() {
  const tables = {
    users: [],
    muscleGroupCategories: [],
    muscleGroups: [],
    exercises: [],
    exerciseMuscleActivations: [],
    userGoals: [],
    gymSessions: [],
    sessionExercises: [],
    exerciseSets: [],
  };
  const db = {
    tables,
    normalizeId(table, id) {
      return (tables[table] ?? []).some((row) => row._id === id) ? id : null;
    },
    async get(tableOrId, maybeId) {
      const id = maybeId === undefined ? tableOrId : maybeId;
      for (const rows of Object.values(tables)) {
        const row = rows.find((item) => item._id === id);
        if (row) return structuredClone(row);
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
        if (descending) {
          rows = [...rows].sort((a, b) => {
            const left = a.startedAt ?? 0;
            const right = b.startedAt ?? 0;
            return right - left;
          });
        }
        return rows.map((row) => structuredClone(row));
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
          return matching();
        },
        async take(limit) {
          return matching().slice(0, limit);
        },
        async first() {
          return matching()[0] ?? null;
        },
        async unique() {
          const rows = matching();
          if (rows.length > 1) throw new Error(`unique ${table}`);
          return rows[0] ?? null;
        },
      };
      return chain;
    },
  };
  return db;
}

function actionCtx(db) {
  return {
    async runQuery(ref, args) {
      assert.equal(ref, refs.gym);
      return await gym.handler({ db }, args);
    },
  };
}

function request(method, path, { token } = {}) {
  const headers = {};
  if (token) headers.authorization = `Bearer ${token}`;
  return new Request(`https://cheerful-egret-677.convex.site${path}`, { method, headers });
}

const now = Date.parse("2026-10-08T18:00:00.000Z");
const day = 24 * 60 * 60 * 1000;
const recentStartedAt = now - day;

const db = createDb();
db.tables.users.push({ _id: "user1" });
db.tables.muscleGroupCategories.push(
  { _id: "cat", name: "Chest", order: 1, goalSetsPerWeek: 10 },
  { _id: "backcat", name: "Back", order: 2, goalSetsPerWeek: 8 },
);
db.tables.muscleGroups.push(
  { _id: "chest", name: "Pecs", categoryId: "cat" },
  { _id: "lats", name: "Lats", categoryId: "backcat" },
);
db.tables.exercises.push({ _id: "bench", name: "Bench Press" });
db.tables.exerciseMuscleActivations.push({
  _id: "act",
  exerciseId: "bench",
  muscleGroupId: "chest",
  activationPercent: 100,
});
db.tables.gymSessions.push(
  { _id: "older", userId: "user1", status: "completed", startedAt: now - 10 * day, updatedAt: 100 },
  { _id: "session", userId: "user1", status: "completed", startedAt: recentStartedAt, updatedAt: 555 },
  { _id: "foreign", userId: "user2", status: "completed", startedAt: now - 60 * 60 * 1000, updatedAt: 9999 },
);
db.tables.sessionExercises.push(
  { _id: "se", sessionId: "session", exerciseId: "bench", order: 1 },
  { _id: "se-foreign", sessionId: "foreign", exerciseId: "bench", order: 1 },
);
db.tables.exerciseSets.push(
  { _id: "blank", sessionId: "session", sessionExerciseId: "se", order: 1, metrics: { kind: "strength", reps: 0, weightLb: 0 } },
  { _id: "real", sessionId: "session", sessionExerciseId: "se", order: 2, metrics: { kind: "strength", reps: 8, weightLb: 135 } },
  { _id: "foreign-set", sessionId: "foreign", sessionExerciseId: "se-foreign", order: 1, metrics: { kind: "strength", reps: 10, weightLb: 200 } },
);

const ctx = actionCtx(db);

delete env.DASHBOARD_OWNER_ID;
const unconfigured = await gym.handler({ db }, { now });
assert.equal(unconfigured.ownerConfigured, false);
assert.equal(unconfigured.updatedAt, null);
assert.equal(unconfigured.latestSessionAt, null);
assert.equal(unconfigured.unfinished.hasUnfinished, false);
same(unconfigured.muscles, []);
same(unconfigured.muscleGroups, []);

env.DASHBOARD_OWNER_ID = "missing-user";
const unknownOwner = await gym.handler({ db }, { now });
assert.equal(unknownOwner.ownerConfigured, false);

env.DASHBOARD_OWNER_ID = "user1";
const idle = await gym.handler({ db }, { now });
assert.equal(idle.ownerConfigured, true);
assert.equal(idle.days, 7);
assert.equal(idle.since, new Date(now - 7 * day).toISOString());
assert.equal(idle.latestSessionAt, new Date(recentStartedAt).toISOString());
assert.equal(idle.updatedAt, 555);
assert.equal(idle.unfinished.hasUnfinished, false);
same(
  idle.muscles.map((muscle) => ({
    id: muscle.id,
    name: muscle.name,
    directSets: muscle.directSets,
    weightedSets: muscle.weightedSets,
    lastTrainedAt: muscle.lastTrainedAt,
  })),
  [
    { id: "chest", name: "Pecs", directSets: 1, weightedSets: 1, lastTrainedAt: new Date(recentStartedAt).toISOString() },
    { id: "lats", name: "Lats", directSets: 0, weightedSets: 0, lastTrainedAt: null },
  ],
);
same(idle.muscleGroups, [
  { id: "cat", name: "Chest", currentSets: 1, targetSets: 10, remainingSets: 9 },
  { id: "backcat", name: "Back", currentSets: 0, targetSets: 8, remainingSets: 8 },
]);

db.tables.gymSessions.push({
  _id: "active",
  userId: "user1",
  status: "active",
  startedAt: now - 90 * 60 * 1000,
  updatedAt: 8000,
  title: "Push",
  notes: "easy",
});
db.tables.sessionExercises.push({
  _id: "se-active",
  sessionId: "active",
  exerciseId: "bench",
  order: 1,
  notes: "pause",
});
db.tables.exerciseSets.push(
  { _id: "active-blank", sessionId: "active", sessionExerciseId: "se-active", order: 1, metrics: { kind: "strength", reps: 0, weightLb: 0 } },
  { _id: "active-real", sessionId: "active", sessionExerciseId: "se-active", order: 2, metrics: { kind: "strength", reps: 5, weightLb: 95 } },
);
db.tables.gymSessions.push({
  _id: "foreign-active",
  userId: "user2",
  status: "active",
  startedAt: now,
  updatedAt: 9000,
  title: "Someone else",
});

const live = await gym.handler({ db }, { now });
assert.equal(live.updatedAt, 8000);
assert.equal(live.latestSessionAt, new Date(recentStartedAt).toISOString());
assert.equal(live.muscles.find((muscle) => muscle.id === "chest").directSets, 1);
assert.equal(live.muscleGroups[0].currentSets, 1);
assert.equal(live.unfinished.hasUnfinished, true);
assert.equal(live.unfinished.session.id, "active");
assert.equal(live.unfinished.session.title, "Push");
assert.equal(live.unfinished.session.notes, "easy");
assert.equal(live.unfinished.session.status, "active");
assert.equal(live.unfinished.session.durationMinutes, 90);
assert.equal(live.unfinished.session.exercises.length, 1);
assert.equal(live.unfinished.session.exercises[0].name, "Bench Press");
assert.equal(live.unfinished.session.exercises[0].notes, "pause");
assert.equal(live.unfinished.session.exercises[0].sets.length, 2);
assert.equal(live.unfinished.session.exercises[0].sets[0].completed, false);
assert.equal(live.unfinished.session.exercises[0].sets[1].completed, true);
assert.equal(live.unfinished.session.exercises[0].sets[1].reps, 5);

delete env.DASHBOARD_READ_TOKEN;
const noToken = await handleDashboardRequest(ctx, request("GET", `/dashboard/gym?now=${now}`));
assert.equal(noToken.status, 401);
same(await noToken.json(), { error: "Unauthorized" });

env.DASHBOARD_READ_TOKEN = "read-secret";
const missingHeader = await handleDashboardRequest(ctx, request("GET", `/dashboard/gym?now=${now}`));
assert.equal(missingHeader.status, 401);
const wrong = await handleDashboardRequest(ctx, request("GET", `/dashboard/gym?now=${now}`, { token: "nope" }));
assert.equal(wrong.status, 401);

const fetched = await handleDashboardRequest(ctx, request("GET", `/dashboard/gym?now=${now}`, { token: "read-secret" }));
assert.equal(fetched.status, 200);
assert.equal(fetched.headers.get("content-type"), "application/json; charset=utf-8");
const body = await fetched.json();
assert.equal(body.ownerConfigured, true);
assert.equal(body.muscles[0].directSets, 1);
assert.equal(body.unfinished.session.id, "active");
assert.equal(body.updatedAt, 8000);

const invalidNow = await handleDashboardRequest(ctx, request("GET", "/dashboard/gym?now=yesterday", { token: "read-secret" }));
assert.equal(invalidNow.status, 400);
same(await invalidNow.json(), { error: "now must be a finite timestamp in milliseconds" });
const blankNow = await handleDashboardRequest(ctx, request("GET", "/dashboard/gym?now=", { token: "read-secret" }));
assert.equal(blankNow.status, 400);

const gone = await handleDashboardRequest(ctx, request("GET", "/dashboard/state", { token: "read-secret" }));
assert.equal(gone.status, 404);
const posted = await handleDashboardRequest(ctx, request("POST", "/dashboard/gym", { token: "read-secret" }));
assert.equal(posted.status, 404);

const routes = [];
registerDashboardRoutes({
  route(spec) {
    routes.push(`${spec.method} ${spec.path}`);
  },
});
same(routes, ["GET /dashboard/gym", "OPTIONS /dashboard/gym"]);

let optionsHandler;
registerDashboardRoutes({
  route(spec) {
    if (spec.method === "OPTIONS") optionsHandler = spec.handler;
  },
});
const options = await optionsHandler({}, new Request("https://cheerful-egret-677.convex.site/dashboard/gym", { method: "OPTIONS" }));
assert.equal(options.status, 204);
assert.equal(options.headers.get("access-control-allow-origin"), "*");
assert.match(options.headers.get("access-control-allow-methods"), /GET/);

const httpSource = fs.readFileSync("convex/http.ts", "utf8");
assert.match(httpSource, /registerDashboardRoutes\(http\)/);
assert.doesNotMatch(httpSource, /dashboard\/state/);
assert.match(fs.readFileSync("convex/mcp.ts", "utf8"), /loadMuscleOverviewForUser/);
assert.doesNotMatch(fs.readFileSync("convex/schema.ts", "utf8"), /dashTasks|dashWeather|dashScreenTime|dashBriefing|dashLayout/);
assert.equal(fs.existsSync("convex/dashboardModel.ts"), false);
const dashboardSource = fs.readFileSync("convex/dashboard.ts", "utf8");
assert.match(dashboardSource, /internalQuery/);
assert.doesNotMatch(dashboardSource, /dashTasks|upsertTasks|export const get\b/);
assert.doesNotMatch(dashboardSource, /\{[^}]*\b(?:query|mutation)\b[^}]*\} from "\.\/_generated\/server"/);
const docs = fs.readFileSync("docs/dashboard-api.md", "utf8");
assert.match(docs, /DASHBOARD_OWNER_ID/);
assert.match(docs, /DASHBOARD_READ_TOKEN/);
assert.doesNotMatch(docs, /DASHBOARD_INGEST_TOKEN|dashboard:get/);

console.log("Dashboard regression passed.");
