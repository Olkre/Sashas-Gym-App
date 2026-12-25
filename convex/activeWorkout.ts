import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { ConvexError, type Infer } from "convex/values";
import type { sessionSetSuggestionInput } from "./workoutToolValidators";
import { completeSessionForUser, describeWorkoutSet } from "./home";
import {
  assertCommitSetMetrics,
  commitMetricsKind,
  createEmptyMetrics,
  insertEmptySetForUser,
  removeExerciseFromSessionForUser,
  removeSetForUser,
  reorderSessionExercisesForUser,
  setHasLoggedWork,
  updateSessionExerciseNotesForUser,
  updateSetForUser,
} from "./sessions";

export const NO_ACTIVE_WORKOUT = "No active workout. Call sgym_start_session first.";
const NOTE_LIMIT = 2000;

type MetricInput = {
  reps?: number;
  weightLb?: number;
  durationMinutes?: number;
  distanceMiles?: number;
  calories?: number;
  effort?: number;
  durationSeconds?: number;
  quality?: number;
};

type WritableMetrics = Parameters<typeof updateSetForUser>[3];

function fieldsForKind(kind: WritableMetrics["kind"]): Array<keyof MetricInput> {
  if (kind === "strength") return ["reps", "weightLb"];
  if (kind === "cardio") return ["durationMinutes", "distanceMiles", "calories", "effort"];
  if (kind === "activity") return ["durationMinutes", "effort"];
  return ["durationSeconds", "quality", "weightLb"];
}

function providedMetricKeys(input: MetricInput): Array<keyof MetricInput> {
  return (Object.keys(input) as Array<keyof MetricInput>).filter((key) => input[key] !== undefined);
}

function mergeMetrics(
  kind: WritableMetrics["kind"],
  existing: unknown,
  input: MetricInput,
  completed: boolean | undefined,
): WritableMetrics {
  const provided = providedMetricKeys(input);
  for (const key of provided) {
    if (!fieldsForKind(kind).includes(key)) {
      throw new Error(`This exercise uses ${kind} sets. ${key} does not apply.`);
    }
  }
  if (completed === false) {
    if (provided.length > 0) {
      throw new Error("Send completed=false to clear a set, or send new values, not both.");
    }
    return createEmptyMetrics(kind);
  }
  const current = existing as { kind?: string } | null;
  const base = current && current.kind === kind ? { ...current } : createEmptyMetrics(kind);
  const next = { ...base } as WritableMetrics & MetricInput;
  for (const key of provided) {
    next[key] = input[key];
  }
  assertCommitSetMetrics(next, kind);
  if (completed === true && !setHasLoggedWork(next)) {
    throw new Error("Provide reps, weight, or duration to mark the set complete.");
  }
  return next;
}

async function requireActiveSession(ctx: MutationCtx, userId: Id<"users">): Promise<Doc<"gymSessions">> {
  if (!(await ctx.db.get(userId))) throw new Error("Unauthorized");
  const session = await ctx.db
    .query("gymSessions")
    .withIndex("by_user_status_started_at", (q) => q.eq("userId", userId).eq("status", "active"))
    .order("desc")
    .first();
  if (!session) throw new ConvexError(NO_ACTIVE_WORKOUT);
  return session;
}

async function setsForExercise(ctx: MutationCtx, sessionExerciseId: Id<"sessionExercises">) {
  const sets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session_exercise_order", (q) => q.eq("sessionExerciseId", sessionExerciseId))
    .collect();
  return [...sets].sort((a, b) => a.order - b.order || String(a._id).localeCompare(String(b._id)));
}

async function resolveExercise(
  ctx: MutationCtx,
  session: Doc<"gymSessions">,
  args: { sessionExerciseId?: Id<"sessionExercises">; exerciseName?: string },
) {
  if (args.sessionExerciseId && args.exerciseName?.trim()) {
    throw new Error("Provide either sessionExerciseId or exerciseName, not both.");
  }
  if (args.sessionExerciseId) {
    const row = await ctx.db.get(args.sessionExerciseId);
    if (!row || row.sessionId !== session._id) throw new Error("Exercise not found in the active workout.");
    const exercise = await ctx.db.get(row.exerciseId);
    if (!exercise) throw new Error("Exercise not found in the active workout.");
    return { row, exercise };
  }
  const exerciseName = args.exerciseName?.trim() ?? "";
  if (!exerciseName) throw new Error("Provide a sessionExerciseId or an exact exerciseName.");
  const exercise = await ctx.db.query("exercises").withIndex("by_name", (q) => q.eq("name", exerciseName)).first();
  if (!exercise || exercise.isArchived) {
    throw new Error(`Exercise "${exerciseName}" was not found. Use the name returned by sgym_unfinished_session.`);
  }
  const row = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_exercise", (q) => q.eq("sessionId", session._id).eq("exerciseId", exercise._id))
    .first();
  if (!row) {
    throw new Error(`"${exercise.name}" is not in the active workout. Add it with sgym_add_exercise_to_unfinished_session first.`);
  }
  return { row, exercise };
}

export async function suggestSetsForActiveWorkout(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: {
    sessionExerciseId: Id<"sessionExercises">;
    sets: Array<Infer<typeof sessionSetSuggestionInput>>;
  },
) {
  const session = await requireActiveSession(ctx, userId);
  const { row, exercise } = await resolveExercise(ctx, session, args);
  const existing = row.setSuggestions ?? [];
  if (args.sets.length === 0 || existing.length + args.sets.length > 50) {
    throw new Error("Send at least one set. Each exercise can have up to 50 pending suggestions.");
  }
  const kind = commitMetricsKind(exercise.exerciseType);
  const required = kind === "strength" ? "reps" : kind === "holds" ? "durationSeconds" : "durationMinutes";
  const suggestions = args.sets.map(({ role, ...values }) => {
    mergeMetrics(kind, null, values, undefined);
    if ((values[required] ?? 0) < (required === "durationMinutes" ? 1 / 60 : 1)) {
      throw new Error(`Provide a positive ${required} target of at least one rep or second.`);
    }
    if (Object.values(values).some((value) => (value ?? 0) > Number.MAX_SAFE_INTEGER / 60)) {
      throw new Error("Set target is too large.");
    }
    return { ...values, role, suggestionId: crypto.randomUUID() };
  });
  await ctx.db.patch(row._id, { setSuggestions: [...existing, ...suggestions] });
  return { sessionId: session._id, sessionExerciseId: row._id, exerciseName: exercise.name, suggestions };
}

async function resolveSet(
  ctx: MutationCtx,
  session: Doc<"gymSessions">,
  args: {
    setId?: Id<"exerciseSets">;
    sessionExerciseId?: Id<"sessionExercises">;
    exerciseName?: string;
    setOrder?: number;
  },
) {
  const hasExercise = args.sessionExerciseId !== undefined || Boolean(args.exerciseName?.trim());
  if (args.setId && (hasExercise || args.setOrder !== undefined)) {
    throw new Error("Provide either setId or an exercise with setOrder, not both.");
  }
  if (args.setId) {
    const set = await ctx.db.get(args.setId);
    if (!set || set.sessionId !== session._id) throw new Error("Set not found in the active workout.");
    return set;
  }
  if (args.setOrder === undefined) throw new Error("Provide a setId, or an exercise and setOrder.");
  if (!Number.isInteger(args.setOrder) || args.setOrder < 1) {
    throw new Error("setOrder must be a whole number starting at 1.");
  }
  const { row } = await resolveExercise(ctx, session, args);
  const sets = await setsForExercise(ctx, row._id);
  const set = sets[args.setOrder - 1];
  if (!set) {
    throw new Error(`setOrder ${args.setOrder} is out of range. This exercise has ${sets.length} sets.`);
  }
  return set;
}

function described(set: Doc<"exerciseSets">, sets: Doc<"exerciseSets">[]) {
  const position = sets.findIndex((candidate) => candidate._id === set._id);
  return describeWorkoutSet(set, position + 1);
}

function assertNoteLength(notes: string | undefined, label: "Set note" | "Exercise note") {
  if (notes !== undefined && notes.length > NOTE_LIMIT) {
    throw new Error(`${label} must be ${NOTE_LIMIT} characters or fewer`);
  }
}

export async function addSetToActiveWorkout(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: MetricInput & {
    sessionExerciseId?: Id<"sessionExercises">;
    exerciseName?: string;
    notes?: string;
  },
) {
  const session = await requireActiveSession(ctx, userId);
  const { row, exercise } = await resolveExercise(ctx, session, args);
  assertNoteLength(args.notes, "Set note");
  const kind = commitMetricsKind(exercise.exerciseType);
  const before = await setsForExercise(ctx, row._id);
  const trailing = before[before.length - 1];
  const input = metricInput(args);
  const hasValues = providedMetricKeys(input).length > 0 || args.notes !== undefined;
  let setId: Id<"exerciseSets">;
  let inserted: boolean;
  if (!hasValues) {
    if (trailing && !setHasLoggedWork(trailing.metrics)) {
      return exerciseResult(session, row, exercise, described(trailing, before), false);
    }
    const created = await insertEmptySetForUser(ctx, userId, row._id);
    setId = created.setId;
    inserted = true;
  } else {
    const metrics = mergeMetrics(kind, trailing && !setHasLoggedWork(trailing.metrics) ? trailing.metrics : undefined, input, undefined);
    if (trailing && !setHasLoggedWork(trailing.metrics)) {
      setId = trailing._id;
      inserted = false;
    } else {
      const created = await insertEmptySetForUser(ctx, userId, row._id);
      setId = created.setId;
      inserted = true;
    }
    await updateSetForUser(ctx, userId, setId, metrics, args.notes);
  }
  const set = await ctx.db.get(setId);
  if (!set) throw new Error("Set not found in the active workout.");
  const sets = await setsForExercise(ctx, row._id);
  return exerciseResult(session, row, exercise, described(set, sets), inserted);
}

export async function updateSetInActiveWorkout(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: MetricInput & {
    setId?: Id<"exerciseSets">;
    sessionExerciseId?: Id<"sessionExercises">;
    exerciseName?: string;
    setOrder?: number;
    notes?: string;
    completed?: boolean;
  },
) {
  const session = await requireActiveSession(ctx, userId);
  const set = await resolveSet(ctx, session, args);
  assertNoteLength(args.notes, "Set note");
  const sessionExercise = await ctx.db.get(set.sessionExerciseId);
  if (!sessionExercise || sessionExercise.sessionId !== session._id) {
    throw new Error("Exercise not found in the active workout.");
  }
  const exercise = await ctx.db.get(sessionExercise.exerciseId);
  if (!exercise) throw new Error("Exercise not found in the active workout.");
  const input = metricInput(args);
  if (providedMetricKeys(input).length === 0 && args.notes === undefined && args.completed === undefined) {
    throw new Error("Provide a set value, notes, or completed.");
  }
  const before = await setsForExercise(ctx, sessionExercise._id);
  const metrics = mergeMetrics(commitMetricsKind(exercise.exerciseType), set.metrics, input, args.completed);
  await updateSetForUser(ctx, userId, set._id, metrics, args.notes);
  const updated = await ctx.db.get(set._id);
  if (!updated) throw new Error("Set not found in the active workout.");
  const after = await setsForExercise(ctx, sessionExercise._id);
  const beforeIds = new Set(before.map((item) => item._id as string));
  return {
    ...exerciseResult(session, sessionExercise, exercise, described(updated, after)),
    appendedEmptySet: after.some((item) => !beforeIds.has(item._id)),
  };
}

export async function removeSetFromActiveWorkout(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: {
    setId?: Id<"exerciseSets">;
    sessionExerciseId?: Id<"sessionExercises">;
    exerciseName?: string;
    setOrder?: number;
  },
) {
  const session = await requireActiveSession(ctx, userId);
  const set = await resolveSet(ctx, session, args);
  await removeSetForUser(ctx, userId, set._id);
  return { ok: true as const, sessionId: session._id, sessionExerciseId: set.sessionExerciseId, setId: set._id };
}

export async function updateActiveExerciseNotes(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: { sessionExerciseId?: Id<"sessionExercises">; exerciseName?: string; notes: string },
) {
  const session = await requireActiveSession(ctx, userId);
  const { row, exercise } = await resolveExercise(ctx, session, args);
  assertNoteLength(args.notes, "Exercise note");
  const updated = await updateSessionExerciseNotesForUser(ctx, userId, row._id, args.notes);
  return {
    sessionId: session._id,
    sessionExerciseId: row._id,
    exerciseId: exercise._id,
    exerciseName: exercise.name,
    notes: updated.notes,
  };
}

export async function removeExerciseFromActiveWorkout(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: { sessionExerciseId?: Id<"sessionExercises">; exerciseName?: string },
) {
  const session = await requireActiveSession(ctx, userId);
  const { row, exercise } = await resolveExercise(ctx, session, args);
  await removeExerciseFromSessionForUser(ctx, userId, row._id);
  return {
    ok: true as const,
    sessionId: session._id,
    sessionExerciseId: row._id,
    exerciseId: exercise._id,
    exerciseName: exercise.name,
  };
}

export async function reorderActiveWorkout(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: { sessionExerciseIds?: Id<"sessionExercises">[]; exerciseNames?: string[] },
) {
  const session = await requireActiveSession(ctx, userId);
  const hasIds = args.sessionExerciseIds !== undefined;
  const hasNames = args.exerciseNames !== undefined;
  if (hasIds && hasNames) throw new Error("Provide sessionExerciseIds or exerciseNames, not both.");
  if (!hasIds && !hasNames) throw new Error("Provide sessionExerciseIds or exerciseNames.");
  let orderedIds: Id<"sessionExercises">[];
  if (args.sessionExerciseIds) {
    orderedIds = args.sessionExerciseIds;
  } else {
    orderedIds = [];
    for (const name of args.exerciseNames ?? []) {
      const { row } = await resolveExercise(ctx, session, { exerciseName: name });
      orderedIds.push(row._id);
    }
  }
  await reorderSessionExercisesForUser(ctx, userId, session._id, orderedIds);
  const exercises = [];
  for (const [index, sessionExerciseId] of orderedIds.entries()) {
    const row = await ctx.db.get(sessionExerciseId);
    if (!row) throw new Error("Exercise not found in the active workout.");
    const exercise = await ctx.db.get(row.exerciseId);
    exercises.push({
      sessionExerciseId,
      exerciseId: row.exerciseId,
      name: exercise?.name ?? "Unknown exercise",
      order: index + 1,
    });
  }
  return { sessionId: session._id, exercises };
}

export async function finishActiveWorkout(ctx: MutationCtx, userId: Id<"users">) {
  const session = await requireActiveSession(ctx, userId);
  const finished = await completeSessionForUser(ctx, userId, session._id);
  if (!finished || finished.status !== "completed") throw new Error("Failed to finish the workout.");
  return {
    sessionId: finished._id,
    status: "completed" as const,
    startedAt: finished.startedAt,
    endedAt: finished.endedAt ?? null,
    totalSets: finished.totalSets ?? 0,
    totalDurationMinutes: finished.totalDurationMinutes ?? null,
  };
}

function metricInput(args: MetricInput): MetricInput {
  return {
    reps: args.reps,
    weightLb: args.weightLb,
    durationMinutes: args.durationMinutes,
    distanceMiles: args.distanceMiles,
    calories: args.calories,
    effort: args.effort,
    durationSeconds: args.durationSeconds,
    quality: args.quality,
  };
}

function exerciseResult(
  session: Doc<"gymSessions">,
  row: Doc<"sessionExercises">,
  exercise: Doc<"exercises">,
  set: ReturnType<typeof describeWorkoutSet>,
  inserted: boolean,
): {
  sessionId: Doc<"gymSessions">["_id"];
  sessionExerciseId: Doc<"sessionExercises">["_id"];
  exerciseId: Doc<"exercises">["_id"];
  exerciseName: string;
  inserted: boolean;
  set: ReturnType<typeof describeWorkoutSet>;
};
function exerciseResult(
  session: Doc<"gymSessions">,
  row: Doc<"sessionExercises">,
  exercise: Doc<"exercises">,
  set: ReturnType<typeof describeWorkoutSet>,
): {
  sessionId: Doc<"gymSessions">["_id"];
  sessionExerciseId: Doc<"sessionExercises">["_id"];
  exerciseId: Doc<"exercises">["_id"];
  exerciseName: string;
  set: ReturnType<typeof describeWorkoutSet>;
};
function exerciseResult(
  session: Doc<"gymSessions">,
  row: Doc<"sessionExercises">,
  exercise: Doc<"exercises">,
  set: ReturnType<typeof describeWorkoutSet>,
  inserted?: boolean,
) {
  return {
    sessionId: session._id,
    sessionExerciseId: row._id,
    exerciseId: exercise._id,
    exerciseName: exercise.name,
    ...(inserted === undefined ? {} : { inserted }),
    set,
  };
}
