import { replyText } from "./reply-layout"
import { questionHistoryText } from "./questions"
import { readSse, type ChatEvent } from "@/lib/sse"
import type { ChatMessage } from "./message"
import type { ChatTransport } from "./transport"
export type { ChatMessage, ToolStep, ReplyTiming } from "./message"
import { apiHeaders, apiUrl, chatTransport } from "@/lib/host"
import { requestContent } from "@/lib/attachments"

/**
 * Sends the conversation to the Worker and calls onEvent for each streamed
 * event: text chunks, tool progress and errors.
 */
export async function streamChat(
  messages: Pick<
    ChatMessage,
    "role" | "content" | "attachedText" | "image" | "exerciseContext" | "question" | "insights"
  >[],
  model: string,
  onEvent: (event: ChatEvent) => void,
  signal: AbortSignal,
  conversationId?: string,
  catalogTicket?: string,
  transportOverride?: ChatTransport
) {
  const transport = transportOverride ?? chatTransport()
  if (transport) {
    signal.throwIfAborted()
    await transport.stream(
      {
        messages,
        model,
        conversationId,
        timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
      },
      (event) => {
        if (event.type === "error") throw new Error(event.message)
        if (event.type !== "done") onEvent(event)
      },
      signal
    )
    signal.throwIfAborted()
    return
  }
  const response = await fetch(apiUrl("/api/chat"), {
    method: "POST",
    headers: { ...apiHeaders(), "Content-Type": "application/json" },
    body: JSON.stringify({
      messages: messages.map(
        ({ role, content, attachedText, image, question, insights }) => ({
          role,
          content: [
            role === "assistant" ? replyText(content) : requestContent(content, attachedText),
            question ? questionHistoryText(question.request) : "",
          ]
            .filter(Boolean)
            .join("\n\n"),
          ...(image ? { image } : {}),
          ...sessionCards(role, insights),
        })
      ),
      exerciseContext: [...messages].reverse().find((m) => m.exerciseContext)
        ?.exerciseContext,
      conversationId,
      catalogTicket,
      model,
      timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    }),
    signal,
  })

  if (!response.ok || !response.body) {
    const body = (await response.json().catch(() => null)) as {
      error?: string
    } | null
    throw new Error(body?.error ?? `Request failed (${response.status})`)
  }

  for await (const data of readSse(response.body)) {
    const event = JSON.parse(data) as ChatEvent
    if (event.type === "done") return
    if (event.type === "error") throw new Error(event.message)
    onEvent(event)
  }
}

/** Prefetch only tool metadata; the server keeps the credential private. */
export async function warmSgym(
  signal: AbortSignal,
  transportOverride?: ChatTransport
): Promise<{ catalogTicket: string; expiresAt: number } | null> {
  const transport = transportOverride ?? chatTransport()
  if (transport) {
    signal.throwIfAborted()
    return transport.warm ? transport.warm(signal) : null
  }
  const response = await fetch(apiUrl("/api/chat/warm"), {
    method: "POST",
    headers: apiHeaders(),
    signal,
  })
  if (!response.ok || response.status === 204) return null
  const result = (await response.json()) as {
    catalogTicket?: unknown
    expiresAt?: unknown
  }
  return typeof result.catalogTicket === "string" &&
    typeof result.expiresAt === "number"
    ? { catalogTicket: result.catalogTicket, expiresAt: result.expiresAt }
    : null
}

/** Workout cards from an earlier reply, sent apart from the reply text. */
function sessionCards(
  role: ChatMessage["role"],
  insights: ChatMessage["insights"]
) {
  if (role !== "assistant") return {}
  const cards = (insights ?? [])
    .flatMap(({ insight }) =>
      insight.kind === "session"
        ? [JSON.stringify(insight.data).slice(0, 20_000)]
        : insight.kind === "exercises"
          ? [
              JSON.stringify({
                suggestedExercises: insight.data,
              }).slice(0, 8_000),
            ]
          : []
    )
    .slice(-4)
  return cards.length ? { cards } : {}
}
