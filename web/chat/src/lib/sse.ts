import type { Insight as InsightCard } from "./insights"
import type { QuestionRequest } from "./questions"

/**
 * Reads a `data:`-line event stream and yields each event's data string.
 * Blank lines and SSE comments (": ...") are skipped.
 */
export async function* readSse(
  body: ReadableStream<Uint8Array>
): AsyncGenerator<string> {
  const reader = body.getReader()
  const decoder = new TextDecoder()
  let buffer = ""
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      buffer += decoder.decode(value, { stream: true })
      const lines = buffer.split("\n")
      buffer = lines.pop() ?? ""
      for (const line of lines) {
        if (line.startsWith("data:")) yield line.slice(5).trim()
      }
    }
    if (buffer.startsWith("data:")) yield buffer.slice(5).trim()
  } finally {
    reader.releaseLock()
  }
}

/** One session of an exercise, reduced to what the lift chart plots. */
export type LiftSession = {
  date: string
  /** Heaviest set of the session. */
  topWeightLb: number
  topReps: number
  /** Best estimated one-rep max of the session (Epley). */
  e1rmLb: number
  /** Weight × reps summed over the session's sets. */
  volumeLb: number
  sets: number
}

/**
 * Progress for one exercise. `points` are the personal records (each time the
 * top weight went up); `sessions` is every session, oldest first. Charts saved
 * before `sessions` existed only have `points`.
 */
export type PrChart = {
  exercise: string
  points: { date: string; weightLb: number; reps: number }[]
  sessions?: LiftSession[]
}

export type TrainingLoad = {
  days: number
  sessions: number
  averageSessionsPerWeek: number
  totalSets: number
  totalVolumeLb: number
  totalDurationMinutes: number
  sessionDates: string[]
}

export type WeeklyFocus = {
  name: string
  targetSets: number
  currentSets: number
  remainingSets: number
  lastTrainedAt?: string | null
}[]

/**
 * Recent completed workouts. No longer sent or shown; kept so chats saved
 * before the card was removed still load.
 */
export type RecentWorkouts = {
  date: string
  minutes: number | null
  sets: number
  volumeLb: number
  title: string | null
  exercises: { name: string; sets: number; best: string | null }[]
  /** Muscle groups the workout mostly hit, most first. */
  groups: string[]
}[]

/** Every muscle's work in the window and when it was last trained. */
export type MuscleRecovery = {
  days: number
  muscles: {
    name: string
    group: string | null
    weightedSets: number
    lastTrainedAt: string | null
    exercises: { name: string; weightedSets: number }[]
  }[]
}

/**
 * A chart the model asked for with show_chart, for numbers no built-in card
 * covers. "line" and "bars" plot `series` against `labels`; "table" shows
 * `columns` and `rows`.
 */
export type CustomChart = {
  title: string
  kind: "line" | "bars" | "table"
  unit?: string
  note?: string
  labels: string[]
  series: { name: string; values: number[] }[]
  columns?: string[]
  rows?: (string | number)[][]
}

/**
 * Per-muscle numbers for the body map card: an exercise's activation
 * percentages ("activation") or weighted sets over a window ("volume").
 */
export type BodyMapChart = {
  title: string
  mode: "activation" | "volume"
  days: number | null
  workouts: number | null
  muscles: {
    name: string
    value: number
    lastTrainedAt: string | null
    /** Volume maps: the exercise that hit this muscle most. */
    note: string | null
  }[]
}

/** Exercises the model recommended with show_exercises; nothing is saved. */
export type ExerciseSuggestions = {
  title: string
  exercises: {
    name: string
    /** One sentence on why it helps. */
    why: string
    /** Short prescription such as "3 × 12". */
    dose: string | null
    exerciseType: string | null
  }[]
}

/** Chart cards built from SGym tool results or show_chart. */
export type ChartInsight =
  | { kind: "recent-workouts"; data: RecentWorkouts }
  | { kind: "muscle-recovery"; data: MuscleRecovery }
  | { kind: "custom"; data: CustomChart }
  | { kind: "body-map"; data: BodyMapChart }
  | { kind: "session"; data: WorkoutSession }
  | { kind: "exercises"; data: ExerciseSuggestions }

/**
 * Every card a reply can carry under `insights`: chart cards, or the
 * compare/anomaly/allocation cards from the insight tool (lib/insights.ts).
 * Their kinds never overlap, so saved chats from either version still load.
 */
export type Insight = ChartInsight | InsightCard

export function isChartInsight(insight: Insight): insight is ChartInsight {
  return "data" in insight
}

/** One workout with every exercise and set, for the session card. */
export type WorkoutSession = {
  id: string | null
  title: string | null
  startedAt: string
  minutes: number | null
  /** Still in progress (the unfinished workout). */
  live: boolean
  /** A workout saved for later with sgym_plan_workout, not done yet. */
  planned?: boolean
  /** Proposed in chat without saving or logging a workout. */
  preview?: boolean
  /** The user changed this unsaved plan in the card before saving it. */
  edited?: boolean
  notes?: string
  exercises: {
    name: string
    notes?: string
    /** SGym icon id, e.g. "ExerciseIcons/benchpress". */
    icon: string | null
    exerciseType: string | null
    sets: {
      reps: number | null
      weightLb: number | null
      seconds: number | null
      miles: number | null
    }[]
  }[]
}

/** One timed step of a reply, in ms from when the Worker started it. */
export type TimingSpan = {
  kind: "connect" | "model" | "tool" | "followups"
  label: string
  startMs: number
  ms: number
  /** Model steps: time until the first word or tool call arrived. */
  firstMs?: number
  /** Model steps: whether the step ended by asking for tools. */
  calledTools?: boolean
  failed?: boolean
  /** Tokens per second generated during this step. */
  tokensPerSecond?: number
  /** Generated token count. */
  tokens?: number
}

/** Events the Worker streams to the page for one reply. */
export type ChatEvent =
  | { type: "text"; text: string }
  | { type: "exercise-context"; context: string }
  | { type: "question"; id: string; request: QuestionRequest }
  | {
      type: "tool"
      id: string
      name: string
      status: "running" | "done" | "error"
      /** Short hint of what the tool was asked, e.g. an exercise name. */
      detail?: string
      /** The call's arguments, pretty-printed and cut short. */
      input?: string
      /** What the tool returned, pretty-printed and cut short. */
      output?: string
      /** A short count of the result, e.g. "8 sessions". */
      summary?: string
      /** How long the call took. */
      ms?: number
      error?: string
    }
  | { type: "chart"; id: string; chart: PrChart }
  | { type: "training-load"; id: string; data: TrainingLoad }
  | { type: "weekly-focus"; id: string; data: WeeklyFocus }
  | { type: "insight"; id: string; insight: Insight }
  | { type: "followups"; items: string[] }
  | {
      type: "timing"
      spans: TimingSpan[]
      totalMs: number
      tokensPerSecond?: number
      usage?: {
        promptTokens?: number
        completionTokens?: number
        totalTokens?: number
      }
    }
  /** The reply text is complete; follow-ups may still be on the way. */
  | { type: "settled" }
  | { type: "error"; message: string }
  | { type: "done" }
