/**
 * Insight cards the assistant can show inside a reply. The Worker builds
 * them from SGym data (server/insights.ts) and streams them to the page.
 */

/** One lift's estimated one-rep max, session by session. */
export type LiftSeries = {
  exercise: string
  points: { date: string; e1rm: number; weightLb: number; reps: number }[]
  /** Last e1RM minus first, in lb. */
  changeLb: number
  /** The same change as a percent of the first e1RM. */
  changePct: number
}

/** Two (or three) lifts side by side over the same window. */
export type CompareInsight = {
  kind: "compare"
  days: number
  series: LiftSeries[]
}

/** One rolling 7-day window of training. */
export type TrainingWeek = {
  /** Start of the window (ISO). */
  start: string
  sessions: number
  sets: number
  volumeLb: number
}

/** A week that stands out against the others. */
export type AnomalyInsight = {
  kind: "anomaly"
  /** Oldest first. */
  weeks: TrainingWeek[]
  /** Index into weeks of the week that stands out. */
  flagged: number
  direction: "spike" | "drop" | "missed"
  metric: "volumeLb" | "sets"
  /** Average of the other weeks, for the threshold line. */
  average: { sessions: number; sets: number; volumeLb: number }
}

/** How sets were split between muscle groups. */
export type AllocationGroup = {
  name: string
  sets: number
  pct: number
  /** The group's weekly set goal, when one is set. */
  weeklyTarget: number | null
  /** The group's muscles, most trained first. */
  muscles: { name: string; sets: number }[]
}

export type AllocationInsight = {
  kind: "allocation"
  days: number
  totalSets: number
  groups: AllocationGroup[]
}

export type Insight = (CompareInsight | AnomalyInsight | AllocationInsight) & {
  /** A follow-up question in the user's voice, shown as a button. */
  question?: string
}
