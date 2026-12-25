import type { ChatTransport } from "../../web/chat/src/lib/transport"
import type { ChatEvent } from "../../web/chat/src/lib/sse"
import { questionHistoryText } from "../../web/chat/src/lib/questions"
import { requestContent } from "../../web/chat/src/lib/attachments"
import { createCoachClient } from "./stream"
import { isCustomModelId } from "../../web/chat/src/lib/models"

/** Adapt the canonical Convex stream to the reusable chat UI. Rich blocks stay
 * in the transcript and require the host's SGym rich-content renderer. */
export function createSharedCoachTransport(options: {
  siteUrl: string
  getToken: () => Promise<string | null>
  allowedModels: readonly { id: string }[]
  /** Admin accounts may type any model ID; the server enforces the same gate. */
  allowCustomModels?: boolean
  getContext?: () => string | undefined
}): ChatTransport {
  const streamCoach = createCoachClient(options)
  return {
    async stream(request, emit, signal) {
      if (!options.allowedModels.some(model => model.id === request.model) && !(options.allowCustomModels && isCustomModelId(request.model))) throw new Error("This model is no longer available. Choose another model.")
      if (request.messages.some(message => message.image)) throw new Error("Images are not supported by the shared Coach yet. Start a text-only chat.")
      if (request.messages.some(message => message.exerciseContext || message.insights?.length)) throw new Error("This history belongs to the previous Coach. Start a new shared Coach chat.")
      const messages = request.messages.map(message => ({
        role: message.role,
        content: [requestContent(message.content, message.attachedText), message.question ? questionHistoryText(message.question.request) : ""].filter(Boolean).join("\n\n"),
      }))
      const latest = messages.at(-1)
      if (!latest || latest.role !== "user" || !latest.content.trim()) throw new Error("A user message is required.")
      let sequence = 0
      type Tool = Extract<ChatEvent, { type: "tool" }>
      const pending: Tool[] = []
      const correlated = new Map<string, string>()
      const sendTool = (tool: Tool) => emit({ ...tool })
      try {
        await streamCoach({
          requestId: request.messages.at(-1)?.id ?? crypto.randomUUID(),
          message: latest.content,
          history: messages.slice(0, -1),
          model: request.model,
          conversationId: request.conversationId,
          timeZone: request.timeZone,
          context: options.getContext?.(),
        }, event => {
          if (event.type === "chunk") emit({ type: "text", text: event.content })
          if (event.type === "activity") {
            const activity = event.activity
            const known = ["jev_start", "jev_done", "tool_selected", "tool_arguments", "tool_start", "tool_done", "ui", "response_start", "response_done", "failed"]
            if (!known.includes(activity.type)) throw new Error("Unsupported Coach activity. Refresh before continuing.")
            if ((activity.type === "tool_start" || activity.type === "tool_done") && typeof activity.tool !== "string") throw new Error("Invalid Coach tool activity.")
            if (activity.type === "tool_start" && typeof activity.tool === "string") {
              const callId = typeof activity.callId === "string" ? activity.callId : undefined
              const id = `coach-call-${++sequence}`
              if (callId) correlated.set(callId, id)
              const tool: Tool = {
                type: "tool", id,
                name: activity.tool, status: "running",
                // Old deployments have no correlation IDs. Do not associate
                // arguments with a potentially out-of-order same-name result.
                input: callId ? JSON.stringify(activity.args, null, 2) : undefined,
              }
              pending.push(tool)
              sendTool(tool)
            }
            if (activity.type === "tool_done" && typeof activity.tool === "string") {
              const callId = typeof activity.callId === "string" ? activity.callId : undefined
              const index = pending.findIndex(tool => callId ? tool.id === correlated.get(callId) : tool.name === activity.tool)
              const [started] = index === -1 ? [] : pending.splice(index, 1)
              if (callId) correlated.delete(callId)
              sendTool({
                type: "tool", id: started?.id ?? `coach-call-${++sequence}`,
                name: activity.tool, status: activity.error ? "error" : "done",
                input: started?.input,
                output: typeof activity.result === "string" ? activity.result : undefined,
                ms: typeof activity.ms === "number" ? activity.ms : undefined,
                error: typeof activity.error === "string" ? activity.error : undefined,
              })
            }
            if (activity.type === "ui") {
              if (!activity.chart || typeof activity.chart !== "object" || Array.isArray(activity.chart)) throw new Error("Invalid Coach chart payload.")
              emit({ type: "text", text: `\n\n:::sgym-ui progress-chart\n${JSON.stringify(activity.chart)}\n:::\n\n` })
            }
            if (activity.type === "failed") throw new Error(typeof activity.message === "string" ? activity.message : "Coach failed.")
          }
          if (event.type === "done") {
            if (pending.length) throw new Error("Coach ended before reporting tool completion.")
            const followUps = event.result.followUps
            if (Array.isArray(followUps)) emit({ type: "followups", items: followUps.filter((item): item is string => typeof item === "string").slice(0, 3) })
            emit({ type: "settled" })
            emit({ type: "done" })
          }
        }, signal)
      } catch (error) {
        for (const tool of pending) sendTool({ ...tool, status: "error", error: signal.aborted ? "Interrupted" : "Tool completion was not received" })
        throw error
      }
    },
  }
}
