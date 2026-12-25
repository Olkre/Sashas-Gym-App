import type { SVGProps } from "react"
import {
  ActivityIcon,
  BodySilhouetteIcon,
  CalendarIcon,
  ChartNoAxesCombinedIcon,
  DeadliftIcon,
  MessageSquareIcon,
  MessageSquareReplyIcon,
  PenLineIcon,
  PlugIcon,
  TargetIcon,
  WifiIcon,
  WrenchIcon,
  XIcon,
} from "@/components/icons"
import { toolTitle } from "@/components/tool-trace"
import { cn } from "cn"

import type { ChatMessage, ReplyTiming } from "@/lib/chat"
import { DEFAULT_MODELS, MODELS, type ChatModelOption } from "@/lib/models"
import type { TimingSpan } from "@/lib/sse"

export function formatCost(usd: number): string {
  if (usd <= 0) return "Free"
  if (usd < 0.0001) return "<$0.0001"
  if (usd < 0.01) return `$${usd.toFixed(4)}`
  return `$${usd.toFixed(3)}`
}

export function getToolIcon(name: string): React.ComponentType<{ className?: string }> {
  if (name === "ask_question") return MessageSquareIcon
  if (/bodymap|muscle/.test(name)) return BodySilhouetteIcon
  if (/progress|comparison|show_chart/.test(name)) return ChartNoAxesCombinedIcon
  if (/exercise/.test(name)) return DeadliftIcon
  if (/training_load/.test(name)) return ActivityIcon
  if (/weekly_focus|recommendation/.test(name)) return TargetIcon
  if (/session|calendar|plan_workout/.test(name)) return CalendarIcon
  if (/connect/.test(name)) return PlugIcon
  return WrenchIcon
}

function ThinkingIcon(props: SVGProps<SVGSVGElement>) {
  return (
    <svg
      width="20"
      height="20"
      viewBox="0 0 20 20"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
      {...props}
    >
      <path
        d="M8.07671 2C8.60871 2 9.10071 2.172 9.49971 2.464V6H8.91271C8.79476 5.66639 8.56267 5.38522 8.25747 5.20618C7.95226 5.02715 7.59359 4.96177 7.24484 5.0216C6.89609 5.08144 6.57973 5.26264 6.35166 5.53317C6.12358 5.8037 5.99849 6.14616 5.99849 6.5C5.99849 6.85384 6.12358 7.1963 6.35166 7.46683C6.57973 7.73736 6.89609 7.91856 7.24484 7.9784C7.59359 8.03823 7.95226 7.97285 8.25747 7.79382C8.56267 7.61478 8.79476 7.33361 8.91271 7H9.49971V17.232C8.96971 17.709 8.26971 18 7.49971 18C6.77555 17.9996 6.07599 17.7373 5.53012 17.2614C4.98425 16.7856 4.62892 16.1283 4.52971 15.411C3.96913 15.2843 3.45226 15.011 3.03194 14.6191C2.61161 14.2271 2.30293 13.7306 2.13744 13.1802C1.97195 12.6298 1.9556 12.0454 2.09006 11.4866C2.22452 10.9279 2.50496 10.4148 2.90271 10H5.49971C5.63232 10 5.75949 10.0527 5.85326 10.1464C5.94703 10.2402 5.99971 10.3674 5.99971 10.5V11.087C5.6661 11.2049 5.38493 11.437 5.20589 11.7422C5.02685 12.0474 4.96147 12.4061 5.02131 12.7549C5.08115 13.1036 5.26234 13.42 5.53288 13.6481C5.80341 13.8761 6.14586 14.0012 6.49971 14.0012C6.85355 14.0012 7.196 13.8761 7.46654 13.6481C7.73707 13.42 7.91827 13.1036 7.97811 12.7549C8.03794 12.4061 7.97256 12.0474 7.79352 11.7422C7.61449 11.437 7.33331 11.2049 6.99971 11.087V10.5C6.99971 10.1022 6.84167 9.72064 6.56037 9.43934C6.27906 9.15804 5.89753 9 5.49971 9H3.50671C3.17835 8.56883 3.00027 8.04197 2.99971 7.5V7.302C2.99971 6.016 3.90771 4.908 5.16871 4.656L5.57471 4.574L5.69971 3.948C5.80973 3.39861 6.10668 2.90431 6.54004 2.54916C6.9734 2.19401 7.51641 1.99995 8.07671 2ZM11.9227 2C13.0777 2 14.0727 2.816 14.2997 3.948L14.4247 4.574L14.8307 4.656C15.4422 4.77866 15.9924 5.10925 16.3878 5.5916C16.7832 6.07394 16.9994 6.6783 16.9997 7.302V7.5C16.999 7.84531 16.9267 8.18672 16.7875 8.50272C16.6482 8.81871 16.445 9.10243 16.1907 9.336C16.7922 9.63281 17.2869 10.1087 17.6068 10.6982C17.9267 11.2877 18.0561 11.9618 17.9772 12.6279C17.8982 13.2939 17.6148 13.9192 17.166 14.4176C16.7171 14.9159 16.1249 15.263 15.4707 15.411C15.3715 16.1285 15.016 16.7859 14.4699 17.2617C13.9238 17.7376 13.224 17.9998 12.4997 18C11.7297 18 11.0297 17.709 10.4997 17.232V13H12.4997C12.8975 13 13.2791 12.842 13.5604 12.5607C13.8417 12.2794 13.9997 11.8978 13.9997 11.5V10.912C14.3341 10.795 14.6163 10.5633 14.796 10.2581C14.9758 9.95277 15.0415 9.59366 14.9816 9.24449C14.9216 8.89532 14.7398 8.5787 14.4685 8.35086C14.1972 8.12302 13.854 7.99871 13.4997 8C13.147 8.00145 12.806 8.12718 12.5368 8.35508C12.2675 8.58298 12.0872 8.89849 12.0275 9.24615C11.9678 9.59381 12.0326 9.95139 12.2104 10.256C12.3882 10.5607 12.6677 10.793 12.9997 10.912V11.5C12.9997 11.6326 12.947 11.7598 12.8533 11.8536C12.7595 11.9473 12.6323 12 12.4997 12H10.4997V2.464C10.8997 2.172 11.3897 2 11.9227 2ZM6.49971 12C6.63232 12 6.75949 12.0527 6.85326 12.1464C6.94703 12.2402 6.99971 12.3674 6.99971 12.5C6.99971 12.6326 6.94703 12.7598 6.85326 12.8536C6.75949 12.9473 6.63232 13 6.49971 13C6.3671 13 6.23992 12.9473 6.14615 12.8536C6.05239 12.7598 5.99971 12.6326 5.99971 12.5C5.99971 12.3674 6.05239 12.2402 6.14615 12.1464C6.23992 12.0527 6.3671 12 6.49971 12ZM13.4997 9C13.6323 9 13.7595 9.05268 13.8533 9.14645C13.947 9.24021 13.9997 9.36739 13.9997 9.5C13.9997 9.63261 13.947 9.75979 13.8533 9.85355C13.7595 9.94732 13.6323 10 13.4997 10C13.3671 10 13.2399 9.94732 13.1462 9.85355C13.0524 9.75979 12.9997 9.63261 12.9997 9.5C12.9997 9.36739 13.0524 9.24021 13.1462 9.14645C13.2399 9.05268 13.3671 9 13.4997 9ZM7.49971 6C7.63232 6 7.75949 6.05268 7.85326 6.14645C7.94703 6.2402 7.99971 6.36739 7.99971 6.5C7.99971 6.63261 7.94703 6.75979 7.85326 6.85355C7.75949 6.94732 7.63232 7 7.49971 7C7.3671 7 7.23992 6.94732 7.14615 6.85355C7.05239 6.75979 6.99971 6.63261 6.99971 6.5C6.99971 6.36739 7.05239 6.24021 7.14615 6.14645C7.23992 6.05268 7.3671 6 7.49971 6Z"
        fill="currentColor"
      />
    </svg>
  )
}

export function formatMs(ms: number) {
  if (ms < 1000) return `${Math.round(ms)}ms`
  if (ms < 60_000) return `${(ms / 1000).toFixed(1)}s`
  return `${Math.floor(ms / 60_000)}m ${((ms % 60_000) / 1000).toFixed(0)}s`
}

/** The reply's total time: what the page saw, or the Worker's if longer. */
export function totalMs(timing: ReplyTiming) {
  return Math.max(timing.totalMs ?? 0, timing.serverMs ?? 0)
}

type LogEntry = {
  icon: React.ComponentType<{ className?: string }>
  label: string
  detail?: string
  startMs: number
  ms: number
  failed?: boolean
  kind?: "connect" | "think" | "tool" | "write" | "followups" | "network" | "other"
}

/** Turns the Worker's spans into a run log: think, call a tool, think, write. */
function toLog(spans: TimingSpan[]): LogEntry[] {
  const log: LogEntry[] = []
  for (const span of spans) {
    if (span.kind === "connect") {
      log.push({
        icon: PlugIcon,
        label: span.failed ? "Couldn't prepare SGym tools" : "Prepared SGym tools",
        startMs: span.startMs,
        ms: span.ms,
        failed: span.failed,
        kind: "connect",
      })
    } else if (span.kind === "tool") {
      log.push({
        icon: getToolIcon(span.label),
        label: toolTitle(span.label),
        startMs: span.startMs,
        ms: span.ms,
        failed: span.failed,
        kind: "tool",
      })
    } else if (span.kind === "followups") {
      log.push({
        icon: MessageSquareReplyIcon,
        label: "Suggested follow-ups",
        startMs: span.startMs,
        ms: span.ms,
        failed: span.failed,
        kind: "followups",
      })
    } else {
      // A model step: waiting for its first word is the "thinking"; the rest
      // is either picking tools or writing the reply.
      const isInitial =
        log.length === 0 || (log.length === 1 && log[0].kind === "connect")
      const first = Math.min(span.firstMs ?? 0, span.ms)
      const rest = span.calledTools
        ? "Picked tools"
        : span.tokensPerSecond
          ? `Wrote reply (${Math.round(span.tokensPerSecond)} tok/s)`
          : "Wrote the reply"
      if (span.failed) {
        log.push({
          icon: ThinkingIcon,
          label: "Model failed",
          startMs: span.startMs,
          ms: span.ms,
          failed: true,
          kind: "think",
        })
        continue
      }
      if (first > 0) {
        log.push({
          icon: ThinkingIcon,
          label: isInitial ? "Initial message" : "Thinking",
          startMs: span.startMs,
          ms: first,
          kind: "think",
        })
      }
      log.push({
        icon: span.calledTools ? WrenchIcon : PenLineIcon,
        label: rest,
        startMs: span.startMs + first,
        ms: span.ms - first,
        kind: span.calledTools ? "tool" : "write",
      })
    }
  }
  return log
}

/**
 * Reconstructs detailed step-by-step breakdown from message timestamps and tool runs
 * when server spans are empty or not streamed.
 */
function buildFallbackLog(
  timing: ReplyTiming,
  message?: ChatMessage
): LogEntry[] {
  const log: LogEntry[] = []
  if (!message) return log

  const total = Math.max(totalMs(timing), 1)
  const t0 = message.startedAt
  const tools = message.tools ?? []

  if (tools.length > 0) {
    const sortedTools = [...tools].sort((a, b) => {
      const aStart = a.startedAt ?? 0
      const bStart = b.startedAt ?? 0
      return aStart - bStart
    })

    const firstTool = sortedTools[0]
    const firstToolStart =
      t0 !== undefined && firstTool.startedAt !== undefined
        ? Math.max(0, firstTool.startedAt - t0)
        : timing.firstEventMs ?? 0

    // 1. Initial message / thinking before first tool
    if (firstToolStart > 80) {
      log.push({
        icon: ThinkingIcon,
        label: "Initial message",
        startMs: 0,
        ms: firstToolStart,
        kind: "think",
      })
    }

    // 2. Tool calls and thinking intervals in between
    let lastActivityEnd = Math.max(0, firstToolStart)

    for (let i = 0; i < sortedTools.length; i++) {
      const tool = sortedTools[i]
      const toolStart =
        t0 !== undefined && tool.startedAt !== undefined
          ? Math.max(0, tool.startedAt - t0)
          : lastActivityEnd

      const duration =
        tool.ms ??
        (tool.endedAt !== undefined && tool.startedAt !== undefined
          ? Math.max(0, tool.endedAt - tool.startedAt)
          : 0)
      const toolDuration = Math.max(duration, 1)

      const toolEnd =
        t0 !== undefined && tool.endedAt !== undefined
          ? Math.max(toolStart, tool.endedAt - t0)
          : toolStart + toolDuration

      // Pause/thinking between tool batches
      const gap = toolStart - lastActivityEnd
      if (gap > 100) {
        log.push({
          icon: ThinkingIcon,
          label: "Thinking",
          startMs: lastActivityEnd,
          ms: gap,
          kind: "think",
        })
      }

      log.push({
        icon: getToolIcon(tool.name),
        label: toolTitle(tool.name),
        detail: tool.detail || tool.summary,
        startMs: toolStart,
        ms: toolDuration,
        failed: tool.status === "error",
        kind: "tool",
      })

      lastActivityEnd = Math.max(lastActivityEnd, toolEnd)
    }

    // 3. Post-tools phase: thinking and writing the final response
    const textStart =
      t0 !== undefined && message.textAt !== undefined
        ? Math.max(0, message.textAt - t0)
        : undefined

    if (textStart !== undefined && textStart > lastActivityEnd) {
      const thinkMs = textStart - lastActivityEnd
      if (thinkMs > 80) {
        log.push({
          icon: ThinkingIcon,
          label: "Thinking",
          startMs: lastActivityEnd,
          ms: thinkMs,
          kind: "think",
        })
      }
      const writeStart = Math.max(lastActivityEnd, textStart)
      const writeMs = total - writeStart
      if (writeMs > 0) {
        log.push({
          icon: PenLineIcon,
          label: timing.tokensPerSecond
            ? `Wrote reply (${Math.round(timing.tokensPerSecond)} tok/s)`
            : "Wrote the reply",
          startMs: writeStart,
          ms: writeMs,
          kind: "write",
        })
      }
    } else if (total > lastActivityEnd) {
      const remaining = total - lastActivityEnd
      if (remaining > 80) {
        let estWriteMs = 0
        if (
          timing.tokensPerSecond &&
          timing.tokensPerSecond > 0 &&
          timing.usage?.completionTokens
        ) {
          estWriteMs = Math.min(
            remaining,
            Math.round(
              (timing.usage.completionTokens / timing.tokensPerSecond) * 1000
            )
          )
        } else if (timing.tokensPerSecond && timing.tokensPerSecond > 0) {
          estWriteMs = Math.min(
            remaining,
            Math.round((200 / timing.tokensPerSecond) * 1000)
          )
        }

        const thinkMs = remaining - estWriteMs
        if (thinkMs > 80) {
          log.push({
            icon: ThinkingIcon,
            label: "Thinking",
            startMs: lastActivityEnd,
            ms: thinkMs,
            kind: "think",
          })
        }
        if (estWriteMs > 80) {
          log.push({
            icon: PenLineIcon,
            label: timing.tokensPerSecond
              ? `Wrote reply (${Math.round(timing.tokensPerSecond)} tok/s)`
              : "Wrote the reply",
            startMs: lastActivityEnd + thinkMs,
            ms: estWriteMs,
            kind: "write",
          })
        } else if (thinkMs <= 80) {
          log.push({
            icon: PenLineIcon,
            label: "Wrote the reply",
            startMs: lastActivityEnd,
            ms: remaining,
            kind: "write",
          })
        }
      }
    }
  } else {
    // No tools used: show thinking time vs writing time if available
    const firstWordMs =
      t0 !== undefined && message.textAt !== undefined
        ? Math.max(0, message.textAt - t0)
        : timing.firstEventMs
    if (firstWordMs && firstWordMs > 100 && firstWordMs < total) {
      log.push({
        icon: ThinkingIcon,
        label: "Thinking",
        startMs: 0,
        ms: firstWordMs,
        kind: "think",
      })
      log.push({
        icon: PenLineIcon,
        label: timing.tokensPerSecond
          ? `Wrote reply (${Math.round(timing.tokensPerSecond)} tok/s)`
          : "Wrote the reply",
        startMs: firstWordMs,
        ms: total - firstWordMs,
        kind: "write",
      })
    } else {
      log.push({
        icon: ThinkingIcon,
        label: timing.tokensPerSecond
          ? `Response generated (${Math.round(timing.tokensPerSecond)} tok/s)`
          : "Response generated",
        startMs: 0,
        ms: total,
        kind: "think",
      })
    }
  }

  return log
}

/** Where a reply's time went, as a log of the run in order. */
export function TimingPanel({
  timing,
  message,
  models,
  onClose,
}: {
  timing: ReplyTiming
  message?: ChatMessage
  models?: readonly ChatModelOption[]
  onClose: () => void
}) {
  const hasServerMs = timing.serverMs !== undefined
  const server = timing.serverMs ?? timing.totalMs ?? 0
  const initialTotal = Math.max(totalMs(timing), 1)
  const outside = hasServerMs ? Math.max(0, (timing.totalMs ?? server) - server) : 0
  const catalog = models && models.length > 0 ? models : (MODELS.length > 0 ? MODELS : DEFAULT_MODELS)
  const modelOption = catalog.find((m) => m.id === timing.model)
  const model = modelOption?.label ?? timing.model

  let log = toLog(timing.spans)
  const hasToolSpans = log.some((e) => e.kind === "tool")
  const hasMessageTools = (message?.tools?.length ?? 0) > 0
  if (log.length === 0 || (!hasToolSpans && hasMessageTools)) {
    log = buildFallbackLog(timing, message)
  }
  if (log.length === 0) {
    const elapsed = hasServerMs ? server : (timing.totalMs ?? initialTotal)
    if (elapsed > 0) {
      log.push({
        icon: ThinkingIcon,
        label: timing.tokensPerSecond
          ? `Response generated (${Math.round(timing.tokensPerSecond)} tok/s)`
          : "Response generated",
        startMs: 0,
        ms: elapsed,
        kind: "think",
      })
    }
  }
  if (outside > 0) {
    log.push({
      icon: WifiIcon,
      label: "Network and page",
      startMs: server,
      ms: outside,
      kind: "network",
    })
  }

  const maxSpanEnd = log.reduce((max, e) => Math.max(max, e.startMs + e.ms), 0)
  const total = Math.max(initialTotal, maxSpanEnd, 1)

  const slowest = log.reduce(
    (best, e, i) => (best === -1 || e.ms > log[best].ms ? i : best),
    -1
  )

  const toolCount = log.filter((e) => e.kind === "tool").length
  const toolsMs = log
    .filter((e) => e.kind === "tool")
    .reduce((sum, e) => sum + e.ms, 0)
  const thinkMs = log
    .filter((e) => e.kind === "think")
    .reduce((sum, e) => sum + e.ms, 0)
  const writeMs = log
    .filter((e) => e.kind === "write")
    .reduce((sum, e) => sum + e.ms, 0)

  let costLabel: string | null = null
  let costTooltip: string | undefined = undefined

  if (modelOption?.pricePerMillionUsd) {
    const { input, output } = modelOption.pricePerMillionUsd
    if (input === 0 && output === 0) {
      costLabel = "Free"
      costTooltip = "Free model"
    } else {
      const inTokens = timing.usage?.promptTokens ?? 1500
      const outTokens = timing.usage?.completionTokens ?? 50
      const costUsd = (inTokens * input + outTokens * output) / 1_000_000
      costLabel = `Est. ${formatCost(costUsd)}`
      costTooltip = `Estimated cost: ~$${costUsd.toFixed(6)} (~${inTokens.toLocaleString()} in / ~${outTokens.toLocaleString()} out tokens)`
    }
  }

  return (
    <div className="flex max-w-lg flex-col gap-2 rounded-lg bg-muted/60 p-2.5 ring-1 ring-foreground/5">
      <div className="flex items-baseline justify-between gap-3">
        <div className="flex items-baseline gap-1.5 flex-wrap">
          <span className="text-xs font-medium text-foreground">
            {formatMs(total)} total
          </span>
          {timing.tokensPerSecond ? (
            <span className="font-mono text-[11px] text-muted-foreground tabular-nums">
              · {Math.round(timing.tokensPerSecond)} tok/s
            </span>
          ) : null}
          {costLabel ? (
            <span
              className="font-mono text-[11px] text-muted-foreground tabular-nums cursor-default"
              title={costTooltip}
            >
              · {costLabel}
            </span>
          ) : null}
        </div>
        <div className="flex min-w-0 items-center gap-1">
          <span className="truncate text-[11px] text-muted-foreground">
            {model}
            {timing.firstEventMs !== undefined &&
              ` · first update after ${formatMs(timing.firstEventMs)}`}
          </span>
          <button
            type="button"
            aria-label="Close timing details"
            title="Close timing details"
            onClick={onClose}
            className="flex size-5 shrink-0 items-center justify-center rounded-md text-muted-foreground/70 transition-colors duration-100 outline-none hover:bg-muted hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50"
          >
            <XIcon className="size-3.5" />
          </button>
        </div>
      </div>

      <ol className="flex flex-col">
        {log.map((entry, i) => {
          const Icon = entry.icon
          return (
            <li
              key={i}
              className="grid grid-cols-[3.25rem_1rem_minmax(0,1fr)_5rem_3.25rem] items-center gap-2 py-[3px]"
            >
              <span className="font-mono text-[10.5px] text-muted-foreground/70 tabular-nums">
                +{formatMs(entry.startMs)}
              </span>
              <Icon
                className={cn(
                  "size-3.5",
                  entry.failed ? "text-destructive" : "text-muted-foreground"
                )}
              />
              <span
                className={cn(
                  "truncate text-[12px]",
                  entry.failed ? "text-destructive" : "text-foreground",
                  i === slowest && "font-medium"
                )}
              >
                {entry.label}
                {entry.detail && (
                  <span className="ml-1 text-muted-foreground/70 font-normal">
                    · {entry.detail}
                  </span>
                )}
              </span>
              <span className="relative h-1.5 rounded-full bg-foreground/5">
                <span
                  className={cn(
                    "absolute inset-y-0 left-0 rounded-full",
                    entry.failed
                      ? "bg-destructive/60"
                      : i === slowest
                        ? "bg-foreground/80"
                        : "bg-foreground/35"
                  )}
                  style={{ width: `${Math.min(100, Math.max((entry.ms / total) * 100, 3))}%` }}
                />
              </span>
              <span
                className={cn(
                  "text-right font-mono text-[11px] tabular-nums",
                  i === slowest ? "text-foreground" : "text-muted-foreground"
                )}
              >
                {formatMs(entry.ms)}
              </span>
            </li>
          )
        })}
      </ol>

      {toolCount > 0 && (
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1 pt-1.5 border-t border-foreground/5 text-[11px] text-muted-foreground">
          <span>
            {toolCount} {toolCount === 1 ? "tool" : "tools"} ({formatMs(toolsMs)})
          </span>
          {thinkMs > 0 && <span>Thinking ({formatMs(thinkMs)})</span>}
          {writeMs > 0 && <span>Writing ({formatMs(writeMs)})</span>}
        </div>
      )}
    </div>
  )
}
