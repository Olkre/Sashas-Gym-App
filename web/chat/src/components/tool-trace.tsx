import * as React from "react"
import {
  BrainIcon,
  MessageSquareIcon,
  ActivityIcon,
  BodySilhouetteIcon,
  CalendarIcon,
  ChartNoAxesCombinedIcon,
  DeadliftIcon,
  PlugIcon,
  TargetIcon,
  WrenchIcon,
  ChevronDownIcon,
  ChevronRightIcon,
  CircleAlertIcon,
  PenLineIcon,
  PencilIcon,
} from "@/components/icons"
import { LoaderGrid } from "@/components/loading-state"
import { cn } from "cn"

import type { ChatMessage, ToolStep } from "@/lib/chat"

const EASE = "cubic-bezier(0.23,1,0.32,1)"
/** Shorter pauses between tool calls are the same model step, not thinking. */
const MIN_THINK_MS = 150
const SWAP_MS = 240

/** "sgym_recent_sessions" -> "Recent sessions" */
export function toolTitle(name: string) {
  if (name === "ask_question") return "Question"
  if (name === "sgym_connect") return "Connect to SGym"
  const words = name.replace(/^sgym_/, "").replace(/_/g, " ")
  return words.charAt(0).toUpperCase() + words.slice(1)
}

function formatMs(ms: number) {
  if (ms < 1000) return `${Math.round(ms)}ms`
  if (ms < 60_000) return `${(ms / 1000).toFixed(1)}s`
  return `${Math.floor(ms / 60_000)}m ${((ms % 60_000) / 1000).toFixed(0)}s`
}

/* ---------- The step log ---------- */

type Entry =
  | {
      kind: "think" | "write"
      start: number
      /** Missing while the step is still going. */
      end?: number
    }
  | { kind: "tool"; tool: ToolStep }

/**
 * Rebuilds the run from the page's own timestamps: thinking until the first
 * tool, the tool calls, thinking again between rounds of tools, then writing.
 * Replies saved before the timestamps existed only list their tools.
 */
function buildLog(message: ChatMessage, working: boolean): Entry[] {
  const log: Entry[] = []
  let cursor = message.startedAt
  for (const tool of message.tools ?? []) {
    if (
      cursor !== undefined &&
      tool.startedAt !== undefined &&
      tool.startedAt - cursor > MIN_THINK_MS
    ) {
      log.push({ kind: "think", start: cursor, end: tool.startedAt })
    }
    log.push({ kind: "tool", tool })
    cursor = tool.endedAt ?? (tool.status === "running" ? undefined : cursor)
  }
  if (cursor === undefined) return log

  const finishedAt =
    message.startedAt !== undefined && message.timing?.totalMs !== undefined
      ? message.startedAt + message.timing.totalMs
      : undefined
  if (message.textAt !== undefined) {
    const start = Math.max(message.textAt, cursor)
    if (start - cursor > MIN_THINK_MS) {
      log.push({ kind: "think", start: cursor, end: start })
    }
    log.push({
      kind: "write",
      start,
      end: working ? undefined : (finishedAt ?? start),
    })
  } else if (working) {
    log.push({ kind: "think", start: cursor })
  }
  return log
}

function entryMs(entry: Entry, now: number) {
  if (entry.kind !== "tool") return (entry.end ?? now) - entry.start
  const { tool } = entry
  if (tool.ms !== undefined) return tool.ms
  if (tool.startedAt === undefined) return undefined
  return (tool.endedAt ?? now) - tool.startedAt
}

function isLive(entry: Entry) {
  return entry.kind === "tool"
    ? entry.tool.status === "running"
    : entry.end === undefined
}

/** Re-renders every 100ms while `active`, for live timers. */
function useNow(active: boolean) {
  const [now, setNow] = React.useState(() => Date.now())
  React.useEffect(() => {
    if (!active) return
    const t = setInterval(() => setNow(Date.now()), 100)
    return () => clearInterval(t)
  }, [active])
  return now
}

/* ---------- Icons ---------- */

/** A gear outline with `teeth` teeth, centred on (cx, cy), as one path. */
function gearPath(cx: number, cy: number, teeth: number, outer: number) {
  const inner = outer * 0.74
  const step = (Math.PI * 2) / teeth
  const at = (r: number, a: number) =>
    `${(cx + r * Math.cos(a)).toFixed(2)} ${(cy + r * Math.sin(a)).toFixed(2)}`
  const points: string[] = []
  for (let i = 0; i < teeth; i++) {
    const a = i * step
    points.push(
      at(inner, a),
      at(outer, a + step * 0.12),
      at(outer, a + step * 0.42),
      at(inner, a + step * 0.54)
    )
  }
  const hole = outer * 0.32
  return (
    `M${points.join("L")}Z` +
    `M${cx + hole} ${cy}a${hole} ${hole} 0 1 0 ${-hole * 2} 0a${hole} ${hole} 0 1 0 ${hole * 2} 0Z`
  )
}

const BIG_GEAR = gearPath(9.5, 9.5, 8, 7.5)
const SMALL_GEAR = gearPath(17.5, 17.5, 6, 5)

/** Two meshed gears turning against each other while a tool runs. */
function Gears({ spinning = true }: { spinning?: boolean }) {
  const turn = (ms: number, reverse?: boolean): React.CSSProperties => ({
    transformBox: "fill-box",
    transformOrigin: "center",
    animation: spinning
      ? `spin ${ms}ms linear infinite${reverse ? " reverse" : ""}`
      : undefined,
  })
  return (
    <svg
      viewBox="0 0 24 24"
      aria-hidden
      className="size-4 shrink-0 text-muted-foreground"
      fill="currentColor"
      fillRule="evenodd"
    >
      <path d={BIG_GEAR} style={turn(2400)} />
      {/* 6 teeth against 8: the small gear turns 8/6 as fast. */}
      <path d={SMALL_GEAR} opacity={0.7} style={turn(1800, true)} />
    </svg>
  )
}

function WritingPen() {
  return (
    <span
      aria-hidden
      className="relative flex size-4 shrink-0 items-center justify-center text-muted-foreground"
    >
      <svg viewBox="0 0 24 24" className="absolute size-3.5" fill="none">
        <path
          d="M4.5 20.25h15.75"
          stroke="currentColor"
          strokeWidth="1.5"
          strokeLinecap="round"
        />
      </svg>
      <PencilIcon
        className="size-3.5"
        style={{ animation: "pen-write 900ms ease-in-out infinite" }}
      />
    </span>
  )
}

function Sparkle({ className }: { className?: string }) {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="currentColor"
      aria-hidden="true"
      className={className}
    >
      <path d="M12 2l2.4 7.2L22 12l-7.6 2.8L12 22l-2.4-7.2L2 12l7.6-2.8z" />
    </svg>
  )
}

const SHIMMER: React.CSSProperties = {
  backgroundImage:
    "linear-gradient(90deg, var(--muted-foreground) 35%, var(--foreground) 50%, var(--muted-foreground) 65%)",
  backgroundSize: "200% 100%",
  animation: "shimmer-text 1.4s linear infinite",
}

/* ---------- Crossfade ---------- */

/**
 * Shows `children` and, when `swapKey` changes, lets the previous content lift
 * away while the new one blurs in on top of it, in the same spot.
 */
function Swap({
  swapKey,
  children,
}: {
  swapKey: string
  children: React.ReactNode
}) {
  const [leaving, setLeaving] = React.useState<{
    key: string
    node: React.ReactNode
  } | null>(null)
  const last = React.useRef({ key: swapKey, node: children })
  const [mountKey] = React.useState(swapKey)

  React.useLayoutEffect(() => {
    if (last.current.key === swapKey) return
    setLeaving(last.current)
    const t = setTimeout(() => setLeaving(null), SWAP_MS)
    return () => clearTimeout(t)
  }, [swapKey])
  // Remember what is showing now, so the next swap can fade it out.
  React.useLayoutEffect(() => {
    last.current = { key: swapKey, node: children }
  })

  return (
    <span className="grid min-w-0 items-center">
      {leaving && (
        <span
          key={`out-${leaving.key}`}
          aria-hidden
          className="pointer-events-none flex min-w-0 items-center gap-2 [grid-area:1/1]"
          style={{ animation: `step-out ${SWAP_MS}ms ${EASE} forwards` }}
        >
          {leaving.node}
        </span>
      )}
      <span
        key={swapKey}
        className="flex min-w-0 items-center gap-2 [grid-area:1/1]"
        style={
          swapKey === mountKey
            ? undefined
            : { animation: `step-in ${SWAP_MS + 60}ms ${EASE} both` }
        }
      >
        {children}
      </span>
    </span>
  )
}

/* ---------- The trace ---------- */

/**
 * One fixed-height row at the top of a reply. While the reply streams it shows
 * the current step (thinking, a tool call, writing) and swaps in place as the
 * step changes, so nothing below it moves. Clicking it opens the full log.
 */
export function ToolTrace({
  message,
  working,
}: {
  message: ChatMessage
  /** True while this reply is still streaming. */
  working: boolean
}) {
  const [open, setOpen] = React.useState(false)
  const tools = message.tools ?? []
  const visible = working || tools.length > 0
  // Keep the last phase mounted while a plain answer's trace collapses.
  const retainPhase = tools.length === 0
  const log = buildLog(message, working || retainPhase).filter(
    (entry) => working || retainPhase || entry.kind === "tool"
  )
  const failed = tools.filter((t) => t.status === "error").length
  const now = useNow(working && open)
  const current = working || retainPhase ? log[log.length - 1] : undefined
  const currentIndex = log.length - 1

  let key = "done"
  let content: React.ReactNode
  if (current?.kind === "tool") {
    key = `tool-${current.tool.id}`
    content = (
      <>
        <Gears spinning={current.tool.status === "running"} />
        <span
          className="shrink-0 bg-clip-text text-[13px] font-medium whitespace-nowrap text-transparent"
          style={SHIMMER}
        >
          {toolTitle(current.tool.name)}
        </span>
        {current.tool.detail && (
          <span className="min-w-0 truncate text-[13px] text-muted-foreground/80">
            {current.tool.detail}
          </span>
        )}
      </>
    )
  } else if (current) {
    const thinking = current.kind === "think"
    key = `${current.kind}-${currentIndex}`
    content = (
      <>
        {thinking ? (
          <span className="flex size-4 shrink-0 items-center justify-center">
            <LoaderGrid />
          </span>
        ) : (
          <WritingPen />
        )}
        <span
          className="bg-clip-text text-[13px] font-medium whitespace-nowrap text-transparent"
          style={SHIMMER}
        >
          {thinking ? "Thinking" : "Writing"}
        </span>
      </>
    )
  } else if (working) {
    // Waiting on a tool result that hasn't been reported yet.
    key = "wait"
    content = (
      <>
        <span className="flex size-4 shrink-0 items-center justify-center">
          <LoaderGrid />
        </span>
        <span
          className="bg-clip-text text-[13px] font-medium text-transparent"
          style={SHIMMER}
        >
          Working
        </span>
      </>
    )
  } else {
    const label =
      `Used ${tools.length} ${tools.length === 1 ? "tool" : "tools"}` +
      (failed ? `, ${failed} failed` : "")
    content = (
      <>
        <Sparkle className="shrink-0 text-muted-foreground/60" />
        <span className="text-[13px] font-medium whitespace-nowrap text-muted-foreground">
          {label}
        </span>
      </>
    )
  }

  return (
    <div
      className="tool-trace grid w-full max-w-md transition-[grid-template-rows,opacity] duration-240 motion-reduce:transition-none"
      style={{
        gridTemplateRows: visible ? "1fr" : "0fr",
        opacity: visible ? 1 : 0,
        transitionTimingFunction: EASE,
      }}
      aria-hidden={!visible}
      inert={!visible}
    >
      <div className="min-h-0 overflow-hidden">
        <div className="flex flex-col">
          <button
            type="button"
            aria-expanded={open}
            disabled={log.length === 0}
            onClick={() => setOpen(!open)}
            className="group/trace flex h-7 w-fit max-w-full min-w-0 items-center gap-2 rounded-md px-1.5 transition-colors duration-100 outline-none focus-visible:ring-3 focus-visible:ring-ring/50 enabled:hover:bg-muted"
          >
            <span role="status" aria-live="polite" className="contents">
              <Swap swapKey={key}>{content}</Swap>
            </span>
            {log.length > 0 && (
              <ChevronDownIcon
                className="size-3.5 shrink-0 text-muted-foreground/60 opacity-0 transition-[opacity,transform] duration-150 group-hover/trace:opacity-100 group-focus-visible/trace:opacity-100 motion-reduce:transition-none"
                style={{ transform: open ? "rotate(180deg)" : "none" }}
              />
            )}
          </button>

          <div
            className="grid transition-[grid-template-rows,opacity] duration-400"
            style={{
              gridTemplateRows: open ? "1fr" : "0fr",
              opacity: open ? 1 : 0,
              transitionTimingFunction: EASE,
            }}
            inert={!open}
          >
            <div className="overflow-hidden">
              <div className="mt-1 ml-2 border-l border-border/80 pb-1 pl-5">
                <ol className="flex flex-col gap-1">
                  {log.map((entry, i) => (
                    <li
                      key={
                        entry.kind === "tool"
                          ? entry.tool.id
                          : `${entry.kind}-${i}`
                      }
                      className="relative"
                      style={{ animation: `fade-up 320ms ${EASE} both` }}
                    >
                      {entry.kind === "tool" ? (
                        <ToolRow tool={entry.tool} ms={entryMs(entry, now)} />
                      ) : (
                        <PhaseRow entry={entry} ms={entryMs(entry, now)} />
                      )}
                    </li>
                  ))}
                </ol>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  )
}

const ROW =
  "flex h-7 w-full min-w-0 items-center gap-2 rounded-md px-1.5 text-left"

/** The right-hand side of a log row: an optional note, then the time in a
 * fixed column so times line up down the log. */
function Meta({
  note,
  ms,
  failed,
}: {
  note?: string
  ms?: number
  failed?: boolean
}) {
  return (
    <span className="ml-auto flex shrink-0 items-center gap-3 pl-3">
      {note && (
        <span
          className={cn(
            "text-[11.5px]",
            failed ? "text-destructive/80" : "text-muted-foreground/70"
          )}
        >
          {note}
        </span>
      )}
      <span className="w-10 text-right font-mono text-[11px] text-muted-foreground/60 tabular-nums">
        {ms === undefined ? "" : formatMs(ms)}
      </span>
    </span>
  )
}

/** A thinking or writing step in the log. */
function PhaseRow({ entry, ms }: { entry: Entry; ms?: number }) {
  const live = isLive(entry)
  const think = entry.kind === "think"
  const label = think
    ? live
      ? "Thinking"
      : "Thought"
    : live
      ? "Writing"
      : "Wrote the reply"
  const Icon = think ? BrainIcon : PenLineIcon
  return (
    <div className={ROW}>
      <span className="flex size-4 shrink-0 items-center justify-center">
        {live && think ? (
          <LoaderGrid />
        ) : (
          <Icon className="size-3.5 text-muted-foreground/60" />
        )}
      </span>
      <span
        className={cn(
          "text-[12.5px]",
          live ? "bg-clip-text text-transparent" : "text-muted-foreground"
        )}
        style={live ? SHIMMER : undefined}
      >
        {label}
      </span>
      <Meta ms={ms} />
    </div>
  )
}

function Block({ label, children }: { label: string; children: string }) {
  return (
    <div className="flex flex-col gap-1">
      <span className="text-[11px] font-medium text-muted-foreground">
        {label}
      </span>
      <pre className="max-h-48 overflow-auto rounded-md bg-foreground/[0.03] px-2 py-1.5 font-mono text-[11px] leading-relaxed break-all whitespace-pre-wrap text-muted-foreground ring-1 ring-foreground/[0.06]">
        {children}
      </pre>
    </div>
  )
}

/** Picks a stable visual identity for each tool family. */
function ToolIcon({ name }: { name: string }) {
  const Icon =
    name === "ask_question"
      ? MessageSquareIcon
      : /bodymap|muscle/.test(name)
        ? BodySilhouetteIcon
        : /progress|comparison|show_chart/.test(name)
          ? ChartNoAxesCombinedIcon
          : /exercise/.test(name)
            ? DeadliftIcon
            : /training_load/.test(name)
              ? ActivityIcon
              : /weekly_focus|recommendation/.test(name)
                ? TargetIcon
                : /session|calendar|plan_workout/.test(name)
                  ? CalendarIcon
                  : /connect/.test(name)
                    ? PlugIcon
                    : WrenchIcon
  return <Icon className="size-4 text-muted-foreground/70" />
}

/** One tool call: status, name, argument chip, result count and time. Expands
 * to show the request and the response. */
function ToolRow({ tool, ms }: { tool: ToolStep; ms?: number }) {
  const [open, setOpen] = React.useState(false)
  const hasBody = Boolean(tool.input || tool.output || tool.error)
  const failed = tool.status === "error"
  const input = tool.input && tool.input !== "{}" ? tool.input : undefined

  return (
    <div>
      <button
        type="button"
        aria-expanded={open}
        disabled={!hasBody}
        onClick={() => setOpen(!open)}
        className={cn(
          ROW,
          "group/row transition-colors duration-100 outline-none focus-visible:ring-3 focus-visible:ring-ring/50 enabled:hover:bg-foreground/[0.04]"
        )}
      >
        <span className="relative flex size-4 shrink-0 items-center justify-center">
          {tool.status === "running" ? (
            <Gears />
          ) : (
            <>
              <span
                className={cn(
                  "flex transition-opacity duration-100",
                  hasBody &&
                    "group-hover/row:opacity-0 group-focus-visible/row:opacity-0",
                  open && "opacity-0"
                )}
              >
                {failed ? (
                  <CircleAlertIcon className="size-3.5 text-destructive/80" />
                ) : (
                  <ToolIcon name={tool.name} />
                )}
              </span>
              {hasBody && (
                <ChevronRightIcon
                  className={cn(
                    "absolute size-3 text-muted-foreground opacity-0 transition-[opacity,rotate] duration-150 group-hover/row:opacity-100 group-focus-visible/row:opacity-100",
                    open && "rotate-90 opacity-100"
                  )}
                />
              )}
            </>
          )}
        </span>
        <span className="shrink-0 text-[12.5px] text-foreground">
          {toolTitle(tool.name)}
        </span>
        {tool.detail && (
          <span className="min-w-0 truncate text-[12.5px] text-muted-foreground/80">
            {tool.detail}
          </span>
        )}
        <Meta note={failed ? "Failed" : tool.summary} ms={ms} failed={failed} />
      </button>
      {hasBody && (
        <div
          className="grid transition-[grid-template-rows,opacity] duration-300"
          style={{
            gridTemplateRows: open ? "1fr" : "0fr",
            opacity: open ? 1 : 0,
            transitionTimingFunction: EASE,
          }}
        >
          <div className="overflow-hidden">
            <div className="flex flex-col gap-2 pt-1 pr-1.5 pb-2 pl-8">
              {failed && tool.error && (
                <Block label="Error">{tool.error}</Block>
              )}
              {input && <Block label="Asked for">{input}</Block>}
              {tool.output && (
                <Block label={failed ? "Returned" : "Got back"}>
                  {tool.output}
                </Block>
              )}
              {!input && !tool.output && !failed && (
                <span className="text-[11.5px] text-muted-foreground">
                  No arguments
                </span>
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
