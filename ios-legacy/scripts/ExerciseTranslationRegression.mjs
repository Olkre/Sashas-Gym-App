import assert from "node:assert/strict";
import { exerciseTranslationsUk, ukrainianExerciseTranslation } from "../../convex/exerciseTranslationsUk.ts";

const entries = Object.entries(exerciseTranslationsUk);
assert.equal(entries.length, 86);
assert.equal(entries.filter(([, value]) => value.description).length, 19);
const [id, source] = entries.find(([, value]) => value.description);
assert.deepEqual(ukrainianExerciseTranslation(id, source.sourceName, source.sourceDescription), {
  name: source.name,
  description: source.description,
});
assert.equal(ukrainianExerciseTranslation(id, source.sourceName, "edited description").description, null);
assert.equal(ukrainianExerciseTranslation(id, "edited name", source.sourceDescription), null);
assert.equal(ukrainianExerciseTranslation("unknown-id", source.sourceName, source.sourceDescription), null);
console.log("Exercise translation fallback checks passed.");
