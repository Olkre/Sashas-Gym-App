import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import vm from "node:vm";
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { build } from "esbuild";

const temp = await fs.mkdtemp(path.join(os.tmpdir(), "sgym-bodymap-"));
try {
  execFileSync(process.execPath, ["scripts/build-bodymap-app.mjs", "--check"]);
  await build({
    entryPoints: [
      "convex/bodymapModel.ts",
      "convex/bodymapUi.ts",
      "convex/bodymapData.ts",
      "convex/mcp.ts",
      "convex/mcpCatalog.ts",
    ],
    outdir: temp,
    bundle: true,
    packages: "external",
    platform: "node",
    format: "esm",
    // Match Convex's bundle: serialized functions contain esbuild name helpers.
    keepNames: true,
    minify: true,
    logLevel: "silent",
  });
  // Bundles resolve Convex dependencies from this repository.
  await fs.symlink(
    path.resolve("node_modules"),
    path.join(temp, "node_modules"),
  );
  const model = await import(pathToFileURL(path.join(temp, "bodymapModel.js")));
  const ui = await import(pathToFileURL(path.join(temp, "bodymapUi.js")));
  const data = await import(pathToFileURL(path.join(temp, "bodymapData.js")));
  const mcp = await import(pathToFileURL(path.join(temp, "mcp.js")));
  const catalog = await import(pathToFileURL(path.join(temp, "mcpCatalog.js")));
  const map = (title, value, days = 1, gender = "male") => ({
    title,
    gender,
    days,
    workouts: 1,
    data: [{ muscleId: "biceps_brachii", value }],
  });
  assert.deepEqual(model.canonicalMuscleIds("pectoralis_major"), [
    "pectoralis_major_lower",
    "pectoralis_major_upper",
  ]);
  assert.deepEqual(model.canonicalMuscleIds("Biceps"), ["biceps_brachii"]);
  const difference = model.prepareBodymaps({
    visualization: "difference",
    maps: [map("Week", 14, 7), map("Today", 4)],
    options: { normalization: "perDay" },
  });
  assert.equal(difference.maps[0].data[0].value, 2);
  assert.equal(difference.options.colorScale, "diverging");
  assert.equal(difference.options.minValue, -2);
  assert.equal(difference.options.maxValue, 2);
  assert.match(model.muscleColor(-2, difference.options, 0), /37, 99, 235/);
  assert.match(model.muscleColor(2, difference.options, 0), /234, 88, 12/);
  const comparison = model.prepareBodymaps({
    visualization: "comparison",
    maps: [map("M", 10), map("F", 20, 1, "female")],
    options: {},
  });
  assert.equal(comparison.options.maxValue, 20);
  assert.equal(model.bodymapForDisplay(comparison.maps), comparison.maps[0]);
  assert.equal(
    model.bodymapForDisplay([map("Female only", 4, 1, "female")]).gender,
    "female",
  );
  assert.throws(
    () =>
      model.prepareBodymaps({
        visualization: "single",
        maps: [map("x", NaN)],
        options: {},
      }),
    /finite/,
  );
  assert.throws(
    () => model.canonicalData([{ muscleId: "unknown", value: 1 }]),
    /Unknown/,
  );
  assert.throws(
    () =>
      model.canonicalData([
        { muscleId: "biceps", value: 1 },
        { muscleId: "biceps_brachii", value: 2 },
      ]),
    /Duplicate/,
  );
  assert.throws(
    () =>
      model.prepareBodymaps({
        visualization: "single",
        maps: [{ ...map("x", 1), workouts: 0 }],
        options: { normalization: "perWorkout" },
      }),
    /Positive/,
  );
  assert.throws(
    () =>
      model.prepareBodymaps({
        visualization: "difference",
        maps: [map("a", 1)],
        options: {},
      }),
    /Comparison/,
  );
  assert.throws(
    () =>
      model.prepareBodymaps({
        visualization: "single",
        maps: [map("a", 1)],
        options: { minValue: 3, maxValue: 2 },
      }),
    /bounds/,
  );
  const window = data.bodymapPeriod({ start: "2026-10-05", end: "2026-10-12" });
  assert.equal(window.days, 7);
  assert.throws(
    () => data.bodymapPeriod({ start: "2026-02-30", end: "2026-03-03" }),
    /Invalid/,
  );
  assert.throws(
    () => data.bodymapPeriod({ start: "2026-10-12", end: "2026-10-05" }),
    /positive/,
  );
  const hostile = {
    ...comparison,
    maps: [
      { ...comparison.maps[0], title: "</script><script>alert(1)</script>" },
    ],
  };
  const html = ui.renderBodymapAppHtml(hostile);
  assert.equal((html.match(/<script>/g) ?? []).length, 1);
  assert.ok(!html.includes("<script>alert(1)"));
  assert.ok(!html.includes('id="legend"'));
  assert.ok(!html.includes('id="detail"'));
  const browserSource = await fs.readFile("convex/bodymapApp.ts", "utf8");
  assert.ok(browserSource.includes("bodymapForDisplay(next.maps)"));
  assert.ok(!browserSource.includes("showDetails"));
  assert.ok(!browserSource.includes("options.showLabels"));
  assert.ok(!browserSource.includes("options.showLegend"));
  assert.ok(!ui.renderBodymapAppHtml().includes("Weekly training balance"));
  assert.ok(html.includes("ui/initialize"));
  assert.ok(html.includes("ui/update-model-context"));
  // Execute the exact resource script, rather than just checking its HTML.
  // A missing bundler helper used to crash before the MCP handshake started.
  const messages = [];
  const elements = new Map();
  const parent = { postMessage: (message) => messages.push(message) };
  const browserWindow = { parent, addEventListener() {} };
  const resourceScript = ui
    .renderBodymapAppHtml()
    .match(/<script>([\s\S]*)<\/script>/)[1];
  vm.runInNewContext(resourceScript, {
    window: browserWindow,
    document: {
      getElementById(id) {
        if (!elements.has(id))
          elements.set(id, { replaceChildren() {}, textContent: "" });
        return elements.get(id);
      },
    },
    setTimeout: () => 1,
    clearTimeout() {},
  });
  assert.equal(messages[0]?.method, "ui/initialize");
  assert.equal(
    elements.get("status").textContent,
    "Waiting for body-map data from the tool…",
  );
  for (const name of [
    "bodymap",
    "getMuscleActivation",
    "getExerciseMuscles",
    "getTrainingComparison",
  ])
    assert.equal(
      mcp[name].isInternal,
      true,
      "Private caller identity must only arrive through the authenticated gateway or coach",
    );
  const bodyTool = catalog.tools.find((tool) => tool.name === "sgym_bodymap");
  assert.equal(bodyTool._meta.ui.resourceUri, ui.BODYMAP_RESOURCE_URI);
  assert.ok(bodyTool.outputSchema);
  assert.ok(!bodyTool.inputSchema.properties.caller);
  for (const name of [
    "sgym_get_muscle_activation",
    "sgym_get_exercise_muscles",
    "sgym_get_training_comparison",
  ])
    assert.ok(catalog.tools.find((tool) => tool.name === name));
  const resource = mcp.resources.find(
    (resource) => resource.resource.uri === ui.BODYMAP_RESOURCE_URI,
  );
  // Resource reads must authenticate, but the cacheable template must not query training data.
  await assert.rejects(
    () =>
      resource.read(
        {
          runQuery: () => {
            throw Error("Unexpected read");
          },
        },
        { uri: resource.resource.uri, identity: null },
      ),
    /Unauthorized/,
  );
  const content = await resource.read(
    {
      runQuery: () => {
        throw Error("Unexpected read");
      },
    },
    { uri: resource.resource.uri, identity: { subject: "owner" } },
  );
  assert.equal(content[0].mimeType, ui.BODYMAP_APP_MIME);
  assert.match(content[0].text, /<!DOCTYPE html>/);
  const external = await mcp.bodymap._handler(
    { db: { get: async () => ({ _id: "owner" }) } },
    { caller: { subject: "owner" }, maps: [map("External", 5, 1, "female")] },
  );
  assert.equal(external.maps[0].gender, "female");
  assert.equal(external.maps[0].data[0].value, 5);
  await assert.rejects(
    () =>
      mcp.bodymap._handler(
        { db: { get: async () => null } },
        { caller: { subject: "owner" } },
      ),
    /Unauthorized/,
  );
  // Exercise-derived maps should not be mistaken for caller-supplied readiness.
  await assert.rejects(
    () =>
      mcp.bodymap._handler(
        { db: { get: async () => ({ _id: "owner" }) } },
        { caller: { subject: "owner" }, maps: [] },
      ),
    /one to four/,
  );
  const records = {
    gymSessions: [
      {
        _id: "session",
        userId: "owner",
        status: "completed",
        startedAt: window.start,
      },
    ],
    sessionExercises: [{ _id: "se", exerciseId: "exercise" }],
    exerciseSets: [
      { sessionExerciseId: "se", metrics: { kind: "strength", reps: 10 } },
      { sessionExerciseId: "se", metrics: { kind: "strength", reps: 0 } },
    ],
    exerciseMuscleActivations: [
      { muscleGroupId: "muscle", activationPercent: 50 },
    ],
  };
  const constraints = [];
  const db = {
    query: (table) => ({
      withIndex: (index, fn) => {
        const q = {
          eq: (...args) => {
            constraints.push([table, "eq", ...args]);
            return q;
          },
          gte: (...args) => {
            constraints.push([table, "gte", ...args]);
            return q;
          },
          lt: (...args) => {
            constraints.push([table, "lt", ...args]);
            return q;
          },
        };
        fn(q);
        return { take: async (n) => records[table].slice(0, n) };
      },
    }),
    get: async (id) =>
      id === "exercise" ? { name: "Curl" } : { name: "Biceps" },
  };
  const actual = await data.loadBodymapActivation({ db }, "owner", window);
  assert.equal(
    actual.data.find((row) => row.muscleId === "biceps_brachii").value,
    0.5,
  );
  assert.ok(
    constraints.some(
      (row) =>
        row[0] === "gymSessions" &&
        row[1] === "eq" &&
        row[2] === "userId" &&
        row[3] === "owner",
    ),
  );
  assert.ok(
    constraints.some(
      (row) =>
        row[1] === "lt" && row[2] === "startedAt" && row[3] === window.end,
    ),
  );
  records.gymSessions = Array.from({ length: 101 }, (_, i) => ({
    _id: String(i),
  }));
  await assert.rejects(
    () => data.loadBodymapActivation({ db }, "owner", window),
    /limit exceeded/,
  );
  // Optional preview output for visual inspection.
  if (process.env.BODYMAP_PREVIEW_DIR) {
    await fs.mkdir(process.env.BODYMAP_PREVIEW_DIR, { recursive: true });
    await fs.writeFile(
      path.join(process.env.BODYMAP_PREVIEW_DIR, "index.html"),
      ui.renderBodymapAppHtml({
        ...comparison,
        options: {
          ...comparison.options,
          showLabels: true,
          syncSelection: true,
        },
      }),
    );
    await fs.writeFile(
      path.join(process.env.BODYMAP_PREVIEW_DIR, "app.html"),
      ui.renderBodymapAppHtml(),
    );
    await fs.writeFile(
      path.join(process.env.BODYMAP_PREVIEW_DIR, "fixture.json"),
      JSON.stringify({
        ...comparison,
        options: {
          ...comparison.options,
          syncSelection: true,
          showLabels: true,
        },
      }),
    );
  }
  console.log(
    "MCP body-map regressions passed: data, normalization, resource retrieval, auth, bounded reads, and script escaping.",
  );
} finally {
  await fs.rm(temp, { recursive: true, force: true });
}
