import * as React from "react"
import {
  CalendarXIcon,
  ChevronLeftIcon,
  ChevronRightIcon,
  DumbbellIcon,
  TrendingDownIcon,
  TrendingUpIcon,
} from "lucide-react"
import {
  Bar,
  BarChart,
  Cell,
  Line,
  LineChart,
  ReferenceLine,
  XAxis,
  YAxis,
} from "recharts"

import {
  ChartContainer,
  ChartTooltip,
  ChartTooltipContent,
  type ChartConfig,
} from "@/components/ui/chart"
import type {
  AllocationInsight,
  AnomalyInsight,
  CompareInsight,
  Insight,
} from "@/lib/insights"
import { cn } from "@/lib/utils"

/* ─────────────────────────────────────────────────────────
 * INSIGHT CARDS
 * Small charts the assistant puts in a reply, built from SGym data.
 * Several in one reply page through an "Insights N ‹ ›" header.
 * ───────────────────────────────────────────────────────── */

const EASE = "cubic-bezier(0.16, 1, 0.3, 1)"
const SPRING = "cubic-bezier(0.34,1.56,0.64,1)"

/** Line colors for compared lifts, from the theme. */
const SERIES_COLORS = ["var(--primary)", "var(--chart-2)", "var(--chart-4)"]

/** Shades of the text color, strongest first, for muscle-group segments. */
const SHADES = [100, 68, 46, 30, 18].map(
  (p) => `color-mix(in oklch, var(--foreground) ${p}%, transparent)`
)

const lb = (v: number) => `${Math.round(v).toLocaleString()} lb`
const signed = (v: number, unit = "") =>
  `${v > 0 ? "+" : v < 0 ? "−" : ""}${Math.abs(v).toLocaleString(undefined, { maximumFractionDigits: 1 })}${unit}`
const day = (iso: string | number) =>
  new Date(iso).toLocaleDateString(undefined, {
    month: "short",
    day: "numeric",
  })
const weekLabel = (start: string) => {
  const end = Date.parse(start) + 6 * 24 * 60 * 60 * 1000
  return `${day(start)} – ${day(end)}`
}

/* inline @entity mention */
function Entity({ name, color }: { name: string; color: string }) {
  return (
    <span className="inline-flex items-baseline gap-1 font-medium text-foreground">
      <span
        className="inline-block size-2 self-center rounded-full"
        style={{ background: color }}
      />
      @{name}
    </span>
  )
}

function Mono({
  children,
  tone,
}: {
  children: React.ReactNode
  tone: "up" | "down"
}) {
  return (
    <code
      className={cn(
        "font-mono text-[11.5px] tabular-nums",
        tone === "down" ? "text-destructive" : "text-foreground"
      )}
    >
      {children}
    </code>
  )
}

/** Small segmented toggle used in a card's chart header. */
function Toggle<T extends string>({
  value,
  options,
  onChange,
}: {
  value: T
  options: { value: T; label: string }[]
  onChange: (value: T) => void
}) {
  return (
    <span className="flex rounded-full bg-muted p-0.5">
      {options.map((o) => (
        <button
          key={o.value}
          type="button"
          aria-pressed={value === o.value}
          onClick={() => onChange(o.value)}
          className={cn(
            "rounded-full px-2 py-0.5 text-[10.5px] font-medium transition-[background-color,color,box-shadow,scale] duration-150 active:scale-[0.96]",
            value === o.value
              ? "bg-background text-foreground shadow-xs"
              : "text-muted-foreground hover:text-foreground"
          )}
        >
          {o.label}
        </button>
      ))}
    </span>
  )
}

function Shell({ children }: { children: React.ReactNode }) {
  return (
    <div className="rounded-xl bg-card p-3 text-card-foreground ring-1 ring-foreground/10">
      {children}
    </div>
  )
}

function Inset({
  label,
  right,
  children,
}: {
  label: React.ReactNode
  right: React.ReactNode
  children: React.ReactNode
}) {
  return (
    <div className="mt-2 overflow-hidden rounded-lg bg-muted/40 ring-1 ring-foreground/5">
      <div className="flex items-center justify-between gap-2 border-b px-2.5 py-1.5">
        <span className="truncate text-[11px] text-muted-foreground tabular-nums">
          {label}
        </span>
        {right}
      </div>
      {children}
    </div>
  )
}

/* 1 — lift comparison: legend + big deltas + e1RM lines */
function CompareCard({ insight }: { insight: CompareInsight }) {
  const [unit, setUnit] = React.useState<"pct" | "lb">("pct")
  const { series } = insight

  const config = Object.fromEntries(
    series.map((s, i) => [
      `s${i}`,
      { label: s.exercise, color: SERIES_COLORS[i] },
    ])
  ) satisfies ChartConfig

  // One row per session date; a lift missing that day is left blank and the
  // line joins across it.
  const rows = React.useMemo(() => {
    const byTime = new Map<number, Record<string, number>>()
    series.forEach((s, i) => {
      const base = s.points[0]?.e1rm || 1
      for (const p of s.points) {
        const t = Date.parse(p.date)
        const row = byTime.get(t) ?? { t }
        row[`s${i}`] =
          unit === "pct"
            ? Math.round(((p.e1rm - base) / base) * 1000) / 10
            : p.e1rm
        byTime.set(t, row)
      }
    })
    return [...byTime.values()].sort((a, b) => a.t - b.t)
  }, [series, unit])

  const first = rows[0]?.t
  const last = rows.at(-1)?.t

  return (
    <Shell>
      <div className="flex gap-4">
        {series.map((s, i) => (
          <div key={s.exercise} className="min-w-0 flex-1">
            <span className="flex items-center gap-1.5 text-[11.5px] text-muted-foreground">
              <span
                className="size-2 shrink-0 rounded-full"
                style={{ background: SERIES_COLORS[i] }}
              />
              <span className="truncate">{s.exercise}</span>
            </span>
            <span
              className={cn(
                "block text-[17px] font-semibold tracking-[-0.01em] tabular-nums",
                s.changePct < 0 && "text-destructive"
              )}
            >
              {signed(s.changePct, "%")}
            </span>
            <Mono tone={s.changeLb < 0 ? "down" : "up"}>
              {signed(s.changeLb, " lb")} e1RM
            </Mono>
          </div>
        ))}
      </div>
      <Inset
        label={`Estimated 1RM · last ${insight.days} days`}
        right={
          <Toggle
            value={unit}
            onChange={setUnit}
            options={[
              { value: "pct", label: "%" },
              { value: "lb", label: "lb" },
            ]}
          />
        }
      >
        <ChartContainer config={config} className="aspect-auto h-[150px] w-full">
          <LineChart data={rows} margin={{ top: 16, right: 10, bottom: 8, left: 10 }}>
            <XAxis
              dataKey="t"
              type="number"
              scale="time"
              domain={["dataMin", "dataMax"]}
              hide
            />
            <YAxis hide domain={["auto", "auto"]} />
            {unit === "pct" && (
              <ReferenceLine
                y={0}
                stroke="var(--border)"
                strokeDasharray="3 3"
              />
            )}
            <ChartTooltip
              cursor={{ stroke: "var(--border)" }}
              content={
                <ChartTooltipContent
                  labelFormatter={(_, payload) =>
                    day(Number(payload[0]?.payload?.t))
                  }
                  formatter={(v) =>
                    unit === "pct" ? signed(Number(v), "%") : lb(Number(v))
                  }
                />
              }
            />
            {series.map((s, i) => (
              <Line
                key={s.exercise}
                dataKey={`s${i}`}
                name={`s${i}`}
                type="monotone"
                stroke={`var(--color-s${i})`}
                strokeWidth={2.25}
                dot={false}
                activeDot={{ r: 3.5, strokeWidth: 0 }}
                connectNulls
                animationDuration={900}
                animationEasing="ease-out"
              />
            ))}
          </LineChart>
        </ChartContainer>
        {first !== undefined && last !== undefined && (
          <div className="flex justify-between px-2.5 pb-1.5 text-[10.5px] text-muted-foreground tabular-nums">
            <span>{day(first)}</span>
            <span>{day(last)}</span>
          </div>
        )}
      </Inset>
    </Shell>
  )
}

const ANOMALY_TITLE: Record<AnomalyInsight["direction"], string> = {
  spike: "Training spike",
  drop: "Training dip",
  missed: "Missed week",
}

/* 2 — anomaly: weekly bars, the odd week highlighted, average line */
function AnomalyCard({ insight }: { insight: AnomalyInsight }) {
  const [metric, setMetric] = React.useState(insight.metric)
  const [hover, setHover] = React.useState<number | null>(null)
  const { weeks, flagged, direction, average } = insight
  const flaggedWeek = weeks[flagged]
  const down = direction !== "spike"
  const accent = down ? "var(--destructive)" : "var(--primary)"
  const format = (v: number) =>
    metric === "volumeLb" ? lb(v) : `${Math.round(v)} sets`

  const avg = average[metric]
  const value = flaggedWeek[metric]
  const delta = avg > 0 ? Math.round(((value - avg) / avg) * 100) : 0
  const Icon =
    direction === "missed"
      ? CalendarXIcon
      : down
        ? TrendingDownIcon
        : TrendingUpIcon

  const rows = weeks.map((w, i) => ({ i, value: w[metric], start: w.start }))
  const shown = hover !== null ? weeks[hover] : null

  return (
    <Shell>
      <div className="flex items-center justify-between">
        <span className="flex items-center gap-1.5 text-[12px] font-medium">
          <Icon className="size-3.5" style={{ color: accent }} />
          {ANOMALY_TITLE[direction]}
        </span>
        <span className="rounded-full bg-muted px-2 py-0.5 text-[10.5px] font-medium text-muted-foreground">
          {weeks.length} weeks
        </span>
      </div>
      <Inset
        label={
          shown
            ? `${weekLabel(shown.start)} · ${format(shown[metric])} · ${shown.sessions} sessions`
            : `${format(avg)} weekly average`
        }
        right={
          <Toggle
            value={metric}
            onChange={setMetric}
            options={[
              { value: "volumeLb", label: "Volume" },
              { value: "sets", label: "Sets" },
            ]}
          />
        }
      >
        <ChartContainer
          config={{ value: { label: metric === "volumeLb" ? "Volume" : "Sets" } }}
          className="aspect-auto h-[150px] w-full"
        >
          <BarChart
            data={rows}
            margin={{ top: 16, right: 10, bottom: 8, left: 10 }}
            onMouseMove={(state) =>
              setHover(
                state.activeTooltipIndex == null
                  ? null
                  : Number(state.activeTooltipIndex)
              )
            }
            onMouseLeave={() => setHover(null)}
          >
            <XAxis dataKey="i" hide />
            <YAxis hide domain={[0, "auto"]} />
            <ChartTooltip cursor={false} content={() => null} />
            <ReferenceLine
              y={avg}
              stroke="var(--muted-foreground)"
              strokeDasharray="3 3"
            />
            <Bar
              dataKey="value"
              radius={4}
              minPointSize={3}
              animationDuration={700}
              animationEasing="ease-out"
            >
              {rows.map((r) => (
                <Cell
                  key={r.i}
                  fill={
                    r.i === flagged
                      ? accent
                      : "color-mix(in oklch, var(--foreground) 18%, transparent)"
                  }
                  fillOpacity={hover === null || hover === r.i ? 1 : 0.6}
                />
              ))}
            </Bar>
          </BarChart>
        </ChartContainer>
        <div className="flex justify-between px-2.5 pb-1.5 text-[10.5px] text-muted-foreground tabular-nums">
          <span>{day(weeks[0].start)}</span>
          <span>Today</span>
        </div>
      </Inset>
      <div className="mt-1.5 flex flex-wrap items-baseline gap-x-2">
        <span className="text-[17px] font-semibold tracking-[-0.01em] tabular-nums">
          {format(value)}
        </span>
        {avg > 0 && (
          <Mono tone={delta < 0 ? "down" : "up"}>{signed(delta, "%")}</Mono>
        )}
        <span className="text-[11px] text-muted-foreground">
          {weekLabel(flaggedWeek.start)} vs average
        </span>
      </div>
    </Shell>
  )
}

/* 3 — allocation: hero number + segmented bar + legend + detail */
function AllocationCard({ insight }: { insight: AllocationInsight }) {
  const { groups, days } = insight
  const [selected, setSelected] = React.useState(groups[0].name)
  const active = groups.find((g) => g.name === selected) ?? groups[0]
  const activeIndex = groups.indexOf(active)
  const perWeek = Math.round((active.sets / days) * 7 * 10) / 10

  return (
    <Shell>
      <span className="flex items-center gap-1.5 text-[12px] font-medium">
        <span className="flex size-4 items-center justify-center rounded-full bg-primary text-primary-foreground">
          <DumbbellIcon className="size-2.5" />
        </span>
        Sets by muscle group
        <span className="font-normal text-muted-foreground">
          · last {days} days
        </span>
      </span>
      <span
        key={`hero-${active.name}`}
        className="mt-1 block text-[20px] font-semibold tracking-[-0.01em] tabular-nums"
        style={{ animation: `fade-up 260ms ${EASE} both` }}
      >
        {active.sets} sets
        <span className="ml-1.5 text-[13px] font-normal text-muted-foreground">
          {active.pct}%
        </span>
      </span>
      <div
        className="mt-3 flex h-9 gap-0.5 overflow-hidden rounded-full bg-muted p-0.5"
        role="group"
        aria-label="Muscle groups"
      >
        {groups.map((g, i) => (
          <button
            key={g.name}
            type="button"
            aria-pressed={selected === g.name}
            aria-label={`${g.name}: ${g.pct}%`}
            onClick={() => setSelected(g.name)}
            className="relative h-full min-w-2 overflow-hidden rounded-full transition-[opacity,scale] duration-300 active:scale-[0.98]"
            style={{
              width: `${g.pct}%`,
              background: SHADES[i],
              opacity: selected === g.name ? 1 : 0.55,
              transitionTimingFunction: EASE,
            }}
          >
            <span
              className="absolute inset-y-1 left-1 rounded-full bg-background/25 transition-[width,opacity] duration-500"
              style={{
                width: selected === g.name ? "calc(100% - 8px)" : "0%",
                opacity: selected === g.name ? 1 : 0,
                transitionTimingFunction: EASE,
              }}
            />
          </button>
        ))}
      </div>
      <div className="mt-2 flex flex-wrap items-center gap-1">
        {groups.map((g, i) => (
          <button
            key={g.name}
            type="button"
            aria-pressed={selected === g.name}
            onClick={() => setSelected(g.name)}
            className={cn(
              "flex items-center gap-1 rounded-full px-1.5 py-0.5 text-[11px] transition-[background-color,color,scale] duration-150 active:scale-[0.96]",
              selected === g.name
                ? "bg-muted text-foreground"
                : "text-muted-foreground hover:bg-muted/60 hover:text-foreground"
            )}
          >
            <span
              className="size-1.5 rounded-full"
              style={{ background: SHADES[i] }}
            />
            {g.name} <span className="tabular-nums">{g.pct}%</span>
          </button>
        ))}
      </div>
      <div
        key={`detail-${active.name}`}
        className="mt-3 min-h-16 rounded-lg bg-muted/40 px-2.5 py-2 ring-1 ring-foreground/5"
        style={{ animation: `fade-in 220ms ease-out both` }}
      >
        <span className="flex items-baseline justify-between gap-2 text-[11.5px] font-medium">
          <span className="flex items-center gap-1.5">
            <span
              className="size-1.5 rounded-full"
              style={{ background: SHADES[activeIndex] }}
            />
            {active.name}
          </span>
          <span className="font-normal text-muted-foreground tabular-nums">
            {perWeek} sets/wk
            {active.weeklyTarget !== null &&
              ` · goal ${active.weeklyTarget}`}
          </span>
        </span>
        <span className="mt-1 block text-[11px] leading-relaxed text-muted-foreground">
          {active.muscles
            .slice(0, 4)
            .map((m) => `${m.name} ${m.sets}`)
            .join(" · ")}
        </span>
      </div>
    </Shell>
  )
}

/** One line above the card saying what stands out. */
function Caption({ insight }: { insight: Insight }) {
  if (insight.kind === "compare") {
    const sorted = insight.series
      .map((s, i) => ({ s, color: SERIES_COLORS[i] }))
      .sort((a, b) => b.s.changePct - a.s.changePct)
    const best = sorted[0]
    const worst = sorted[sorted.length - 1]
    return (
      <>
        <Entity name={best.s.exercise} color={best.color} /> is{" "}
        {best.s.changePct >= 0 ? "up" : "down"}{" "}
        <Mono tone={best.s.changePct < 0 ? "down" : "up"}>
          {signed(best.s.changePct, "%")}
        </Mono>{" "}
        while <Entity name={worst.s.exercise} color={worst.color} /> moved{" "}
        <Mono tone={worst.s.changePct < 0 ? "down" : "up"}>
          {signed(worst.s.changePct, "%")}
        </Mono>{" "}
        in estimated 1RM.
      </>
    )
  }
  if (insight.kind === "anomaly") {
    const week = insight.weeks[insight.flagged]
    if (insight.direction === "missed") {
      return (
        <>
          No workouts in{" "}
          <span className="font-medium text-foreground">
            {weekLabel(week.start)}
          </span>
          , against {insight.average.sessions} sessions in a usual week.
        </>
      )
    }
    const avg = insight.average[insight.metric]
    const delta = avg > 0 ? ((week[insight.metric] - avg) / avg) * 100 : 0
    return (
      <>
        {insight.direction === "spike" ? "Unusually heavy" : "Lighter"} week{" "}
        <span className="font-medium text-foreground">
          {weekLabel(week.start)}
        </span>{" "}
        — <Mono tone={delta < 0 ? "down" : "up"}>{signed(Math.round(delta), "%")}</Mono>{" "}
        {insight.metric === "volumeLb" ? "volume" : "sets"} against your
        average.
      </>
    )
  }
  const top = insight.groups[0]
  return (
    <>
      <Entity name={top.name} color={SHADES[0]} /> takes{" "}
      <span className="font-medium text-foreground">{top.pct}%</span> of your
      sets in the last {insight.days} days.
    </>
  )
}

function Card({ insight }: { insight: Insight }) {
  if (insight.kind === "compare") return <CompareCard insight={insight} />
  if (insight.kind === "anomaly") return <AnomalyCard insight={insight} />
  return <AllocationCard insight={insight} />
}

export default function InsightCards({
  insights,
  onAsk,
}: {
  insights: { id: string; insight: Insight }[]
  /** Sends a card's follow-up question; left out while a reply streams. */
  onAsk?: (question: string) => void
}) {
  const [page, setPage] = React.useState(0)
  const count = insights.length
  const current = insights[Math.min(page, count - 1)]
  if (!current) return null

  const move = (direction: -1 | 1) =>
    setPage((p) => (Math.min(p, count - 1) + direction + count) % count)
  const { insight } = current

  return (
    <div
      className="w-full max-w-sm"
      style={{
        animation: `card-in 520ms ${SPRING} both`,
        transformOrigin: "top left",
      }}
    >
      <div className="flex items-center justify-between">
        <span className="flex items-baseline gap-1.5">
          <span className="text-[13px] font-semibold">
            {count > 1 ? "Insights" : "Insight"}
          </span>
          {count > 1 && (
            <span className="text-[13px] text-muted-foreground tabular-nums">
              {Math.min(page, count - 1) + 1}/{count}
            </span>
          )}
        </span>
        {count > 1 && (
          <span className="flex items-center gap-0.5">
            {([-1, 1] as const).map((d) => (
              <button
                key={d}
                type="button"
                aria-label={d === -1 ? "Previous insight" : "Next insight"}
                onClick={() => move(d)}
                className="flex size-6 items-center justify-center rounded-md text-muted-foreground transition-[background-color,color,scale] duration-100 hover:bg-muted hover:text-foreground active:scale-[0.96]"
              >
                {d === -1 ? (
                  <ChevronLeftIcon className="size-3.5" />
                ) : (
                  <ChevronRightIcon className="size-3.5" />
                )}
              </button>
            ))}
          </span>
        )}
      </div>

      {/* page content — blurred crossfade on page change */}
      <div key={current.id} style={{ animation: `blur-in 280ms ${EASE} both` }}>
        <p className="mt-1.5 text-[12.5px] leading-relaxed text-muted-foreground">
          <Caption insight={insight} />
        </p>
        <div className="mt-2">
          <Card insight={insight} />
        </div>
        {insight.question && onAsk && (
          <button
            type="button"
            onClick={() => onAsk(insight.question!)}
            className="mt-2 rounded-full bg-card px-3 py-1.5 text-left text-[12px] ring-1 ring-foreground/10 transition-[background-color,scale] duration-100 hover:bg-muted active:scale-[0.98]"
          >
            {insight.question}
          </button>
        )}
      </div>
    </div>
  )
}
