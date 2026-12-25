import * as React from "react"
import { ActivityIcon } from "@/components/icons"
import {
  AnimatedHeight,
  BigNumber,
  CardTitle,
  Chip,
  EASE,
  InsightCard,
  Morph,
} from "@/components/chart-kit"
import type { MuscleRecovery } from "@/lib/sse"

/* ───────────────────────── Muscle recovery ───────────────────────── */

function daysSince(date: string | null) {
  if (!date) return Infinity
  const start = (d: Date) => {
    const c = new Date(d)
    c.setHours(0, 0, 0, 0)
    return c.getTime()
  }
  return Math.max(
    0,
    Math.round((start(new Date()) - start(new Date(date))) / 86400000)
  )
}

/**
 * Three plain states instead of a heat scale, so each color means one thing:
 * - recovering: trained today or yesterday (under the usual ~48 h window)
 * - ready: 2–6 days of rest
 * - idle: a week or more without work (also ready, but worth a nudge)
 */
type Status = "recovering" | "ready" | "idle"

const STATUS: Record<Status, { title: string; color: string; hint: string }> = {
  recovering: {
    title: "Recovering",
    color: "var(--viz-4)",
    hint: "Trained in the last day",
  },
  ready: {
    title: "Ready",
    color: "var(--viz-good)",
    hint: "2–6 days of rest",
  },
  idle: {
    title: "Not trained this week",
    color: "var(--muted-foreground)",
    hint: "7+ days",
  },
}
const ORDER: Status[] = ["recovering", "ready", "idle"]

function statusFor(days: number): Status {
  if (days <= 1) return "recovering"
  if (days < 7) return "ready"
  return "idle"
}

function shortDays(days: number) {
  if (!Number.isFinite(days)) return "—"
  if (days === 0) return "today"
  return `${days}d`
}

function trainedLabel(days: number) {
  if (!Number.isFinite(days)) return "Not trained recently"
  if (days === 0) return "Trained today"
  if (days === 1) return "Trained yesterday"
  return `Trained ${days} days ago`
}

function formatSets(value: number) {
  return Number.isInteger(value) ? String(value) : value.toFixed(1)
}

/**
 * Every muscle sorted into recovering / ready / not trained this week, so
 * the card answers "what can I train today?" at a glance.
 */
export function MuscleRecoveryCard({ data }: { data: MuscleRecovery }) {
  const [selected, setSelected] = React.useState<string | null>(null)

  const muscles = React.useMemo(
    () =>
      data.muscles.map((m) => {
        const days = daysSince(m.lastTrainedAt)
        return { ...m, days, status: statusFor(days) }
      }),
    [data]
  )
  const buckets = React.useMemo(
    () =>
      ORDER.map((status) => ({
        status,
        list: muscles
          .filter((m) => m.status === status)
          // Most rested first; the freshest recovering muscle comes last.
          .sort((a, b) => b.days - a.days || b.weightedSets - a.weightedSets),
      })).filter((b) => b.list.length > 0),
    [muscles]
  )

  const recovering = muscles.filter((m) => m.status === "recovering")
  const readyCount = muscles.length - recovering.length
  const pick = muscles.find((m) => m.name === selected) ?? null

  const summary = recovering.length
    ? `Still recovering: ${recovering
        .sort((a, b) => a.days - b.days)
        .map((m) => m.name)
        .join(", ")}`
    : "Nothing is still recovering"

  return (
    <InsightCard label="Muscle recovery">
      <CardTitle
        icon={
          <ActivityIcon
            className="size-3.5"
            style={{ color: "var(--viz-1)" }}
          />
        }
        title="Muscle recovery"
        chip={<Chip>{`Last ${data.days} days`}</Chip>}
      />

      <div className="mt-3">
        <BigNumber
          value={readyCount}
          unit={`of ${muscles.length} ready to train`}
        />
      </div>
      <div className="mt-1.5 truncate text-[12px] text-muted-foreground">
        <Morph>{summary}</Morph>
      </div>

      {/* One bar split by state: the share of the body that's ready. */}
      <div
        className="mt-3 flex h-1.5 gap-0.5 overflow-hidden rounded-full"
        aria-hidden
      >
        {ORDER.map((status) => {
          const count = muscles.filter((m) => m.status === status).length
          if (!count) return null
          return (
            <span
              key={status}
              className="h-full rounded-full"
              style={{
                flexGrow: count,
                background: STATUS[status].color,
                opacity: status === "idle" ? 0.45 : 1,
                transition: `flex-grow 400ms ${EASE}`,
              }}
            />
          )
        })}
      </div>

      <div className="mt-3.5 space-y-3">
        {buckets.map(({ status, list }, bi) => {
          const meta = STATUS[status]
          return (
            <div key={status}>
              <div className="mb-1.5 flex items-baseline gap-1.5 text-[11px]">
                <span
                  className="size-1.5 shrink-0 translate-y-[-1px] self-center rounded-full"
                  style={{ background: meta.color }}
                />
                <span className="font-medium text-foreground">
                  {meta.title}
                </span>
                <span className="text-muted-foreground tabular-nums">
                  {list.length}
                </span>
                <span className="ml-auto text-[10.5px] text-muted-foreground">
                  {meta.hint}
                </span>
              </div>
              <div className="flex flex-wrap gap-1">
                {list.map((m, i) => {
                  const on = selected === m.name
                  const tint =
                    status === "idle"
                      ? "var(--muted)"
                      : `color-mix(in oklab, ${meta.color} 16%, var(--card))`
                  return (
                    <button
                      key={m.name}
                      type="button"
                      aria-pressed={on}
                      aria-label={`${m.name}: ${meta.title.toLowerCase()}, ${trainedLabel(m.days).toLowerCase()}, ${formatSets(m.weightedSets)} weighted sets`}
                      onClick={() => setSelected(on ? null : m.name)}
                      className="inline-flex items-baseline gap-1.5 rounded-md px-2 py-[3px] text-[11.5px] font-medium text-foreground outline-none focus-visible:ring-2 focus-visible:ring-ring active:scale-[0.97]"
                      style={{
                        background: tint,
                        opacity: selected && !on ? 0.5 : 1,
                        boxShadow: on
                          ? `inset 0 0 0 1.5px ${meta.color}`
                          : undefined,
                        transition: `opacity 160ms, box-shadow 160ms, scale 160ms`,
                        animation: `fade-up 320ms ${EASE} ${bi * 60 + i * 20}ms backwards`,
                      }}
                    >
                      {m.name}
                      <span className="text-[10.5px] font-normal text-muted-foreground tabular-nums">
                        {shortDays(m.days)}
                      </span>
                    </button>
                  )
                })}
              </div>
            </div>
          )
        })}
      </div>

      <AnimatedHeight animationKey={pick?.name ?? "none"}>
        {pick ? (
          // Padding, not margin: a margin would escape the measured box.
          <div className="pt-3">
            <div
              key={pick.name}
              className="rounded-lg bg-muted/60 px-2.5 py-2 text-[12px]"
              style={{ animation: `fade-up 240ms ${EASE} both` }}
            >
              <div className="flex items-baseline justify-between gap-2">
                <span className="font-medium">{pick.name}</span>
                <span className="text-muted-foreground tabular-nums">
                  {`${formatSets(pick.weightedSets)} sets in ${data.days} days`}
                </span>
              </div>
              <div className="mt-0.5 text-muted-foreground">
                {trainedLabel(pick.days)}
                {pick.exercises.length
                  ? ` · ${pick.exercises.map((e) => `${e.name} ${formatSets(e.weightedSets)}`).join(", ")}`
                  : ""}
              </div>
            </div>
          </div>
        ) : null}
      </AnimatedHeight>

      <div className="mt-3 border-t border-border/60 pt-2.5 text-[10.5px] text-muted-foreground">
        {pick
          ? "Tap again to close"
          : "Days since each muscle was last trained · tap one for details"}
      </div>
    </InsightCard>
  )
}
