import { v } from "convex/values";

const strengthSet = v.object({ reps: v.number(), weightLb: v.optional(v.number()), notes: v.optional(v.string()) });
const holdSet = v.object({ durationSeconds: v.number(), weightLb: v.optional(v.number()), notes: v.optional(v.string()) });

// Mutually exclusive shapes prevent models from filling unrelated metrics with
// zero (or inventing distance/duration for a strength set during error repair).
export const completeWorkoutSetValidator = v.union(
  strengthSet,
  v.object({ durationMinutes: v.optional(v.number()), distanceMiles: v.optional(v.number()), calories: v.optional(v.number()), effort: v.optional(v.number()), notes: v.optional(v.string()) }),
  v.object({ durationSeconds: v.number(), quality: v.optional(v.number()), weightLb: v.optional(v.number()), notes: v.optional(v.string()) }),
);
// One change to a completed workout. Exercises left out of an edit stay as
// they are. `remove: true` (with sets null or omitted) deletes the exercise.
// `sets` replaces all of its sets, or adds the exercise if it is new.
// `updateSets` edits or removes single sets by their 1-based position as read
// from sgym_session_details, and `addSets` appends sets after the last one.
export const editSessionExerciseValidator = v.object({
  exerciseName: v.string(),
  notes: v.optional(v.string()),
  remove: v.optional(v.boolean()),
  sets: v.optional(v.union(v.array(completeWorkoutSetValidator), v.null())),
  updateSets: v.optional(
    v.array(
      v.object({
        setNumber: v.number(),
        remove: v.optional(v.boolean()),
        set: v.optional(v.union(completeWorkoutSetValidator, v.null())),
      }),
    ),
  ),
  addSets: v.optional(v.array(completeWorkoutSetValidator)),
});
export const workoutPlanSetValidator = v.union(
  strengthSet,
  v.object({ durationMinutes: v.optional(v.number()), distanceMiles: v.optional(v.number()), notes: v.optional(v.string()) }),
  holdSet,
);

const suggestionRole = v.optional(v.union(v.literal("warmup"), v.literal("working")));
const sessionSetSuggestionFields = {
  role: suggestionRole,
  reps: v.optional(v.number()),
  weightLb: v.optional(v.number()),
  durationSeconds: v.optional(v.number()),
  durationMinutes: v.optional(v.number()),
  distanceMiles: v.optional(v.number()),
};
export const sessionSetSuggestionInput = v.object(sessionSetSuggestionFields);
export const sessionSetSuggestion = v.object({ ...sessionSetSuggestionFields, suggestionId: v.string() });

export function validateWorkoutPlan(exercises: Array<{ sets: Array<Record<string, unknown>> }>) {
  if (!exercises.length || exercises.length > 50) throw new Error("A plan must contain 1–50 exercises.");
  for (const exercise of exercises) {
    if (!exercise.sets.length || exercise.sets.length > 50) throw new Error("Each planned exercise must contain 1–50 sets.");
    for (const set of exercise.sets) {
      for (const field of ["reps", "durationMinutes", "durationSeconds"]) {
        if (set[field] !== undefined && (typeof set[field] !== "number" || !Number.isFinite(set[field]) || (set[field] as number) <= 0)) throw new Error(`Plan ${field} must be positive.`);
      }
      for (const field of ["distanceMiles", "weightLb"]) {
        if (set[field] !== undefined && (typeof set[field] !== "number" || !Number.isFinite(set[field]) || (set[field] as number) < 0)) throw new Error(`Plan ${field} cannot be negative.`);
      }
      if (!["reps", "durationMinutes", "durationSeconds", "distanceMiles"].some((field) => typeof set[field] === "number" && (set[field] as number) > 0)) throw new Error("Every planned set needs reps, duration, or distance. Omit unrelated metrics; do not invent values.");
    }
  }
}
