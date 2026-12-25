import type { MuscleWorkLevel } from "./MaleBody";

export type DemoExercise = {
  id: string;
  name: string;
  category: string;
  /** Muscle where the shockwave originates. */
  originMuscleId: number;
  /** Muscles trained per set — each value is the work-level bump (usually 1). */
  muscles: Record<number, number>;
};

export const MUSCLE_NAMES: Record<number, string> = {
  1: "Lower Chest",
  2: "Upper Chest",
  3: "Triceps",
  4: "Front Delts",
  5: "Side Delts",
  6: "Biceps",
  7: "Lats",
  8: "Rear Delts",
  9: "Forearms",
  10: "Abs",
  11: "Obliques",
  12: "Hamstrings",
  13: "Quads",
  14: "Glutes",
  15: "Traps",
  16: "Calves",
  17: "Lower Back",
};

export const DEMO_EXERCISES: DemoExercise[] = [
  {
    id: "bench-press",
    name: "Bench Press",
    category: "Push",
    originMuscleId: 1,
    muscles: { 1: 1, 2: 1, 3: 1, 4: 1 },
  },
  {
    id: "incline-press",
    name: "Incline Press",
    category: "Push",
    originMuscleId: 2,
    muscles: { 2: 1, 3: 1, 4: 1 },
  },
  {
    id: "overhead-press",
    name: "Overhead Press",
    category: "Push",
    originMuscleId: 4,
    muscles: { 4: 1, 5: 1, 3: 1 },
  },
  {
    id: "lateral-raises",
    name: "Lateral Raises",
    category: "Push",
    originMuscleId: 5,
    muscles: { 5: 1 },
  },
  {
    id: "tricep-pushdown",
    name: "Tricep Pushdown",
    category: "Push",
    originMuscleId: 3,
    muscles: { 3: 1 },
  },
  {
    id: "pull-ups",
    name: "Pull-Ups",
    category: "Pull",
    originMuscleId: 7,
    muscles: { 7: 1, 6: 1, 8: 1 },
  },
  {
    id: "barbell-row",
    name: "Barbell Row",
    category: "Pull",
    originMuscleId: 7,
    muscles: { 7: 1, 8: 1, 6: 1, 15: 1, 17: 1 },
  },
  {
    id: "lat-pulldown",
    name: "Lat Pulldown",
    category: "Pull",
    originMuscleId: 7,
    muscles: { 7: 1, 6: 1 },
  },
  {
    id: "face-pulls",
    name: "Face Pulls",
    category: "Pull",
    originMuscleId: 8,
    muscles: { 8: 1, 15: 1 },
  },
  {
    id: "barbell-curl",
    name: "Barbell Curl",
    category: "Arms",
    originMuscleId: 6,
    muscles: { 6: 1, 9: 1 },
  },
  {
    id: "back-squat",
    name: "Back Squat",
    category: "Legs",
    originMuscleId: 13,
    muscles: { 13: 1, 14: 1, 17: 1 },
  },
  {
    id: "romanian-deadlift",
    name: "Romanian Deadlift",
    category: "Legs",
    originMuscleId: 12,
    muscles: { 12: 1, 14: 1, 17: 1 },
  },
  {
    id: "leg-press",
    name: "Leg Press",
    category: "Legs",
    originMuscleId: 13,
    muscles: { 13: 1, 14: 1 },
  },
  {
    id: "hip-thrust",
    name: "Hip Thrust",
    category: "Legs",
    originMuscleId: 14,
    muscles: { 14: 1, 12: 1 },
  },
  {
    id: "calf-raises",
    name: "Calf Raises",
    category: "Legs",
    originMuscleId: 16,
    muscles: { 16: 1 },
  },
  {
    id: "deadlift",
    name: "Deadlift",
    category: "Full Body",
    originMuscleId: 17,
    muscles: { 12: 1, 14: 1, 15: 1, 17: 1 },
  },
  {
    id: "cable-crunch",
    name: "Cable Crunch",
    category: "Core",
    originMuscleId: 10,
    muscles: { 10: 1, 11: 1 },
  },
  {
    id: "hanging-leg-raise",
    name: "Hanging Leg Raise",
    category: "Core",
    originMuscleId: 10,
    muscles: { 10: 1, 11: 1 },
  },
];

export const accumulateExerciseWork = (
  workLevels: Record<number, MuscleWorkLevel>,
  exercise: DemoExercise,
): Record<number, MuscleWorkLevel> => {
  const next = { ...workLevels };

  for (const [muscleId, increment] of Object.entries(exercise.muscles)) {
    const id = Number(muscleId);
    const current = next[id] ?? 0;
    next[id] = Math.min(4, current + increment) as MuscleWorkLevel;
  }

  return next;
};
