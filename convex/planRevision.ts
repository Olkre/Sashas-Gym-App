import { v } from "convex/values";
import type { Infer } from "convex/values";
import { validateWorkoutPlan } from "./workoutToolValidators";

export const plannedSetValidator = v.object({
  targetId: v.optional(v.string()),
  role: v.optional(v.union(v.literal("warmup"), v.literal("working"))),
  reps: v.optional(v.number()),
  repsMax: v.optional(v.number()),
  weightLb: v.optional(v.number()),
  durationMinutes: v.optional(v.number()),
  distanceMiles: v.optional(v.number()),
  durationSeconds: v.optional(v.number()),
  notes: v.optional(v.string()),
});
export const plannedExerciseValidator = v.object({
  planExerciseId: v.optional(v.string()),
  exerciseId: v.optional(v.id("exercises")),
  exerciseName: v.string(),
  notes: v.optional(v.string()),
  sets: v.array(plannedSetValidator),
});
export type PlanSet = Infer<typeof plannedSetValidator>;
export type PlanExercise = Infer<typeof plannedExerciseValidator>;
export type PlanChange = {
  exerciseName: string;
  replaceWith?: string;
  remove?: boolean;
  notes?: string;
  sets?: PlanSet[];
};
export type PlanAddition = PlanExercise & { afterExerciseName?: string };

const key = (name: string) => name.trim().toLowerCase();

export function cleanPlanExercise(exercise: PlanExercise): PlanExercise {
  const notes = exercise.notes?.trim().slice(0, 1000);
  return {
    ...(exercise.planExerciseId ? { planExerciseId: exercise.planExerciseId } : {}),
    ...(exercise.exerciseId ? { exerciseId: exercise.exerciseId } : {}),
    exerciseName: exercise.exerciseName.trim().slice(0, 120),
    ...(notes ? { notes } : {}),
    sets: exercise.sets.map((set) => ({ ...set, ...(set.notes !== undefined ? { notes: set.notes.slice(0, 300) } : {}) })),
  };
}

/** Deterministic IDs let an unsaved legacy workout be reopened and edited. */
export function identifyPlanExercises(exercises: PlanExercise[], namespace = "legacy"): PlanExercise[] {
  return exercises.map((exercise, index) => {
    const planExerciseId = exercise.planExerciseId ?? `${namespace}-exercise-${index}`;
    return {
      ...exercise, planExerciseId,
      sets: exercise.sets.map((set, targetIndex) => ({
        ...set, targetId: set.targetId ?? `${namespace}-target-${index}-${targetIndex}`,
      })),
    };
  });
}

/**
 * Applies targeted edits to a saved plan without resending it. Exercises that
 * are not named stay exactly as they are and keep their position; a replaced
 * exercise keeps its slot. Any unknown name aborts with no change.
 */
export function revisePlanExercises(current: PlanExercise[], changes: PlanChange[] = [], additions: PlanAddition[] = []): PlanExercise[] {
  const exercises = current.map((exercise) => ({ ...exercise }));
  const indexOf = (name: string) => {
    const index = exercises.findIndex((exercise) => key(exercise.exerciseName) === key(name));
    if (index === -1) {
      throw new Error(`"${name}" is not in this plan. Plan exercises: ${exercises.map((exercise) => exercise.exerciseName).join(", ") || "none"}.`);
    }
    return index;
  };
  for (const change of changes) {
    const index = indexOf(change.exerciseName);
    if (change.remove) {
      exercises.splice(index, 1);
      continue;
    }
    const previous = exercises[index];
    const replacement = change.replaceWith?.trim();
    const renamed = !!replacement && key(replacement) !== key(previous.exerciseName);
    if (renamed && exercises.some((exercise, other) => other !== index && key(exercise.exerciseName) === key(replacement!))) {
      throw new Error(`"${replacement}" is already in this plan.`);
    }
    // Loads rarely transfer between lifts: without new sets, a swap keeps the
    // rep scheme and drops the old exercise's weights and notes.
    const sets = change.sets ?? (renamed ? previous.sets.map(({ weightLb: _weight, notes: _notes, targetId: _targetId, ...rest }) => rest) : previous.sets);
    const notes = change.notes ?? (renamed ? undefined : previous.notes);
    exercises[index] = {
      ...previous,
      exerciseName: renamed ? replacement! : previous.exerciseName,
      exerciseId: renamed ? undefined : previous.exerciseId,
      notes,
      sets,
    };
  }
  for (const { afterExerciseName, ...exercise } of additions) {
    if (exercises.some((existing) => key(existing.exerciseName) === key(exercise.exerciseName))) {
      throw new Error(`"${exercise.exerciseName}" is already in this plan. Change it instead of adding it again.`);
    }
    if (afterExerciseName) exercises.splice(indexOf(afterExerciseName) + 1, 0, exercise);
    else exercises.push(exercise);
  }
  if (!exercises.length) throw new Error("A plan needs at least one exercise.");
  if (exercises.some((exercise) => !exercise.exerciseName.trim() || !exercise.sets.length)) {
    throw new Error("Each exercise needs a name and at least one set.");
  }
  validateWorkoutPlan(exercises);
  return exercises.map(cleanPlanExercise);
}
