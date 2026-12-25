import type { WorkoutSession } from "../src/lib/sse"
import { Validator, type Schema } from "@cfworker/json-schema"
import type { FunctionTool } from "./mcp"

const planSchema: Schema = {
  type: "object",
  additionalProperties: false,
  required: ["title", "exercises"],
  properties: {
    title: { type: "string", minLength: 1, maxLength: 120 },
    comments: { type: "string", maxLength: 4000 },
    exercises: {
      type: "array",
      minItems: 1,
      maxItems: 30,
      items: {
        type: "object",
        additionalProperties: false,
        required: ["exerciseName", "sets"],
        properties: {
          exerciseName: { type: "string", minLength: 1, maxLength: 120 },
          notes: { type: "string", maxLength: 500 },
          sets: {
            type: "array",
            minItems: 1,
            maxItems: 20,
            items: {
              type: "object",
              additionalProperties: false,
              properties: {
                reps: { type: "number", exclusiveMinimum: 0 },
                weightLb: { type: "number", minimum: 0 },
                durationSeconds: { type: "number", exclusiveMinimum: 0 },
                durationMinutes: { type: "number", exclusiveMinimum: 0 },
                distanceMiles: { type: "number", exclusiveMinimum: 0 },
              },
              anyOf: [
                { required: ["reps"] },
                { required: ["durationSeconds"] },
                { required: ["durationMinutes"] },
                { required: ["distanceMiles"] },
              ],
            },
          },
        },
      },
    },
  },
}
const planValidator = new Validator(planSchema)

export const SHOW_WORKOUT_PLAN_TOOL: FunctionTool = {
  type: "function",
  function: {
    name: "show_workout_plan",
    description:
      "Render an unsaved workout plan as a session card, with exercises, sets, and optional coaching or rest notes. Use when the user asks for a workout plan or a plan preview. This only displays the plan; it does not save or log anything. For actual past workouts use SGym session read tools instead.",
    parameters: planSchema,
  },
}

/*
 * Turns one SGym workout into the session card: every exercise with its icon
 * and its sets. Covers any single session: the live workout, a past one
 * (sgym_session_details, or sgym_recent_sessions with one result), or a
 * planned workout (the sgym_plan_workout result).
 */

/** Tools whose results can draw the session card. */
export const SESSION_CARD_TOOLS = new Set([
  "sgym_unfinished_session",
  "sgym_session_details",
  "sgym_recent_sessions",
  "sgym_plan_workout",
])

type RawSet = {
  reps?: string | number | null
  weight?: string | number | null
  weightLb?: string | number | null
  durationSeconds?: number | null
  durationMinutes?: number | null
  distanceMiles?: number | null
  completed?: boolean
}

type RawExercise = {
  exerciseName?: string
  name?: string
  exerciseType?: string | null
  icon?: string | null
  notes?: string
  sets?: RawSet[]
}

type RawPlan = {
  id?: string
  title?: string
  scheduledFor?: string | null
  createdAt?: number
  comments?: string
  exercises?: { exerciseName: string; notes?: string; sets: RawSet[] }[]
}

type RawSession = {
  id?: string
  _id?: string
  sessionId?: string
  startedAt?: number | string
  endedAt?: number | string | null
  title?: string | null
  notes?: string
  status?: string
  exercises?: RawExercise[]
}

const positive = (v: unknown) => {
  const n = Number(v)
  return Number.isFinite(n) && n > 0 ? n : null
}

const time = (v: unknown) => {
  if (typeof v === "number") return v
  if (typeof v === "string") {
    const t = Date.parse(v)
    return Number.isFinite(t) ? t : null
  }
  return null
}

function sessionFrom(
  raw: RawSession,
  live: boolean,
  planned = false
): WorkoutSession | null {
  const startedAt = time(raw.startedAt)
  if (startedAt === null) return null
  const exercises: WorkoutSession["exercises"] = []
  for (const exercise of raw.exercises ?? []) {
    const name = exercise.exerciseName ?? exercise.name
    if (typeof name !== "string" || !name.trim()) continue
    const sets = (exercise.sets ?? [])
      .map((set) => ({
        reps: positive(set.reps),
        weightLb: positive(set.weightLb ?? set.weight),
        seconds:
          positive(set.durationSeconds) ??
          (positive(set.durationMinutes) !== null
            ? Math.round(Number(set.durationMinutes) * 60)
            : null),
        miles: positive(set.distanceMiles),
      }))
      // Empty rows of a live workout are planned, not done.
      .filter((s) => s.reps || s.weightLb || s.seconds || s.miles)
    if (!sets.length && !live && !planned) continue
    exercises.push({
      name: name.trim(),
      notes: exercise.notes,
      icon: typeof exercise.icon === "string" ? exercise.icon : null,
      exerciseType:
        typeof exercise.exerciseType === "string"
          ? exercise.exerciseType
          : null,
      sets,
    })
  }
  if (!exercises.length) return null
  const endedAt = time(raw.endedAt)
  const end = endedAt ?? (live ? Date.now() : null)
  const minutes =
    end !== null && end > startedAt
      ? Math.round((end - startedAt) / 60000)
      : null
  return {
    id: raw.id ?? raw._id ?? raw.sessionId ?? null,
    title:
      typeof raw.title === "string" && raw.title.trim()
        ? raw.title.trim()
        : null,
    notes: raw.notes,
    startedAt: new Date(startedAt).toISOString(),
    minutes: planned
      ? null
      : minutes !== null && minutes < 600
        ? minutes
        : null,
    live,
    planned,
    exercises,
  }
}

/** A local display action; never writes to the user's workout history. */
export function workoutPlanFromArgs(args: unknown): WorkoutSession {
  if (!planValidator.validate(args).valid) {
    throw new Error(
      "Provide a title and 1–30 exercises, each with 1–20 sets containing reps, duration, or distance. Use notes for rest guidance."
    )
  }
  const plan = args as RawPlan
  const session = sessionFrom(
    { ...plan, notes: plan.comments, startedAt: Date.now() },
    false,
    true
  )
  if (!session)
    throw new Error("The plan must contain named exercises and sets.")
  return { ...session, preview: true }
}

/** The session card for a tool result, or null when it doesn't fit one. */
export function sessionCardFromResult(
  name: string,
  result: unknown
): WorkoutSession | null {
  if (!result || typeof result !== "object") return null
  if (name === "sgym_plan_workout") {
    const value = result as { workout?: RawPlan }
    const plan = value.workout
    if (!plan || !Array.isArray(plan.exercises)) return null
    const when = time(plan.scheduledFor) ?? time(plan.createdAt)
    return sessionFrom(
      {
        ...plan,
        id: plan.id,
        notes: plan.comments,
        startedAt: when ?? Date.now(),
        endedAt: null,
        exercises: plan.exercises.map((e) => ({
          exerciseName: e.exerciseName,
          notes: e.notes,
          sets: e.sets,
        })),
      },
      false,
      true
    )
  }
  if (name === "sgym_recent_sessions") {
    // Only a single latest session gets a card; a list stays in the text.
    return Array.isArray(result) && result.length === 1
      ? sessionFrom(result[0] as RawSession, false)
      : null
  }
  if (name === "sgym_unfinished_session") {
    const value = result as { hasUnfinished?: boolean; session?: RawSession }
    return value.hasUnfinished && value.session
      ? sessionFrom(value.session, true)
      : null
  }
  const value = result as RawSession & { session?: RawSession }
  return sessionFrom(value.session ?? value, false)
}
