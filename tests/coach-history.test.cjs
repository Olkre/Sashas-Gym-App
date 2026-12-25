const { test, after } = require("node:test");
const assert = require("node:assert/strict");
const { mkdtempSync, rmSync } = require("node:fs");
const { tmpdir } = require("node:os");
const { join } = require("node:path");
const { buildSync } = require("../web/node_modules/esbuild");
const directory = mkdtempSync(join(tmpdir(), "sgym-history-"));
buildSync({
  entryPoints: [join(__dirname, "../convex/mcp.ts")],
  bundle: true,
  platform: "node",
  format: "cjs",
  outfile: join(directory, "mcp.cjs"),
});
const { exerciseProgress } = require(join(directory, "mcp.cjs"));
after(() => rmSync(directory, { recursive: true, force: true }));

function context() {
  const gymSessions = Array.from({ length: 72 }, (_, index) => ({
    _id: `session-${index}`,
    userId: "user",
    status: "completed",
    startedAt: Date.UTC(2025, Math.floor(index / 6), 1 + (index % 6) * 4),
  }));
  gymSessions.push({
    _id: "outside",
    userId: "user",
    status: "completed",
    startedAt: Date.UTC(2024, 11, 31),
  });
  gymSessions.push({
    _id: "other-user",
    userId: "other",
    status: "completed",
    startedAt: Date.UTC(2025, 5, 1),
  });
  const tables = {
    exercises: [
      { _id: "bench", name: "Flat Bench Press", exerciseType: "strength" },
    ],
    gymSessions,
    sessionExercises: gymSessions.map((s) => ({
      _id: `exercise-${s._id}`,
      sessionId: s._id,
      exerciseId: "bench",
    })),
    exerciseSets: gymSessions.map((s) => ({
      sessionExerciseId: `exercise-${s._id}`,
      order: 0,
      metrics: { kind: "strength", reps: 5, weightLb: 135 },
    })),
  };
  return {
    db: {
      get: async (id) => (id === "user" ? { _id: id } : null),
      query(table) {
        let rows = [...(tables[table] ?? [])];
        const query = {
          withIndex(_name, callback) {
            const range = Object.fromEntries(
              Object.entries({
                eq: (a, b) => a === b,
                gte: (a, b) => a >= b,
                lt: (a, b) => a < b,
              }).map(([op, compare]) => [
                op,
                (field, value) => {
                  rows = rows.filter((row) => compare(row[field], value));
                  return range;
                },
              ]),
            );
            callback?.(range);
            return query;
          },
          order(direction) {
            rows.sort((a, b) =>
              direction === "desc"
                ? b.startedAt - a.startedAt
                : a.startedAt - b.startedAt,
            );
            return query;
          },
          collect: async () => rows,
          take: async (count) => rows.slice(0, count),
        };
        return query;
      },
    },
  };
}
const base = { caller: { subject: "user" }, exerciseName: "Flat Bench Press" };
test("a calendar year returns every matching session, including January", async () => {
  const result = await exerciseProgress._handler(context(), {
    ...base,
    startDate: "2025-01-01",
    endDate: "2026-01-01",
  });
  assert.equal(result.history.length, 72);
  assert.equal(result.summary.sessions, 72);
  assert.equal(result.history.at(-1).date, "2025-01-01T00:00:00.000Z");
  assert.equal(result.history.at(-1).link, "https://sgym.fyi/app/sessions/session-0");
});
test("an explicit count reports partial coverage", async () => {
  const result = await exerciseProgress._handler(context(), {
    ...base,
    startDate: "2025-01-01",
    endDate: "2026-01-01",
    limit: 10,
  });
  assert.equal(result.history.length, 10);
  assert.equal(result.coverage.truncated, true);
});
test("a rolling year includes the entire window without leaking older or other-user sessions", async (t) => {
  t.mock.method(Date, "now", () => Date.UTC(2026, 0, 1));
  const result = await exerciseProgress._handler(context(), {
    ...base,
    days: 365,
  });
  assert.equal(result.history.length, 72);
  assert.equal(result.coverage.truncated, false);
  assert.equal(result.summary.totalSets, 72);
});
test("date bounds include the start and exclude the end", async () => {
  const result = await exerciseProgress._handler(context(), {
    ...base,
    startDate: "2025-01-01",
    endDate: "2025-02-01",
  });
  assert.equal(result.history.length, 6);
  assert.ok(result.history.every((row) => row.date.startsWith("2025-01-")));
});
test("invalid ranges are rejected instead of silently returning recent history", async () => {
  for (const args of [
    { startDate: "bad-date" },
    { startDate: "2026-01-01", endDate: "2025-01-01" },
    { days: -1 },
    { limit: 0 },
  ]) {
    await assert.rejects(
      exerciseProgress._handler(context(), { ...base, ...args }),
    );
  }
});
test("requests without a range retain the recent-history default and disclose truncation", async () => {
  const result = await exerciseProgress._handler(context(), base);
  assert.equal(result.history.length, 12);
  assert.equal(result.coverage.matchingSessions, 73);
  assert.equal(result.coverage.truncated, true);
});
