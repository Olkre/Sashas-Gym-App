import type { ChatMessage } from "./message"
import type { ChatEvent } from "./sse"

/** The UI contract; each host owns authentication and backend selection. */
export type ChatRequest = {
  messages: (Pick<
    ChatMessage,
    "role" | "content" | "attachedText" | "image" | "exerciseContext" | "question" | "insights"
  > & { id?: string })[]
  model: string
  conversationId?: string
  timeZone: string
}

export type WarmCatalog = { catalogTicket: string; expiresAt: number }

export type ChatTransport = {
  /** Resolve only after completion; reject errors and interrupted streams.
   * Respect signal. Never retry a turn automatically: it may perform writes. */
  stream: (
    request: ChatRequest,
    onEvent: (event: ChatEvent) => void,
    signal: AbortSignal
  ) => Promise<void>
  /** Optional metadata prefetch. Omitting it performs no legacy Worker call. */
  warm?: (signal: AbortSignal) => Promise<WarmCatalog | null>
}
