import type {
  AllocationGroup,
  AllocationInsight,
  AnomalyInsight,
  CompareInsight,
  Insight,
  LiftSeries,
  TrainingWeek,
} from "../src/lib/insights"
import type { FunctionTool } from "./mcp"

export const INSIGHT_TOOL_NAME = "show_insight"

/** The tool the model calls to put an insight card in its reply. */
export const insightTool: FunctionTool = {
  type: "function",
  function: {
    name: INSIGHT_TOOL_NAME,
    description: [
      "Show the user an interactive insight card built from their SGym data. The app fetches the data itself and returns the numbers to you.",
      "kind=compare: estimated 1RM trend of 2 lifts side by side (pass exercises with their exact SGym names; look them up first if unsure).",
      "kind=anomaly: weekly training volume and sets, flagging the week that stands out (a spike, a drop or a missed week).",
      "kind=allocation: how sets were split between muscle groups.",
      "Use it when a chart makes the answer clearer, at most 3 times per reply. Each card can be placed next to its explanation in the reply.",
    ].join(" "),
    parameters: {
      type: "object",
      properties: {
        kind: { type: "string", enum: ["compare", "anomaly", "allocation"] },
        exercises: {
          type: "array",
          items: { type: "string" },
          description: "compare only: 2 exercise names.",
        },
        days: {
          type: "number",
          description:
            "compare and allocation: how many days back to look (compare default 90, allocation default 28).",
        },
        weeks: {
          type: "number",
          description: "anomaly only: how many weeks to show (default 8).",
        },
        question: {
          type: "string",
          description:
            "A short follow-up question in the user's voice shown under the card, e.g. 'How do I fix my bench plateau?'.",
        },
      },
      required: ["kind"],
      additionalProperties: false,
    },
  },
}

/** Calls an SGym tool and returns its parsed result. */
export type SgymCall = (
  name: string,
  args: Record<string, unknown>
) => Promise<unknown>

const DAY = 24 * 60 * 60 * 1000

function clamp(value: unknown, fallback: number, min: number, max: number) {
  const n = Number(value)
  if (!Number.isFinite(n)) return fallback
  return Math.min(max, Math.max(min, Math.round(n)))
}

function round(value: number, digits = 1) {
  const f = 10 ** digits
  return Math.round(value * f) / f
}

/** Builds the card for one show_insight call. Throws with a message for the model. */
export async function buildInsight(
  args: Record<string, unknown>,
  call: SgymCall,
  now = Date.now()
): Promise<Insight> {
  const question =
    typeof args.question === "string" && args.question.trim()
      ? args.question.trim().slice(0, 100)
      : undefined
  let insight: Insight
  if (args.kind === "compare") {
    const names = Array.isArray(args.exercises)
      ? args.exercises.filter(
          (n): n is string => typeof n === "string" && n.trim() !== ""
        )
      : []
    if (names.length < 2) throw new Error("compare needs 2 exercise names")
    insight = await compareInsight(
      names.slice(0, 3),
      clamp(args.days, 90, 14, 730),
      call,
      now
    )
  } else if (args.kind === "anomaly") {
    insight = await anomalyInsight(clamp(args.weeks, 8, 4, 12), call, now)
  } else if (args.kind === "allocation") {
    insight = await allocationInsight(clamp(args.days, 28, 7, 365), call)
  } else {
    throw new Error("kind must be compare, anomaly or allocation")
  }
  return question ? { ...insight, question } : insight
}

type ProgressResult = {
  exercise?: { name?: string }
  history?: {
    date: string
    sets?: { metrics?: { kind?: string; reps?: number; weightLb?: number } }[]
  }[]
}

/** Epley estimate; only sets of 1 to 12 reps, where it holds up. */
function e1rm(weightLb: number, reps: number) {
  return reps === 1 ? weightLb : weightLb * (1 + reps / 30)
}

export function liftSeries(result: unknown, fallbackName: string): LiftSeries {
  const progress = (result ?? {}) as ProgressResult
  const sessions = [...(progress.history ?? [])].sort(
    (a, b) => Date.parse(a.date) - Date.parse(b.date)
  )
  const points: LiftSeries["points"] = []
  for (const session of sessions) {
    let best: LiftSeries["points"][number] | null = null
    for (const set of session.sets ?? []) {
      const m = set.metrics
      if (m?.kind !== "strength") continue
      const weightLb = Number(m.weightLb)
      const reps = Number(m.reps)
      if (!(weightLb > 0) || !(reps >= 1 && reps <= 12)) continue
      const value = e1rm(weightLb, reps)
      if (!best || value > best.e1rm) {
        best = { date: session.date, e1rm: round(value), weightLb, reps }
      }
    }
    if (best) points.push(best)
  }
  const first = points[0]?.e1rm ?? 0
  const last = points.at(-1)?.e1rm ?? 0
  return {
    exercise: progress.exercise?.name ?? fallbackName,
    points,
    changeLb: round(last - first),
    changePct: first > 0 ? round(((last - first) / first) * 100) : 0,
  }
}

async function compareInsight(
  names: string[],
  days: number,
  call: SgymCall,
  now: number
): Promise<CompareInsight> {
  const startDate = new Date(now - days * DAY).toISOString()
  const results = await Promise.all(
    names.map((exerciseName) =>
      call("sgym_exercise_progress", { exerciseName, startDate })
    )
  )
  const series = results.map((r, i) => liftSeries(r, names[i]))
  const empty = series.filter((s) => s.points.length === 0)
  if (empty.length > 0) {
    throw new Error(
      `No weighted sets in the last ${days} days for ${empty.map((s) => s.exercise).join(", ")}`
    )
  }
  return { kind: "compare", days, series }
}

type LoadResult = {
  sessions?: number
  totalSets?: number
  totalVolumeLb?: number
}

/**
 * Weekly totals from rolling training_load windows: the week i..i+1 back is
 * load(7(i+1) days) minus load(7i days).
 */
async function anomalyInsight(
  count: number,
  call: SgymCall,
  now: number
): Promise<AnomalyInsight> {
  const loads = await Promise.all(
    Array.from({ length: count }, (_, i) =>
      call("sgym_training_load", { days: 7 * (i + 1) })
    )
  )
  const totals = loads.map((l) => {
    const load = (l ?? {}) as LoadResult
    return {
      sessions: Number(load.sessions) || 0,
      sets: Number(load.totalSets) || 0,
      volumeLb: Number(load.totalVolumeLb) || 0,
    }
  })
  const weeks = totals
    .map((t, i): TrainingWeek => {
      const prev = totals[i - 1] ?? { sessions: 0, sets: 0, volumeLb: 0 }
      return {
        start: new Date(now - 7 * (i + 1) * DAY).toISOString(),
        sessions: Math.max(0, t.sessions - prev.sessions),
        sets: Math.max(0, t.sets - prev.sets),
        volumeLb: Math.max(0, round(t.volumeLb - prev.volumeLb, 0)),
      }
    })
    .reverse()
  return flagWeek(weeks)
}

/** Picks the week furthest from the others' average; a missed week wins. */
export function flagWeek(weeks: TrainingWeek[]): AnomalyInsight {
  const metric: AnomalyInsight["metric"] = weeks.some((w) => w.volumeLb > 0)
    ? "volumeLb"
    : "sets"
  const averageOf = (skip: number) => {
    const rest = weeks.filter((_, i) => i !== skip)
    const n = Math.max(rest.length, 1)
    return {
      sessions: round(rest.reduce((s, w) => s + w.sessions, 0) / n),
      sets: round(rest.reduce((s, w) => s + w.sets, 0) / n),
      volumeLb: round(rest.reduce((s, w) => s + w.volumeLb, 0) / n, 0),
    }
  }

  const missed = weeks.findLastIndex((w) => w.sessions === 0)
  if (missed !== -1) {
    return {
      kind: "anomaly",
      weeks,
      flagged: missed,
      direction: "missed",
      metric,
      average: averageOf(missed),
    }
  }

  let flagged = weeks.length - 1
  let bestScore = -1
  weeks.forEach((w, i) => {
    const avg = averageOf(i)[metric]
    const score = avg > 0 ? Math.abs(w[metric] - avg) / avg : 0
    // Ties go to the more recent week.
    if (score >= bestScore) {
      bestScore = score
      flagged = i
    }
  })
  const average = averageOf(flagged)
  return {
    kind: "anomaly",
    weeks,
    flagged,
    direction: weeks[flagged][metric] >= average[metric] ? "spike" : "drop",
    metric,
    average,
  }
}

type OverviewResult = {
  muscles?: {
    name?: string
    categoryName?: string | null
    categoryCurrentSets?: number | null
    categoryTargetSets?: number | null
    weightedSets?: number
  }[]
}

const MAX_GROUPS = 5

export function allocationFromOverview(
  result: unknown,
  days: number
): AllocationInsight {
  const groups = new Map<string, AllocationGroup>()
  for (const m of ((result ?? {}) as OverviewResult).muscles ?? []) {
    if (!m.categoryName) continue
    let group = groups.get(m.categoryName)
    if (!group) {
      group = {
        name: m.categoryName,
        // Each exercise's sets count once, for its main muscle group.
        sets: Number(m.categoryCurrentSets) || 0,
        pct: 0,
        weeklyTarget:
          typeof m.categoryTargetSets === "number"
            ? m.categoryTargetSets
            : null,
        muscles: [],
      }
      groups.set(m.categoryName, group)
    }
    const sets = round(Number(m.weightedSets) || 0)
    if (m.name && sets > 0) group.muscles.push({ name: m.name, sets })
  }

  let list = [...groups.values()]
    .filter((g) => g.sets > 0)
    .sort((a, b) => b.sets - a.sets)
  for (const g of list) g.muscles.sort((a, b) => b.sets - a.sets)
  if (list.length > MAX_GROUPS) {
    const rest = list.slice(MAX_GROUPS - 1)
    list = [
      ...list.slice(0, MAX_GROUPS - 1),
      {
        name: "Other",
        sets: rest.reduce((s, g) => s + g.sets, 0),
        pct: 0,
        weeklyTarget: null,
        muscles: rest.map((g) => ({ name: g.name, sets: g.sets })),
      },
    ]
  }
  const totalSets = list.reduce((s, g) => s + g.sets, 0)
  if (totalSets === 0) throw new Error(`No sets in the last ${days} days`)
  for (const g of list) g.pct = round((g.sets / totalSets) * 100)
  return { kind: "allocation", days, totalSets, groups: list }
}

async function allocationInsight(days: number, call: SgymCall) {
  return allocationFromOverview(
    await call("sgym_muscle_overview", { days }),
    days
  )
}

/** The numbers behind a card, short enough to hand back to the model. */
export function insightSummary(insight: Insight): unknown {
  if (insight.kind === "compare") {
    return {
      days: insight.days,
      lifts: insight.series.map((s) => ({
        exercise: s.exercise,
        sessions: s.points.length,
        firstE1rmLb: s.points[0]?.e1rm,
        lastE1rmLb: s.points.at(-1)?.e1rm,
        changeLb: s.changeLb,
        changePct: s.changePct,
        bestSet: s.points.reduce<LiftSeries["points"][number] | null>(
          (best, p) => (!best || p.e1rm > best.e1rm ? p : best),
          null
        ),
      })),
    }
  }
  if (insight.kind === "anomaly") {
    return {
      weeks: insight.weeks,
      flaggedWeek: insight.weeks[insight.flagged],
      direction: insight.direction,
      averageOfOtherWeeks: insight.average,
    }
  }
  return {
    days: insight.days,
    totalSets: insight.totalSets,
    groups: insight.groups.map(({ name, sets, pct, weeklyTarget }) => ({
      name,
      sets,
      pct,
      weeklyTarget,
    })),
  }
}
