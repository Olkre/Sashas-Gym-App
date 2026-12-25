import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { mutation, query, type QueryCtx } from "./_generated/server";
import { evaluateBadgesForUser } from "./badges";
import { rememberCompletedSessionExercises } from "./sessions";

const MAX_FILE_LENGTH = 2_000_000;
const MAX_WORKOUTS = 1_000;
const KG_PER_LB = 0.45359237;
const metricKeys = ["reps", "weightLb", "durationMinutes", "durationSeconds", "distanceMiles", "calories", "effort", "quality"] as const;
type Set = Partial<Record<typeof metricKeys[number], number>> & { restSeconds?: number; notes?: string };
type Exercise = { name: string; type?: string; notes?: string; sets: Set[] };
type Workout = { id?: string; title?: string; notes?: string; startedAt: number; endedAt?: number; exercises: Exercise[] };
type Row = Record<string, unknown>;

function object(value: unknown): Row {
  if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Invalid SGym workout data.");
  return value as Row;
}

function array(value: unknown, limit: number): unknown[] {
  if (!Array.isArray(value) || value.length > limit) throw new Error(`Expected a list with at most ${limit} items.`);
  return value;
}

function string(value: unknown, max: number): string | undefined {
  if (value == null || value === "") return undefined;
  if (typeof value !== "string" || value.length > max) throw new Error(`Expected text of at most ${max} characters.`);
  return value;
}

function number(value: unknown, maximum = 1e12): number | undefined {
  if (value == null || value === "") return undefined;
  if ((typeof value !== "string" && typeof value !== "number") || !Number.isFinite(Number(value)) || Number(value) < 0 || Number(value) > maximum) {
    throw new Error("A workout contains an invalid number.");
  }
  return Number(value);
}

function workout(value: unknown): Workout {
  const row = object(value);
  const startedAt = number(row.startedAt, Date.now());
  const endedAt = number(row.endedAt, 8.64e15);
  if (startedAt === undefined || startedAt > Date.now() || (endedAt !== undefined && endedAt < startedAt)) {
    throw new Error("A workout contains an invalid start or end date.");
  }
  const exercises = array(row.exercises, 50).map((entry) => {
    const exercise = object(entry);
    const name = string(exercise.name, 300);
    if (!name?.trim()) throw new Error("An exercise is missing its name.");
    return {
      name, type: string(exercise.type, 40), notes: string(exercise.notes, 10_000),
      sets: array(exercise.sets, 200).map((item) => {
        const row = object(item);
        const set: Set = { notes: string(row.notes, 10_000), restSeconds: number(row.restSeconds) };
        for (const key of metricKeys) set[key] = number(row[key]);
        return set;
      }),
    };
  });
  if (exercises.reduce((sum, entry) => sum + entry.sets.length, 0) > 1_000) throw new Error("A workout exceeds 1,000 sets.");
  return { id: string(row.id, 120), title: string(row.title, 10_000), notes: string(row.notes, 20_000), startedAt, endedAt, exercises };
}

function csvRows(text: string) {
  const rows: string[][] = [];
  let row: string[] = [];
  let value = "";
  let quoted = false;
  let closed = false;
  for (let index = 0; index <= text.length; index++) {
    const ch = text[index];
    if (quoted && ch === '"' && text[index + 1] === '"') {
      value += ch;
      index++;
    } else if (quoted && ch === '"') {
      quoted = false;
      closed = true;
    } else if (quoted && ch === undefined) {
      throw new Error("The CSV contains an unterminated quoted field.");
    } else if (quoted) {
      value += ch;
    } else if (ch === "," || ch === "\n" || ch === "\r" || ch === undefined) {
      row.push(value);
      value = "";
      closed = false;
      if (ch !== ",") {
        if (row.some(Boolean)) rows.push(row);
        row = [];
        if (ch === "\r" && text[index + 1] === "\n") index++;
      }
    } else if (ch === '"' && !closed && !value) {
      quoted = true;
    } else {
      if (closed || ch === '"') throw new Error("The CSV contains an invalid quoted field.");
      value += ch;
    }
  }
  return rows;
}

function timestamp(value: unknown, zone?: string) {
  if (typeof value !== "string") return NaN;
  if (/^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2}$/.test(value)) {
    const iso = value.replace(" ", "T");
    const utc = Date.parse(iso + "Z");
    if (!zone || zone === "UTC") return utc;
    // Legacy native CSV files omit the offset. Resolve it on the workout date.
    const formatter = new Intl.DateTimeFormat("en-GB", {
      timeZone: zone, hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit",
      hour: "2-digit", minute: "2-digit", second: "2-digit",
    });
    const wallTime = (date: number) => {
      const parts = Object.fromEntries(formatter.formatToParts(date).map(({ type, value }) => [type, value]));
      return Date.parse(`${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}:${parts.second}Z`);
    };
    let result = utc + (utc - wallTime(utc));
    result += utc - wallTime(result);
    if (wallTime(result) !== utc) throw new Error("A CSV date falls in a daylight-saving gap. Try the JSON export.");
    return result;
  }
  return /^\d{4}-\d{2}-\d{2}T.*(?:Z|[+-]\d{2}:\d{2})$/.test(value) ? Date.parse(value) : NaN;
}

export function parseWorkoutExport(text: string, csvTimeZone: string) {
  if (text.length > MAX_FILE_LENGTH) throw new Error("This export is too large. Split it into files under 2 MB.");
  const source = text.replace(/^\uFEFF/, "").trimStart();
  if (!source) throw new Error("Choose a CSV or JSON file exported from SGym.");
  if (source.startsWith("{")) {
    const root = object(JSON.parse(source));
    if (root.app !== "SGym" || root.version !== 1 || root.weightUnit !== "lb") throw new Error("Choose a version 1 SGym JSON export.");
    return {
      unit: "lb",
      workouts: array(root.workouts, MAX_WORKOUTS).map((entry) => {
        const row = object(entry);
        return workout({ ...row, startedAt: timestamp(row.startedAt), endedAt: row.endedAt == null ? undefined : timestamp(row.endedAt) });
      }),
    };
  }
  const [header, ...rows] = csvRows(source);
  const required = ["date", "workout", "exercise", "exercise_type", "set"];
  if (!header || !required.every((key) => header.includes(key)) || !header.some((key) => key === "weight_lb" || key === "weight_kg")) {
    throw new Error("Choose an SGym CSV or JSON export.");
  }
  const indexes = new Map(header.map((key, index) => [key, index]));
  const workouts = new Map<string, Workout>();
  for (const row of rows) {
    if (row.length !== header.length) throw new Error("A CSV row has the wrong number of columns.");
    const get = (field: string) => row[indexes.get(field) ?? -1] || undefined;
    const date = get("date");
    const title = get("workout");
    const key = JSON.stringify([date, title, get("workout_notes"), get("duration_minutes")]);
    let entry = workouts.get(key);
    if (!entry) {
      const startedAt = timestamp(date, csvTimeZone);
      const duration = number(get("duration_minutes"));
      entry = { title, notes: get("workout_notes"), startedAt, endedAt: duration === undefined ? undefined : startedAt + duration * 60_000, exercises: [] };
      workouts.set(key, entry);
    }
    const name = get("exercise") ?? "";
    const type = get("exercise_type");
    let exercise = entry.exercises.at(-1);
    if (!exercise || exercise.name !== name || exercise.type !== type || get("set") === "1") {
      exercise = { name, type, notes: get("exercise_notes"), sets: [] };
      entry.exercises.push(exercise);
    }
    const kg = number(get("weight_kg"));
    const seconds = number(get("duration_seconds"));
    exercise.sets.push({
      reps: number(get("reps")), weightLb: number(get("weight_lb")) ?? (kg === undefined ? undefined : kg / KG_PER_LB),
      durationSeconds: type === "holds" ? seconds : undefined,
      durationMinutes: type === "holds" || seconds === undefined ? undefined : seconds / 60,
      distanceMiles: number(get("distance_miles")), effort: number(get("effort")), restSeconds: number(get("rest_seconds")), notes: get("set_notes"),
    });
  }
  return { unit: header.includes("weight_lb") ? "lb" : "kg (converted to lb)", workouts: array([...workouts.values()], MAX_WORKOUTS).map(workout) };
}

function importKey(row: Pick<Workout, "title" | "startedAt">) {
  return JSON.stringify([Math.floor(row.startedAt / 1000), row.title?.trim().toLowerCase().slice(0, 300) || ""]);
}

async function isDuplicate(ctx: QueryCtx, userId: Id<"users">, row: Workout) {
  const knownId = row.id && ctx.db.normalizeId("gymSessions", row.id);
  if (knownId) {
    const session = await ctx.db.get(knownId);
    if (session?.userId === userId && session.status === "completed") return true;
  }
  const key = importKey(row);
  const imported = await ctx.db.query("gymSessions")
    .withIndex("by_user_status_import_key", (q) => q.eq("userId", userId).eq("status", "completed").eq("workoutImportKey", key)).first();
  if (imported) return true;
  const second = Math.floor(row.startedAt / 1000) * 1000;
  const nearby = await ctx.db.query("gymSessions").withIndex("by_user_status_started_at", (q) =>
    q.eq("userId", userId).eq("status", "completed").gte("startedAt", second).lt("startedAt", second + 1000)).take(10);
  return nearby.some((session) => importKey(session) === key);
}

function exerciseMatcher(ctx: QueryCtx) {
  const matches = new Map<string, ReturnType<typeof lookup>>();
  async function lookup(name: string, type?: string) {
    const rows = await ctx.db.query("exercises").withIndex("by_name", (q) => q.eq("name", name)).take(5);
    const choices = rows.filter((row) => !row.isArchived && (!type || row.exerciseType === type));
    return choices.length === 1 ? choices[0] : null;
  }
  return (exercise: Exercise) => {
    const name = exercise.name.trim();
    const key = JSON.stringify([name, exercise.type]);
    let match = matches.get(key);
    if (!match) {
      if (matches.size >= 500) throw new Error("Split this file into smaller exports to preview all exercise matches.");
      match = lookup(name, exercise.type);
      matches.set(key, match);
    }
    return match;
  };
}

const previewRow = v.object({
  title: v.string(), startedAt: v.number(), setCount: v.number(), duplicate: v.boolean(),
  exercises: v.array(v.object({ name: v.string(), match: v.union(v.string(), v.null()) })),
  payload: v.union(v.string(), v.null()),
});

export const preview = query({
  args: { text: v.string(), csvTimeZone: v.string() },
  returns: v.object({ unit: v.string(), workouts: v.array(previewRow) }),
  handler: async (ctx, { text, csvTimeZone }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId || !await ctx.db.get(userId)) throw new Error("Sign in to preview a workout import.");
    const parsed = parseWorkoutExport(text, csvTimeZone);
    if (!parsed.workouts.length) throw new Error("The export has no workouts.");
    const match = exerciseMatcher(ctx);
    const seen = new Set<string>();
    const workouts = [];
    for (let offset = 0; offset < parsed.workouts.length; offset += 16) {
      const batch = await Promise.all(parsed.workouts.slice(offset, offset + 16).map(async (row) => {
        const key = importKey(row);
        const repeatedInFile = seen.has(key);
        seen.add(key);
        const [duplicate, exercises] = await Promise.all([
          repeatedInFile || isDuplicate(ctx, userId, row),
          Promise.all(row.exercises.map(async (entry) => ({ name: entry.name, match: (await match(entry))?.name ?? null }))),
        ]);
        return {
          title: row.title || "Imported workout", startedAt: row.startedAt, duplicate, exercises,
          setCount: row.exercises.reduce((sum, entry) => sum + entry.sets.length, 0),
          payload: !duplicate && exercises.every((entry) => entry.match !== null) ? JSON.stringify({ owner: userId, workout: row }) : null,
        };
      }));
      workouts.push(...batch);
    }
    return { unit: parsed.unit, workouts };
  },
});

function metrics(type: string, set: Set) {
  if (type === "holds") return { kind: "holds" as const, durationSeconds: set.durationSeconds ?? 0, quality: set.quality, ...(set.weightLb ? { weightLb: set.weightLb } : {}) };
  if (type === "activity") return { kind: "activity" as const, durationMinutes: set.durationMinutes, effort: set.effort };
  if (type === "cardio") return {
    kind: "cardio" as const, durationMinutes: set.durationMinutes, effort: set.effort, distanceMiles: set.distanceMiles, calories: set.calories,
  };
  return { kind: "strength" as const, reps: set.reps ?? 0, weightLb: set.weightLb };
}

export const save = mutation({
  args: { payload: v.string() },
  returns: v.boolean(),
  handler: async (ctx, { payload }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId || !await ctx.db.get(userId)) throw new Error("Sign in to import workouts.");
    if (payload.length > MAX_FILE_LENGTH) throw new Error("This workout is too large.");
    const selection = object(JSON.parse(payload));
    if (selection.owner !== userId) throw new Error("Preview this file again for the current account.");
    const row = workout(selection.workout);
    if (await isDuplicate(ctx, userId, row)) return false;
    const match = exerciseMatcher(ctx);
    const entries = await Promise.all(row.exercises.map(async (entry) => {
      const exercise = await match(entry);
      if (!exercise) throw new Error(`No unique catalog match for ${entry.name}. Preview the file again.`);
      return { entry, exercise };
    }));
    const now = Date.now();
    const endedAt = row.endedAt ?? row.startedAt;
    let totalSets = 0;
    let totalVolumeLb = 0;
    const sessionId = await ctx.db.insert("gymSessions", {
      userId, status: "completed", startedAt: row.startedAt, endedAt,
      title: row.title, notes: row.notes, workoutImportKey: importKey(row),
      totalDurationMinutes: (endedAt - row.startedAt) / 60_000, createdAt: now, updatedAt: now,
    });
    for (const [index, { entry, exercise }] of entries.entries()) {
      const sessionExerciseId = await ctx.db.insert("sessionExercises", {
        sessionId, exerciseId: exercise._id, order: index + 1, notes: entry.notes,
        completedAt: endedAt, createdAt: now, updatedAt: now,
      });
      for (const [setIndex, set] of entry.sets.entries()) {
        const values = metrics(exercise.exerciseType, set);
        totalSets++;
        if (values.kind === "strength") totalVolumeLb += values.reps * (values.weightLb ?? 0);
        await ctx.db.insert("exerciseSets", {
          sessionId, sessionExerciseId, order: setIndex + 1, startedAt: row.startedAt, endedAt,
          metrics: values, restSeconds: set.restSeconds, notes: set.notes, createdAt: now, updatedAt: now,
        });
      }
    }
    await ctx.db.patch(sessionId, { totalSets, totalVolumeLb: Math.round(totalVolumeLb * 10) / 10 });
    await rememberCompletedSessionExercises(ctx, userId, sessionId, row.startedAt, [...new Set(entries.map(({ exercise }) => exercise._id))]);
    await evaluateBadgesForUser(ctx, userId);
    return true;
  },
});
