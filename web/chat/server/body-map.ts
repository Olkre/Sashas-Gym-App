import type { BodyMapChart } from "../src/lib/sse"

/*
 * Turns SGym body map results into the app's own body map card. The SGym MCP
 * server renders its maps as an MCP App (an HTML iframe) that this chat can't
 * show, so the card draws the same numbers instead.
 */

/** SGym anatomy ids and their muscle names, in body map region order. */
const ANATOMY: [string, string][] = [
  ["pectoralis_major_lower", "Lower Chest"],
  ["pectoralis_major_upper", "Upper Chest"],
  ["triceps_brachii", "Triceps"],
  ["deltoid_anterior", "Front Delts"],
  ["deltoid_lateral", "Side Delts"],
  ["biceps_brachii", "Biceps"],
  ["latissimus_dorsi", "Lats"],
  ["deltoid_posterior", "Rear Delts"],
  ["forearms", "Forearms"],
  ["rectus_abdominis", "Abs"],
  ["obliques", "Obliques"],
  ["hamstrings", "Hamstrings"],
  ["quadriceps", "Quadriceps"],
  ["gluteus_maximus", "Glutes"],
  ["trapezius", "Traps"],
  ["calves", "Calves"],
  ["erector_spinae", "Lower Back"],
]
const NAME_BY_ID = new Map(ANATOMY)

/** Tools whose results the body map card can draw. */
export const BODY_MAP_TOOLS = new Set([
  "sgym_get_exercise_muscles",
  "sgym_get_muscle_activation",
  "sgym_bodymap",
])

type RawRow = {
  muscleId?: string
  value?: number
  metadata?: { lastTrainedAt?: string; mostCommonExercise?: string }
}
type RawMap = {
  title?: string
  data?: RawRow[]
  days?: number
  workouts?: number
}

function round(value: number) {
  return Math.round(value * 10) / 10
}

function mapFrom(raw: RawMap, mode: BodyMapChart["mode"]): BodyMapChart | null {
  if (!Array.isArray(raw.data)) return null
  const muscles: BodyMapChart["muscles"] = []
  for (const row of raw.data) {
    const name = typeof row.muscleId === "string" ? NAME_BY_ID.get(row.muscleId) : undefined
    const value = Number(row.value)
    if (!name || !Number.isFinite(value)) continue
    muscles.push({
      name,
      value: round(value),
      lastTrainedAt: row.metadata?.lastTrainedAt ?? null,
      note: row.metadata?.mostCommonExercise ?? null,
    })
  }
  if (!muscles.length) return null
  return {
    title: typeof raw.title === "string" && raw.title.trim() ? raw.title : "Muscle map",
    mode,
    days: typeof raw.days === "number" ? raw.days : null,
    workouts: typeof raw.workouts === "number" ? raw.workouts : null,
    muscles,
  }
}

/** A body map from sgym_get_exercise_muscles, sgym_get_muscle_activation or sgym_bodymap. */
export function bodyMapFromResult(tool: string, result: unknown): BodyMapChart | null {
  if (!result || typeof result !== "object") return null
  if (tool === "sgym_get_exercise_muscles") return mapFrom(result as RawMap, "activation")
  if (tool === "sgym_get_muscle_activation") return mapFrom(result as RawMap, "volume")
  if (tool === "sgym_bodymap") {
    const value = result as { maps?: RawMap[]; options?: { mode?: string } }
    const first = Array.isArray(value.maps) ? value.maps[0] : undefined
    if (!first) return null
    return mapFrom(first, value.options?.mode === "activation" ? "activation" : "volume")
  }
  return null
}
