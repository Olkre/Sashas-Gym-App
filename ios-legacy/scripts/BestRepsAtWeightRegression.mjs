import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createRequire } from "node:module";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const modelsPath = path.join(root, "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsModels.swift");
const setRulerPath = path.join(root, "ios-legacy/SGym/Components/FitnessRuler/SetRulerPicker.swift");
const recordsPath = path.join(root, "ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsRulerRecords.swift");
const webHelperPath = path.join(root, "web/src/bestRepsAtWeight.ts");

const models = fs.readFileSync(modelsPath, "utf8");
const setRuler = fs.readFileSync(setRulerPath, "utf8");
const records = fs.readFileSync(recordsPath, "utf8");
const webHelper = fs.readFileSync(webHelperPath, "utf8");

assert.match(models, /static func bestReps\(at targetWeight: Double, history: \[HistoricalSet\]\)/);
assert.match(models, /heavierFloor/);
assert.match(models, /interpolated/);
assert.match(setRuler, /HistoricalSet\.bestReps\(at: weight, performances: repHistory\)/);
assert.match(setRuler, /bestRepsAtSelectedWeight/);
assert.match(records, /HistoricalSet\.bestReps\(at: weight, performances: performances\)/);
assert.match(webHelper, /export function bestRepsAtWeight/);

const require = createRequire(import.meta.url);
const { stripTypeScriptTypes } = require("node:module");
const tmpDir = fs.mkdtempSync(path.join(root, "ios-legacy/scripts/.best-reps-"));
const compiled = path.join(tmpDir, "bestRepsAtWeight.mjs");
try {
  fs.writeFileSync(compiled, stripTypeScriptTypes(webHelper));
  const { bestRepsAtWeight } = await import(pathToFileURL(compiled).href);

  const asMap = (pairs) => new Map(pairs.map(([weight, reps]) => [weight, Array.isArray(reps) ? reps : [reps]]));

  assert.equal(bestRepsAtWeight(asMap([[250, [2, 1]]]), 250), 2);
  assert.equal(
    bestRepsAtWeight(
      asMap([
        [250, 2],
        [260, 5],
      ]),
      250,
    ),
    5,
  );
  assert.equal(
    bestRepsAtWeight(
      asMap([
        [240, 8],
        [260, 2],
      ]),
      250,
    ),
    5,
  );
  assert.equal(
    bestRepsAtWeight(
      asMap([
        [240, 8],
        [250, 2],
        [260, 2],
      ]),
      250,
    ),
    5,
  );
  assert.equal(bestRepsAtWeight(asMap([[225, 6]]), 200), 6);
  assert.equal(
    bestRepsAtWeight(
      asMap([
        [225, 10],
        [245, 3],
      ]),
      225,
    ),
    10,
  );
  assert.equal(bestRepsAtWeight(asMap([]), 250), undefined);
  assert.equal(bestRepsAtWeight(asMap([[135, 5]]), 0), undefined);

  console.log("PASS: BestRepsAtWeightRegression exact, heavier floor, interpolation, and iOS wiring");
} finally {
  fs.rmSync(tmpDir, { recursive: true, force: true });
}
