import type { QuestionRequest, QuestionAnswer } from "./questions"
import type {
  ChatEvent, PrChart, TrainingLoad, WeeklyFocus, Insight, TimingSpan,
} from "./sse"

export type ToolStep = Omit<Extract<ChatEvent, { type: "tool" }>, "type"> & {
  /** When the page first saw the call (ms since epoch). */
  startedAt?: number
  /** When the page saw it finish. */
  endedAt?: number
}

export type ChatMessage = {
  id: string
  role: "user" | "assistant"
  content: string
  /** Optional pasted image, retained as a data URL with this message. */
  image?: string
  /** Text files sent with a user message, by name. The bubble shows these. */
  attachmentNames?: string[]
  /** Text read from those files; sent to Coach after `content`, not shown. */
  attachedText?: string
  /** Server-signed exercise hints, scoped to this conversation; no cached history. */
  exerciseContext?: string
  question?: {
    id: string
    request: QuestionRequest
    answers?: QuestionAnswer[]
  }
  /** When the reply was requested and when its first word arrived (ms since
   * epoch), for the step log's thinking and writing times. */
  startedAt?: number
  textAt?: number
  /** SGym tools the assistant used while writing this reply. */
  tools?: ToolStep[]
  /** Chart rows in first-arrival order, retained with saved conversations. */
  chartGroupOrder?: string[]
  /** PR charts built from the tool results. */
  charts?: { id: string; chart: PrChart }[]
  trainingLoads?: { id: string; data: TrainingLoad }[]
  weeklyFocus?: { id: string; data: WeeklyFocus }[]
  /** Chart cards (recent workouts, muscle recovery, custom charts, body map,
   * session) and insight cards (compare, anomaly, allocation). */
  insights?: { id: string; insight: Insight }[]
  /** Suggested next questions, shown once the reply is done. */
  followUps?: string[]
  /** Where the time went, for the timing breakdown. */
  timing?: ReplyTiming
}

export type ReplyTiming = {
  model: string
  /** Steps the Worker timed. */
  spans: TimingSpan[]
  /** Time spent in the Worker. */
  serverMs?: number
  /** From pressing send until the first streamed event arrived. */
  firstEventMs?: number
  /** From pressing send until the reply finished, as seen in the page. */
  totalMs?: number
  /** Generation throughput in tokens per second. */
  tokensPerSecond?: number
  /** Token usage metadata if reported by the provider. */
  usage?: {
    promptTokens?: number
    completionTokens?: number
    totalTokens?: number
  }
}
