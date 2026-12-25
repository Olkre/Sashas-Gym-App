/** Non-blank set rules shared with sgym_weekly_focus. */
export const MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT = 120;
export const MUSCLE_OVERVIEW_CATEGORY_TARGET_PERIOD_DAYS = 7;
export const MUSCLE_OVERVIEW_TARGETS_NOTE =
  "Weekly set targets are stored on muscle categories, not individual muscles. targetSets and remainingSets are null. categoryTargetSets is that category's weekly goal (categoryTargetPeriodDays is 7). categoryCurrentSets counts non-blank sets in the requested window using the same primary-category credit as sgym_weekly_focus: each exercise's sets go to its highest-activation category.";

const DAY_MS = 24 * 60 * 60 * 1000;
const DEFAULT_DAYS = 7;
const MAX_DAYS = 365;
const DEFAULT_DIRECT_THRESHOLD = 50;

export type MuscleOverviewWork<ExerciseId extends string = string> = {
  exerciseId: ExerciseId;
  exerciseName: string;
  meaningfulSets: number;
  startedAt: number;
  /** False when this work only updates lastTrainedAt. */
  inWindow: boolean;
};

export type MuscleOverviewExercise<ExerciseId extends string = string> = {
  exerciseId: ExerciseId;
  exerciseName: string;
  activationPercent: number;
  directSets: number;
  weightedSets: number;
};

export type MuscleOverviewMuscle<
  MuscleId extends string = string,
  CategoryId extends string = string,
  ExerciseId extends string = string,
> = {
  id: MuscleId;
  name: string;
  categoryId: CategoryId | null;
  categoryName: string | null;
  directSets: number;
  weightedSets: number;
  targetSets: null;
  remainingSets: null;
  categoryTargetSets: number | null;
  categoryCurrentSets: number | null;
  categoryRemainingSets: number | null;
  lastTrainedAt: string | null;
  exercises: MuscleOverviewExercise<ExerciseId>[];
};

export type MuscleOverviewResult<
  MuscleId extends string = string,
  CategoryId extends string = string,
  ExerciseId extends string = string,
> = {
  days: number;
  since: string;
  directSetThresholdPercent: number;
  includeUnfinishedSession: boolean;
  unfinishedSessionIncluded: boolean;
  perMuscleTargetsSupported: false;
  categoryTargetPeriodDays: 7;
  lastTrainedOlderSessionLimit: number;
  targetsNote: string;
  muscles: MuscleOverviewMuscle<MuscleId, CategoryId, ExerciseId>[];
};

type OverviewInput<
  MuscleId extends string,
  CategoryId extends string,
  ExerciseId extends string,
> = {
  now: number;
  days: number;
  directSetThresholdPercent: number;
  includeUnfinishedSession: boolean;
  unfinishedSessionIncluded: boolean;
  muscles: Array<{ id: MuscleId; name: string; categoryId: CategoryId | null }>;
  categories: Array<{ id: CategoryId; name: string; order: number; goalSetsPerWeek: number }>;
  goals: Array<{
    categoryId: CategoryId;
    targetValue: number;
    updatedAt: number;
    isActive: boolean;
    goalType: string;
  }>;
  activations: Array<{
    exerciseId: ExerciseId;
    muscleGroupId: MuscleId;
    activationPercent: number | null;
  }>;
  work: MuscleOverviewWork<ExerciseId>[];
};

function positive(value: unknown): boolean {
  return typeof value === "number" && Number.isFinite(value) && value > 0;
}

/**
 * True when a set should count toward muscle totals.
 * Strength sets need reps or weight above 0. Holds need duration.
 * Cardio needs duration or distance. Activity needs duration.
 */
export function isCountableSetMetrics(metrics: unknown): boolean {
  if (!metrics || typeof metrics !== "object") return false;
  const row = metrics as Record<string, unknown>;
  if (row.kind === "strength") return positive(row.reps) || positive(row.weightLb);
  if (row.kind === "holds") return positive(row.durationSeconds);
  if (row.kind === "cardio") return positive(row.durationMinutes) || positive(row.distanceMiles);
  if (row.kind === "activity") return positive(row.durationMinutes);
  return false;
}

/** Clamp a rolling window to 1–365 days. Missing or invalid values become 7. */
export function clampMuscleOverviewDays(days: number | undefined): number {
  if (days === undefined || !Number.isFinite(days)) return DEFAULT_DAYS;
  return Math.max(1, Math.min(MAX_DAYS, Math.floor(days)));
}

/** Clamp the direct-set activation cutoff to 0–100. Missing or invalid values become 50. */
export function clampDirectSetThreshold(value: number | undefined): number {
  if (value === undefined || !Number.isFinite(value)) return DEFAULT_DIRECT_THRESHOLD;
  return Math.max(0, Math.min(100, value));
}

/** Muscles that can ever receive a last-trained timestamp from the current library. */
export function muscleIdsWithPositiveActivation<MuscleId extends string>(
  activations: Array<{ muscleGroupId: MuscleId; activationPercent: number | null }>,
): Set<MuscleId> {
  const ids = new Set<MuscleId>();
  for (const activation of activations) {
    if (rawPercent(activation.activationPercent) > 0) ids.add(activation.muscleGroupId);
  }
  return ids;
}

function rawPercent(value: number | null | undefined): number {
  if (value === undefined || value === null) return 100;
  if (!Number.isFinite(value)) return 0;
  return value;
}

function clampedPercent(value: number): number {
  return Math.max(0, Math.min(100, value));
}

function roundSets(value: number): number {
  return Math.round(value * 100) / 100;
}

type MuscleActivation<MuscleId extends string> = {
  muscleGroupId: MuscleId;
  percent: number;
};

function activationsForExercise<
  MuscleId extends string,
  ExerciseId extends string,
>(
  rows: Array<{ muscleGroupId: MuscleId; percent: number }> | undefined,
): MuscleActivation<MuscleId>[] {
  if (!rows) return [];
  const ordered: MuscleActivation<MuscleId>[] = [];
  const indexByMuscle = new Map<MuscleId, number>();
  for (const row of rows) {
    const existing = indexByMuscle.get(row.muscleGroupId);
    if (existing === undefined) {
      indexByMuscle.set(row.muscleGroupId, ordered.length);
      ordered.push({ muscleGroupId: row.muscleGroupId, percent: row.percent });
      continue;
    }
    const current = ordered[existing];
    if (current && row.percent > current.percent) current.percent = row.percent;
  }
  return ordered;
}

function primaryCategory<MuscleId extends string, CategoryId extends string>(
  activations: MuscleActivation<MuscleId>[],
  categoryByMuscle: Map<MuscleId, CategoryId>,
): CategoryId | null {
  const scores = new Map<CategoryId, number>();
  for (const activation of activations) {
    const categoryId = categoryByMuscle.get(activation.muscleGroupId);
    if (categoryId === undefined) continue;
    const previous = scores.get(categoryId);
    if (previous === undefined || activation.percent > previous) {
      scores.set(categoryId, activation.percent);
    }
  }
  let best: CategoryId | null = null;
  let bestScore = -Infinity;
  for (const [categoryId, score] of scores) {
    if (score > bestScore) {
      best = categoryId;
      bestScore = score;
    }
  }
  return best;
}

/**
 * Build the per-muscle rolling-window overview.
 * Muscles absent from `work` are still returned with 0 sets.
 * `inWindow: false` work updates lastTrainedAt only.
 */
export function buildMuscleOverview<
  MuscleId extends string,
  CategoryId extends string,
  ExerciseId extends string,
>(
  input: OverviewInput<MuscleId, CategoryId, ExerciseId>,
): MuscleOverviewResult<MuscleId, CategoryId, ExerciseId> {
  const days = clampMuscleOverviewDays(input.days);
  const threshold = clampDirectSetThreshold(input.directSetThresholdPercent);
  const since = input.now - days * DAY_MS;

  const categoryById = new Map(input.categories.map((category) => [category.id, category]));
  const categoryByMuscle = new Map<MuscleId, CategoryId>();
  for (const muscle of input.muscles) {
    if (muscle.categoryId !== null && categoryById.has(muscle.categoryId)) {
      categoryByMuscle.set(muscle.id, muscle.categoryId);
    }
  }

  const goalByCategory = new Map<CategoryId, { targetValue: number; updatedAt: number }>();
  for (const goal of input.goals) {
    if (!goal.isActive || goal.goalType !== "muscle") continue;
    if (!categoryById.has(goal.categoryId)) continue;
    const existing = goalByCategory.get(goal.categoryId);
    if (!existing || goal.updatedAt > existing.updatedAt) {
      goalByCategory.set(goal.categoryId, {
        targetValue: goal.targetValue,
        updatedAt: goal.updatedAt,
      });
    }
  }

  const activationsByExercise = new Map<ExerciseId, Array<{ muscleGroupId: MuscleId; percent: number }>>();
  for (const activation of input.activations) {
    const rows = activationsByExercise.get(activation.exerciseId) ?? [];
    rows.push({
      muscleGroupId: activation.muscleGroupId,
      percent: rawPercent(activation.activationPercent),
    });
    activationsByExercise.set(activation.exerciseId, rows);
  }

  const knownMuscles = new Set(input.muscles.map((muscle) => muscle.id));
  type ExerciseAccum = {
    exerciseId: ExerciseId;
    exerciseName: string;
    activationPercent: number;
    directSets: number;
    weightedSets: number;
  };
  const totals = new Map<
    MuscleId,
    {
      directSets: number;
      weightedSets: number;
      lastTrainedAt: number | null;
      exercises: Map<ExerciseId, ExerciseAccum>;
    }
  >();
  for (const muscle of input.muscles) {
    totals.set(muscle.id, {
      directSets: 0,
      weightedSets: 0,
      lastTrainedAt: null,
      exercises: new Map(),
    });
  }
  const categoryCurrent = new Map<CategoryId, number>();

  for (const entry of input.work) {
    if (!(entry.meaningfulSets > 0)) continue;
    const activations = activationsForExercise(activationsByExercise.get(entry.exerciseId));
    if (entry.inWindow) {
      const categoryId = primaryCategory(activations, categoryByMuscle);
      if (categoryId !== null) {
        categoryCurrent.set(categoryId, (categoryCurrent.get(categoryId) ?? 0) + entry.meaningfulSets);
      }
    }
    for (const activation of activations) {
      if (!knownMuscles.has(activation.muscleGroupId) || !(activation.percent > 0)) continue;
      const total = totals.get(activation.muscleGroupId);
      if (!total) continue;
      if (total.lastTrainedAt === null || entry.startedAt > total.lastTrainedAt) {
        total.lastTrainedAt = entry.startedAt;
      }
      if (!entry.inWindow) continue;
      const weighted = entry.meaningfulSets * (clampedPercent(activation.percent) / 100);
      if (activation.percent >= threshold) total.directSets += entry.meaningfulSets;
      total.weightedSets += weighted;
      const exercise = total.exercises.get(entry.exerciseId) ?? {
        exerciseId: entry.exerciseId,
        exerciseName: entry.exerciseName,
        activationPercent: activation.percent,
        directSets: 0,
        weightedSets: 0,
      };
      if (entry.exerciseName && !exercise.exerciseName) exercise.exerciseName = entry.exerciseName;
      if (activation.percent >= threshold) exercise.directSets += entry.meaningfulSets;
      exercise.weightedSets += weighted;
      total.exercises.set(entry.exerciseId, exercise);
    }
  }

  const muscles = input.muscles.map((muscle) => {
    const total = totals.get(muscle.id)!;
    const categoryId = categoryByMuscle.get(muscle.id) ?? null;
    const category = categoryId === null ? undefined : categoryById.get(categoryId);
    const categoryTargetSets = category
      ? goalByCategory.get(category.id)?.targetValue ?? category.goalSetsPerWeek
      : null;
    const categoryCurrentSets = category ? categoryCurrent.get(category.id) ?? 0 : null;
    const exercises = [...total.exercises.values()]
      .filter((exercise) => exercise.directSets > 0 || exercise.weightedSets > 0)
      .map((exercise) => ({
        exerciseId: exercise.exerciseId,
        exerciseName: exercise.exerciseName || "Exercise",
        activationPercent: exercise.activationPercent,
        directSets: exercise.directSets,
        weightedSets: roundSets(exercise.weightedSets),
      }))
      .sort(
        (a, b) =>
          b.weightedSets - a.weightedSets ||
          b.directSets - a.directSets ||
          a.exerciseName.localeCompare(b.exerciseName),
      );
    return {
      id: muscle.id,
      name: muscle.name,
      categoryId,
      categoryName: category?.name ?? null,
      directSets: total.directSets,
      weightedSets: roundSets(total.weightedSets),
      targetSets: null,
      remainingSets: null,
      categoryTargetSets,
      categoryCurrentSets,
      categoryRemainingSets:
        categoryTargetSets === null || categoryCurrentSets === null
          ? null
          : Math.max(0, categoryTargetSets - categoryCurrentSets),
      lastTrainedAt: total.lastTrainedAt === null ? null : new Date(total.lastTrainedAt).toISOString(),
      exercises,
    };
  });

  muscles.sort((a, b) => {
    const aCategory = a.categoryId === null ? undefined : categoryById.get(a.categoryId);
    const bCategory = b.categoryId === null ? undefined : categoryById.get(b.categoryId);
    const aOrder = aCategory?.order ?? Number.MAX_SAFE_INTEGER;
    const bOrder = bCategory?.order ?? Number.MAX_SAFE_INTEGER;
    if (aOrder !== bOrder) return aOrder - bOrder;
    const categoryName = (a.categoryName ?? "").localeCompare(b.categoryName ?? "");
    if (categoryName !== 0) return categoryName;
    return a.name.localeCompare(b.name);
  });

  return {
    days,
    since: new Date(since).toISOString(),
    directSetThresholdPercent: threshold,
    includeUnfinishedSession: input.includeUnfinishedSession,
    unfinishedSessionIncluded: input.unfinishedSessionIncluded,
    perMuscleTargetsSupported: false,
    categoryTargetPeriodDays: MUSCLE_OVERVIEW_CATEGORY_TARGET_PERIOD_DAYS,
    lastTrainedOlderSessionLimit: MUSCLE_OVERVIEW_OLDER_SESSION_LIMIT,
    targetsNote: MUSCLE_OVERVIEW_TARGETS_NOTE,
    muscles,
  };
}
