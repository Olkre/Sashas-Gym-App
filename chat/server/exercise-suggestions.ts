import type { ExerciseSuggestions } from "../src/lib/sse"
import { Validator, type Schema } from "@cfworker/json-schema"
import type { FunctionTool } from "./mcp"

const EXERCISE_TYPES = [
  "barbell",
  "dumbbell",
  "machine",
  "smith",
  "cable",
  "calisthenics",
  "holds",
  "cardio",
  "activity",
] as const

const schema: Schema = {
  type: "object",
  additionalProperties: false,
  required: ["title", "exercises"],
  properties: {
    title: { type: "string", minLength: 1, maxLength: 80 },
    exercises: {
      type: "array",
      minItems: 1,
      maxItems: 10,
      items: {
        type: "object",
        additionalProperties: false,
        required: ["exerciseName", "why"],
        properties: {
          exerciseName: { type: "string", minLength: 1, maxLength: 120 },
          why: { type: "string", minLength: 1, maxLength: 220 },
          dose: { type: "string", maxLength: 40 },
          exerciseType: { type: "string", enum: [...EXERCISE_TYPES] },
        },
      },
    },
  },
}
const validator = new Validator(schema)

export const SHOW_EXERCISES_TOOL: FunctionTool = {
  type: "function",
  function: {
    name: "show_exercises",
    description:
      "Render a list of recommended exercises as exercise rows with icons. Use whenever you suggest specific exercises (for posture, a weak point, a muscle, mobility, an injury-friendly alternative) and the user did not ask for a full workout with sets. Each item needs the exercise name (prefer common SGym-style names, e.g. 'Face Pull', 'Dumbbell Row'), a one-sentence reason it helps, an optional short dose such as '3 × 12' or '2 × 30s', and its equipment type. Only displays the list; nothing is saved.",
    parameters: schema,
  },
}

/** A local display action; never reads or writes the user's history. */
export function exerciseSuggestionsFromArgs(
  args: unknown
): { data: ExerciseSuggestions } | { error: string } {
  if (!validator.validate(args).valid)
    return {
      error:
        "Provide a title and 1–10 exercises, each with exerciseName and a one-sentence why; dose and exerciseType are optional",
    }
  const raw = args as {
    title: string
    exercises: {
      exerciseName: string
      why: string
      dose?: string
      exerciseType?: string
    }[]
  }
  return {
    data: {
      title: raw.title.trim(),
      exercises: raw.exercises.map((e) => ({
        name: e.exerciseName.trim(),
        why: e.why.trim(),
        dose: e.dose?.trim() || null,
        exerciseType: e.exerciseType ?? null,
      })),
    },
  }
}
