import * as React from "react"
import { CheckIcon, DumbbellIcon, RotateCcwIcon } from "@/components/icons"
import { cn } from "cn"

import { formatMs, TimingPanel, totalMs } from "@/components/timing-panel"
import { toolTitle } from "@/components/tool-trace"
import { replyText } from "@/lib/reply-layout"
import type { ChatMessage } from "@/lib/chat"
import type { ChatModelOption } from "@/lib/models"

const EASE = "cubic-bezier(0.23,1,0.32,1)"

function ReplyCopyIcon() {
  return (
    <svg viewBox="0 0 15 15" fill="currentColor" aria-hidden="true">
      <path
        className="reply-copy-front"
        d="M2.34375 4.6875H9.84375C10.1026 4.6875 10.3125 4.89737 10.3125 5.15625V12.65625C10.3125 12.9151 10.1026 13.125 9.84375 13.125H2.34375C2.08487 13.125 1.875 12.9151 1.875 12.65625V5.15625C1.875 4.89737 2.08487 4.6875 2.34375 4.6875Z"
      />
      <path
        className="reply-copy-back"
        d="M5.15625 1.875H12.65625C12.9151 1.875 13.125 2.08487 13.125 2.34375V9.84375C13.125 10.1026 12.9151 10.3125 12.65625 10.3125H5.3125V9.375H12.1875V2.8125H5.625V8.6875H4.6875V2.34375C4.6875 2.08487 4.89737 1.875 5.15625 1.875Z"
      />
    </svg>
  )
}

function ReplyClockIcon() {
  const maskId = React.useId()
  return (
    <svg viewBox="0 0 15 15" className="size-[15px]" aria-hidden="true">
      <defs>
        <mask
          id={maskId}
          maskUnits="userSpaceOnUse"
          x="0"
          y="0"
          width="15"
          height="15"
        >
          <rect width="15" height="15" fill="white" />
          <path
            className="reply-clock-minute"
            d="M7.5 3.75V7.5"
            fill="none"
            stroke="black"
            strokeWidth="0.9375"
            strokeLinecap="round"
          />
          <path
            className="reply-clock-hour"
            d="M7.5 7.5H10.625"
            fill="none"
            stroke="black"
            strokeWidth="0.9375"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </mask>
      </defs>
      <circle
        cx="7.5"
        cy="7.5"
        r="6.5625"
        fill="currentColor"
        mask={`url(#${maskId})`}
      />
    </svg>
  )
}

function ActionButton({
  label,
  pressed,
  onClick,
  children,
}: {
  label: string
  pressed?: boolean
  onClick: () => void
  children: React.ReactNode
}) {
  return (
    <button
      type="button"
      aria-label={label}
      aria-pressed={pressed}
      title={label}
      onClick={onClick}
      className={cn(
        "reply-action flex size-6 items-center justify-center rounded-md text-muted-foreground/70 transition-colors duration-100 outline-none hover:bg-muted hover:text-muted-foreground focus-visible:ring-3 focus-visible:ring-ring/50 [&_svg]:size-[15px]",
        pressed && "text-foreground hover:text-foreground"
      )}
    >
      {children}
    </button>
  )
}

/** Copies text to the clipboard and shows a check for a moment. */
export function CopyButton({ text }: { text: string }) {
  const [copied, setCopied] = React.useState(false)

  async function copy() {
    try {
      await navigator.clipboard.writeText(text)
      setCopied(true)
      setTimeout(() => setCopied(false), 1500)
    } catch {
      // Clipboard blocked; nothing to do.
    }
  }

  return (
    <ActionButton label={copied ? "Copied" : "Copy"} onClick={copy}>
      {copied ? <CheckIcon /> : <ReplyCopyIcon />}
    </ActionButton>
  )
}

/**
 * Shown under a finished reply: copy / retry actions, the SGym
 * tools the answer was based on, and suggested follow-up questions.
 */
export function ReplyFooter({
  message,
  canRetry,
  latest,
  models,
  onRetry,
  onFollowUp,
}: {
  message: ChatMessage
  canRetry: boolean
  /** Only the newest reply keeps its follow-ups; older ones fade away. */
  latest: boolean
  models?: readonly ChatModelOption[]
  onRetry: () => void
  onFollowUp: (text: string) => void
}) {
  const [sourcesOpen, setSourcesOpen] = React.useState(false)
  const [timingOpen, setTimingOpen] = React.useState(false)
  const timing = message.timing
  const duration = timing ? totalMs(timing) : 0
  const hasTiming = Boolean(timing && (timing.spans.length > 0 || duration > 0))

  // One source per distinct tool that succeeded.
  const sources = [
    ...new Set(
      (message.tools ?? [])
        .filter((t) => t.status === "done")
        .map((t) => t.name)
    ),
  ]

  return (
    <div style={{ animation: "fade-in 400ms ease-out both" }}>
      <div
        className={cn(
          "flex items-center gap-0.5 transition-opacity duration-150",
          !latest &&
            "opacity-0 group-hover/msg:opacity-100 focus-within:opacity-100"
        )}
      >
        <CopyButton text={replyText(message.content)} />
        {canRetry && (
          <ActionButton label="Retry" onClick={onRetry}>
            <RotateCcwIcon className="reply-retry-icon" />
          </ActionButton>
        )}
        {hasTiming && timing && (
          <button
            type="button"
            aria-expanded={timingOpen}
            aria-label="Timing breakdown"
            title="Where the time went"
            onClick={() => setTimingOpen(!timingOpen)}
            className={cn(
              "reply-action flex h-6 shrink-0 items-center gap-1 rounded-md px-1 text-muted-foreground/70 transition-colors duration-100 outline-none hover:bg-muted hover:text-muted-foreground focus-visible:ring-3 focus-visible:ring-ring/50",
              timingOpen && "text-foreground hover:text-foreground"
            )}
          >
            <ReplyClockIcon />
            <span className="font-mono text-[11px] tabular-nums">
              {formatMs(totalMs(timing))}
            </span>
            {timing.tokensPerSecond ? (
              <span className="font-mono text-[11px] text-muted-foreground/70 tabular-nums">
                · {Math.round(timing.tokensPerSecond)} tok/s
              </span>
            ) : null}
          </button>
        )}

        {sources.length > 0 && (
          <button
            type="button"
            aria-expanded={sourcesOpen}
            onClick={() => setSourcesOpen(!sourcesOpen)}
            className="ml-1.5 flex h-6 shrink-0 items-center gap-1.5 rounded-md px-1 text-left transition-colors duration-150 outline-none hover:bg-muted focus-visible:ring-3 focus-visible:ring-ring/50"
          >
            <span className="flex -space-x-1">
              {sources.slice(0, 3).map((name) => (
                <span
                  key={name}
                  className="flex size-3.5 items-center justify-center rounded-full bg-foreground text-background shadow-[0_0_0_1.5px_var(--background)]"
                >
                  <DumbbellIcon className="size-2" strokeWidth={2.5} />
                </span>
              ))}
            </span>
            <span className="text-xs text-muted-foreground">
              {sources.length} {sources.length === 1 ? "source" : "sources"}
            </span>
          </button>
        )}
      </div>

      <div
        className="grid transition-[grid-template-rows,opacity] duration-300"
        style={{
          gridTemplateRows: sourcesOpen ? "1fr" : "0fr",
          opacity: sourcesOpen ? 1 : 0,
          transitionTimingFunction: EASE,
        }}
      >
        {/* Padding inside the clip box keeps the panel's ring visible. */}
        <div className="-mx-1 overflow-hidden px-1 pb-1">
          <div className="mt-1.5 flex max-w-md flex-col rounded-lg bg-muted/60 p-1 ring-1 ring-foreground/5">
            {sources.map((name) => (
              <a
                key={name}
                href="https://sgym.fyi/app"
                target="_blank"
                rel="noreferrer"
                tabIndex={sourcesOpen ? 0 : -1}
                className="flex items-center gap-2 rounded-md px-1.5 py-1 text-xs text-muted-foreground transition-colors duration-150 hover:bg-muted hover:text-foreground"
              >
                <span className="flex size-4 items-center justify-center rounded-[4px] bg-foreground text-background">
                  <DumbbellIcon className="size-2.5" strokeWidth={2.5} />
                </span>
                <span>{toolTitle(name)}</span>
                <span className="ml-auto font-mono text-[10.5px] text-muted-foreground/70">
                  sgym.fyi
                </span>
              </a>
            ))}
          </div>
        </div>
      </div>

      {hasTiming && timing && (
        <div
          className="grid transition-[grid-template-rows,opacity] duration-300"
          style={{
            gridTemplateRows: timingOpen ? "1fr" : "0fr",
            opacity: timingOpen ? 1 : 0,
            transitionTimingFunction: EASE,
          }}
        >
          <div className="-mx-1 overflow-hidden px-1 pb-1">
            <div className="mt-1.5">
              <TimingPanel
                timing={timing}
                message={message}
                models={models}
                onClose={() => setTimingOpen(false)}
              />
            </div>
          </div>
        </div>
      )}

      {message.followUps && message.followUps.length > 0 && (
        <div
          className="grid max-w-md"
          inert={!latest}
          aria-hidden={!latest}
          style={{
            gridTemplateRows: latest ? "1fr" : "0fr",
            opacity: latest ? 1 : 0,
            transition: latest
              ? `grid-template-rows 300ms ${EASE}, opacity 300ms ${EASE}`
              : `opacity 160ms ease-out, grid-template-rows 280ms ${EASE} 60ms`,
          }}
        >
          <div className="min-h-0 overflow-hidden">
            <p className="pt-8 text-xs font-medium text-muted-foreground">
              Follow-ups
            </p>
            <div className="mt-1.5 flex flex-col">
              {message.followUps.map((text, i) => (
                <button
                  key={text}
                  type="button"
                  onClick={() => onFollowUp(text)}
                  className="followup-row group/followup flex w-full items-center gap-2 rounded-none border-b border-border px-2.5 py-2 text-left text-[13px] text-foreground transition-[background-color,border-radius,border-color] duration-150 outline-none last:border-b-0 hover:rounded-lg hover:bg-muted focus-visible:rounded-lg focus-visible:bg-muted focus-visible:ring-3 focus-visible:ring-ring/50 focus-visible:ring-inset motion-reduce:transition-none [&:has(+button:focus-visible)]:border-b-transparent [@media(hover:hover)]:[&:has(+button:hover)]:border-b-transparent"
                  style={{
                    animation: `fade-up 250ms ${EASE} ${i * 60}ms both`,
                    transitionTimingFunction: EASE,
                  }}
                >
                  <svg
                    viewBox="0 0 14 12"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth={1.25}
                    strokeLinecap="round"
                    strokeLinejoin="round"
                    aria-hidden="true"
                    className="followup-arrow h-3 w-3.5 shrink-0 text-muted-foreground/70"
                  >
                    {/* Drawn at full hover length; CSS dashes show the rest part. */}
                    <path
                      className="followup-arrow-tail"
                      d="M12.5 2C12.5 5.5 10.5 7.5 7 7.5H2"
                    />
                    <path
                      className="followup-arrow-head"
                      d="M7.5 5.5L5.5 7.5L7.5 9.5"
                    />
                  </svg>
                  {text}
                </button>
              ))}
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
