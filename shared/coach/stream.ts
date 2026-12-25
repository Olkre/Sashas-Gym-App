/** Client for the Convex /coach/shared/stream protocol. No UI or token storage. */
export type CoachRequest = {
  message: string
  model: string
  history: { role: "user" | "assistant"; content: string }[]
  requestId?: string
  conversationId?: string
  context?: string
  timeZone?: string
}

type JsonRecord = Record<string, unknown>
export type CoachStreamEvent =
  | { type: "chunk"; content: string }
  /** Preserve the entire activity, including structured chart payloads. */
  | { type: "activity"; activity: JsonRecord & { type: string } }
  /** Keep usage, traces, model and follow-ups intact for the UI adapter. */
  | { type: "done"; result: JsonRecord }

const MAX_FRAME_CHARS = 1_048_576

function record(value: unknown): value is JsonRecord {
  return typeof value === "object" && value !== null && !Array.isArray(value)
}

function decodeEvent(name: string, data: string): CoachStreamEvent {
  let value: unknown
  try { value = JSON.parse(data) } catch { throw new Error("Invalid Coach stream data.") }
  if (!record(value)) throw new Error("Invalid Coach stream event.")
  if (name === "error") throw new Error(typeof value.message === "string" ? value.message : "Coach request failed.")
  if (name === "chunk" && typeof value.content === "string") return { type: "chunk", content: value.content }
  if (name === "activity" && typeof value.type === "string") return { type: "activity", activity: value as JsonRecord & { type: string } }
  if (name === "done") return { type: "done", result: value }
  throw new Error("Unsupported Coach stream event.")
}

/** Handles fragmented UTF-8, CRLF, multiline data and final frames without LF.
 * An EOF before `done` is an interruption, never a successful empty reply. */
export async function* readCoachStream(
  body: ReadableStream<Uint8Array>,
  signal: AbortSignal
): AsyncGenerator<CoachStreamEvent> {
  signal.throwIfAborted()
  const reader = body.getReader()
  const decoder = new TextDecoder()
  let pending = ""
  let name = "message"
  let lines: string[] = []
  let frameChars = 0
  const abort = () => { void reader.cancel().catch(() => {}) }
  signal.addEventListener("abort", abort, { once: true })
  const line = (input: string): CoachStreamEvent | undefined => {
    const text = input.endsWith("\r") ? input.slice(0, -1) : input
    if (!text) {
      const data = lines.join("\n")
      const eventName = name
      name = "message"; lines = []; frameChars = 0
      return data ? decodeEvent(eventName, data) : undefined
    }
    frameChars += text.length
    if (frameChars > MAX_FRAME_CHARS) throw new Error("Coach stream event is too large.")
    if (text.startsWith(":")) return
    const colon = text.indexOf(":")
    const field = colon === -1 ? text : text.slice(0, colon)
    let value = colon === -1 ? "" : text.slice(colon + 1)
    if (value.startsWith(" ")) value = value.slice(1)
    if (field === "event") name = value
    if (field === "data") lines.push(value)
  }
  try {
    for (;;) {
      const { done, value } = await reader.read()
      signal.throwIfAborted()
      pending += decoder.decode(value, { stream: !done })
      let end: number
      while ((end = pending.indexOf("\n")) !== -1) {
        const event = line(pending.slice(0, end))
        pending = pending.slice(end + 1)
        if (event) {
          yield event
          if (event.type === "done") return
        }
      }
      if (pending.length + frameChars > MAX_FRAME_CHARS) throw new Error("Coach stream event is too large.")
      if (done) {
        if (pending) line(pending)
        const event = line("")
        if (event) {
          yield event
          if (event.type === "done") return
        }
        throw new Error("Coach response was interrupted. Your partial reply has been kept.")
      }
    }
  } finally {
    signal.removeEventListener("abort", abort)
    await reader.cancel().catch(() => {})
    reader.releaseLock()
  }
}

/** One authenticated request. The host refreshes its existing session before
 * returning a token. Never retries a POST, because Coach tools can write data. */
export function createCoachClient(options: {
  siteUrl: string
  getToken: () => Promise<string | null>
}) {
  const site = new URL(options.siteUrl)
  if (site.protocol !== "https:" || site.username || site.password || site.search || site.hash || (site.pathname !== "/" && site.pathname !== "")) {
    throw new Error("Coach requires an HTTPS backend origin.")
  }
  return async function streamCoach(
    request: CoachRequest,
    onEvent: (event: CoachStreamEvent) => void,
    signal: AbortSignal
  ) {
    signal.throwIfAborted()
    // Fail rather than silently discard attachments or caller-supplied identity.
    const keys = new Set(["message", "model", "history", "conversationId", "context", "timeZone", "requestId"])
    if (Object.keys(request).some(key => !keys.has(key)) || request.history.some(item => Object.keys(item).some(key => key !== "role" && key !== "content"))) {
      throw new Error("Unsupported Coach request fields.")
    }
    const token = await options.getToken()
    signal.throwIfAborted()
    if (!token) throw new Error("Sign in to use Coach.")
    const response = await fetch(`${site.origin}/coach/shared/stream`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
      body: JSON.stringify({ ...request, requestId: request.requestId ?? crypto.randomUUID() }),
      credentials: "omit",
      cache: "no-store",
      redirect: "error",
      signal,
    })
    if (!response.ok || !response.body) {
      const value: unknown = await response.json().catch(() => null)
      if (response.status === 404) throw new Error("The shared Coach backend has not been deployed to this environment yet.")
      throw new Error(record(value) && typeof value.error === "string" ? value.error : `Coach request failed (${response.status}).`)
    }
    if (!response.headers.get("Content-Type")?.toLowerCase().startsWith("text/event-stream")) {
      await response.body.cancel().catch(() => {})
      throw new Error("Expected a Coach event stream.")
    }
    for await (const event of readCoachStream(response.body, signal)) onEvent(event)
  }
}
