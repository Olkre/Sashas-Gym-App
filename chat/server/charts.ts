import type {
  CustomChart,
  LiftSession,
  MuscleRecovery,
  PrChart,
  TrainingLoad,
  WeeklyFocus,
} from "../src/lib/sse"

/** Epley estimate; reps above 12 say little about a max, so cap them. */
function e1rm(weightLb: number, reps: number) {
  return reps <= 1 ? weightLb : weightLb * (1 + Math.min(reps, 12) / 30)
}

type ProgressResult = {
  exercise?: { name?: string }
  history?: {
    date: string
    sets?: {
      metrics?: { kind?: string; reps?: number; weightLb?: number }
    }[]
  }[]
}

/**
 * Builds a personal-record chart from an sgym_exercise_progress result: one
 * point each time the heaviest weight lifted went up. Returns null when the
 * result has no strength sets.
 */
export function prChartFromProgress(result: unknown): PrChart | null {
  if (!result || typeof result !== "object") return null
  const progress = result as ProgressResult
  const name = progress.exercise?.name
  if (typeof name !== "string" || !Array.isArray(progress.history)) return null

  // History is newest first; walk it oldest first.
  const sessions = [...progress.history].sort(
    (a, b) => Date.parse(a.date) - Date.parse(b.date)
  )
  let best = 0
  const points: PrChart["points"] = []
  const lifts: LiftSession[] = []
  for (const session of sessions) {
    let top: { weightLb: number; reps: number } | null = null
    let bestE1rm = 0
    let volumeLb = 0
    let sets = 0
    for (const set of session.sets ?? []) {
      const m = set.metrics
      if (m?.kind !== "strength") continue
      const weightLb = Number(m.weightLb)
      const reps = Number(m.reps)
      if (!Number.isFinite(weightLb) || weightLb <= 0) continue
      const safeReps = Number.isFinite(reps) && reps > 0 ? reps : 0
      if (safeReps > 0) {
        sets += 1
        volumeLb += weightLb * safeReps
        bestE1rm = Math.max(bestE1rm, e1rm(weightLb, safeReps))
      }
      if (!top || weightLb > top.weightLb) {
        top = { weightLb, reps: safeReps }
      }
    }
    if (top && bestE1rm > 0) {
      lifts.push({
        date: session.date,
        topWeightLb: top.weightLb,
        topReps: top.reps,
        e1rmLb: Math.round(bestE1rm),
        volumeLb: Math.round(volumeLb),
        sets,
      })
    }
    if (top && top.weightLb > best) {
      best = top.weightLb
      points.push({
        date: session.date,
        weightLb: top.weightLb,
        reps: top.reps,
      })
    }
  }
  if (points.length === 0) return null
  return { exercise: name, points, sessions: lifts }
}

export function trainingLoadFromResult(result: unknown): TrainingLoad | null {
  if (!result || typeof result !== "object") return null
  const value = result as Partial<TrainingLoad>
  if (
    typeof value.days !== "number" ||
    typeof value.sessions !== "number" ||
    typeof value.averageSessionsPerWeek !== "number" ||
    typeof value.totalSets !== "number" ||
    typeof value.totalVolumeLb !== "number" ||
    typeof value.totalDurationMinutes !== "number" ||
    !Array.isArray(value.sessionDates) ||
    !value.sessionDates.every((date) => typeof date === "string")
  ) return null
  return value as TrainingLoad
}

export function weeklyFocusFromResult(result: unknown): WeeklyFocus | null {
  if (!Array.isArray(result)) return null
  const rows = result.filter((row): row is WeeklyFocus[number] => {
    if (!row || typeof row !== "object") return false
    const value = row as Partial<WeeklyFocus[number]>
    return typeof value.name === "string" &&
      typeof value.targetSets === "number" &&
      typeof value.currentSets === "number" &&
      typeof value.remainingSets === "number"
  })
  return rows.length
    ? rows.map((row) => ({
        name: row.name,
        targetSets: row.targetSets,
        currentSets: row.currentSets,
        remainingSets: row.remainingSets,
        lastTrainedAt:
          typeof row.lastTrainedAt === "string" ? row.lastTrainedAt : null,
      }))
    : null
}

type RawMuscle = {
  name?: string
  categoryName?: string | null
  weightedSets?: number
  lastTrainedAt?: string | null
  exercises?: { exerciseName?: string; weightedSets?: number }[]
}

/** Per-muscle work and recency from an sgym_muscle_overview result. */
export function muscleRecoveryFromResult(result: unknown): MuscleRecovery | null {
  if (!result || typeof result !== "object") return null
  const value = result as { days?: number; muscles?: RawMuscle[] }
  if (!Array.isArray(value.muscles)) return null
  const muscles = value.muscles
    // Muscles outside every group are library leftovers, not real muscles.
    .filter((m) => typeof m.name === "string" && typeof m.categoryName === "string")
    .map((m) => ({
      name: m.name as string,
      group: m.categoryName ?? null,
      weightedSets: Math.round((Number(m.weightedSets) || 0) * 10) / 10,
      lastTrainedAt: typeof m.lastTrainedAt === "string" ? m.lastTrainedAt : null,
      exercises: (m.exercises ?? [])
        .filter((e) => typeof e.exerciseName === "string")
        .map((e) => ({
          name: e.exerciseName as string,
          weightedSets: Math.round((Number(e.weightedSets) || 0) * 10) / 10,
        }))
        .slice(0, 3),
    }))
  if (!muscles.length) return null
  return { days: typeof value.days === "number" ? value.days : 7, muscles }
}

/** The app-side tool the model calls to draw numbers no card covers. */
export const SHOW_CHART_TOOL = {
  type: "function" as const,
  function: {
    name: "show_chart",
    description:
      "Show the user a chart card instead of writing a Markdown table, list of numbers or a text/ASCII chart. Use only numbers that came from SGym tool results (or simple sums, averages and differences of them). kind 'line' for a trend over time, 'bars' to compare amounts across labels (one or two series, e.g. this week vs last week), 'table' for mixed text and numbers. Keep labels short.",
    parameters: {
      type: "object",
      properties: {
        title: { type: "string", description: "Short title, e.g. 'Sets per muscle group'." },
        kind: { type: "string", enum: ["line", "bars", "table"] },
        unit: { type: "string", description: "Unit for the values, e.g. 'lb', 'sets', 'min'." },
        note: { type: "string", description: "Optional one-line footnote, e.g. the date range." },
        labels: {
          type: "array",
          items: { type: "string" },
          description: "For line and bars: one label per value, in order (dates for a line).",
        },
        series: {
          type: "array",
          description: "For line and bars: 1 to 3 series, each with one value per label.",
          items: {
            type: "object",
            properties: {
              name: { type: "string" },
              values: { type: "array", items: { type: "number" } },
            },
            required: ["name", "values"],
          },
        },
        columns: { type: "array", items: { type: "string" }, description: "For table: column headings." },
        rows: {
          type: "array",
          description: "For table: rows of cells, same length as columns.",
          items: { type: "array", items: { type: ["string", "number"] } },
        },
      },
      required: ["title", "kind"],
    },
  },
}

const MAX_LABELS = 40

/** Checks show_chart arguments; returns the chart or why it was rejected. */
export function customChartFromArgs(
  args: Record<string, unknown>
): { chart: CustomChart } | { error: string } {
  const title = typeof args.title === "string" ? args.title.trim().slice(0, 80) : ""
  const kind = args.kind
  if (!title) return { error: "title is required" }
  if (kind !== "line" && kind !== "bars" && kind !== "table") {
    return { error: "kind must be line, bars or table" }
  }
  const text = (v: unknown, max = 40) => {
    if (typeof v !== "string") return undefined
    const t = v.trim()
    return t.length > max ? `${t.slice(0, max - 1).trimEnd()}…` : t
  }
  const chart: CustomChart = {
    title,
    kind,
    unit: text(args.unit, 16),
    note: text(args.note, 220),
    labels: [],
    series: [],
  }
  if (kind === "table") {
    const columns = Array.isArray(args.columns)
      ? args.columns.map((c) => text(c) ?? "").slice(0, 6)
      : []
    const rows = Array.isArray(args.rows)
      ? args.rows
          .filter(Array.isArray)
          .slice(0, MAX_LABELS)
          .map((row) =>
            (row as unknown[])
              .slice(0, columns.length)
              .map((cell) =>
                typeof cell === "number" && Number.isFinite(cell)
                  ? cell
                  : (text(cell, 60) ?? "")
              )
          )
      : []
    if (!columns.length || !rows.length) return { error: "table needs columns and rows" }
    chart.columns = columns
    chart.rows = rows
    return { chart }
  }
  const labels = Array.isArray(args.labels)
    ? args.labels.map((l) => text(l, 24) ?? "").slice(0, MAX_LABELS)
    : []
  const series = Array.isArray(args.series)
    ? (args.series as { name?: unknown; values?: unknown }[]).slice(0, 3).map((s) => ({
        name: text(s?.name, 30) ?? "",
        values: Array.isArray(s?.values)
          ? (s.values as unknown[]).slice(0, labels.length).map((v) => Number(v))
          : [],
      }))
    : []
  if (!labels.length) return { error: "labels are required for line and bars" }
  if (
    !series.length ||
    series.some(
      (s) => s.values.length !== labels.length || s.values.some((v) => !Number.isFinite(v))
    )
  ) {
    return { error: "each series needs one finite number per label" }
  }
  chart.labels = labels
  chart.series = series
  return { chart }
}
