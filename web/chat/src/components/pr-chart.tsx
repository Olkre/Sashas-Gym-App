import * as React from "react"
import { TrophyIcon } from "@/components/icons"
import {
  BigNumber,
  CardTitle,
  Change,
  InsightCard,
  LineChart,
  Morph,
  Segmented,
  Stat,
  StatRow,
  formatLb,
  shortDate,
} from "@/components/chart-kit"

import type { LiftSession, PrChart } from "@/lib/sse"

type Metric = "e1rm" | "top" | "volume"

const METRICS: Record<
  Metric,
  { label: string; caption: string; value: (s: LiftSession) => number }
> = {
  e1rm: {
    label: "e1RM",
    caption: "Estimated 1-rep max",
    value: (s) => s.e1rmLb,
  },
  top: {
    label: "Top set",
    caption: "Heaviest set each session",
    value: (s) => s.topWeightLb,
  },
  volume: {
    label: "Volume",
    caption: "Weight × reps each session",
    value: (s) => s.volumeLb,
  },
}

const COLOR = "var(--viz-1)"

/** Older saved charts only carry personal records; treat each as a session. */
function sessionsOf(chart: PrChart): LiftSession[] {
  if (chart.sessions?.length) return chart.sessions
  return chart.points.map((p) => ({
    date: p.date,
    topWeightLb: p.weightLb,
    topReps: p.reps,
    e1rmLb: p.weightLb,
    volumeLb: 0,
    sets: 0,
  }))
}

function setLabel(s: LiftSession) {
  return s.topReps > 0
    ? `${formatLb(s.topWeightLb)} × ${s.topReps}`
    : `${formatLb(s.topWeightLb)} lb`
}

type Range = "3m" | "6m" | "1y"
const RANGES: { value: Range; label: string; days: number }[] = [
  { value: "3m", label: "3M", days: 92 },
  { value: "6m", label: "6M", days: 183 },
  { value: "1y", label: "1Y", days: 366 },
]

function inRange(all: LiftSession[], range: Range) {
  const days = RANGES.find((r) => r.value === range)!.days
  const cutoff = Date.now() - days * 86400000
  return all.filter((s) => Date.parse(s.date) >= cutoff)
}

/**
 * Drops sessions that are clearly partial logs (say a lone warm-up set), which
 * would otherwise show up as a deep false dip in strength.
 */
function withoutPartial(all: LiftSession[]) {
  if (all.length < 4) return { kept: all, hidden: 0 }
  const sorted = all.map((s) => s.e1rmLb).sort((a, b) => a - b)
  const median = sorted[Math.floor(sorted.length / 2)]
  const kept = all.filter((s) => s.e1rmLb >= median * 0.4)
  return { kept, hidden: all.length - kept.length }
}

/**
 * Strength progress for one exercise, in a minimal "balance" style: a big
 * figure, the change over the window, and one smooth line you can scrub.
 * Metric tabs switch between estimated 1-rep max, top set and volume.
 */
export function PrChartCard({ chart }: { chart: PrChart }) {
  const all = React.useMemo(() => sessionsOf(chart), [chart])
  const ranges = RANGES.filter(
    (r, i) => i === RANGES.length - 1 || inRange(all, r.value).length >= 2
  )
  const [range, setRange] = React.useState<Range>(() =>
    inRange(all, "6m").length >= 3 ? "6m" : "1y"
  )
  const { kept: sessions, hidden } = React.useMemo(() => {
    const scoped = inRange(all, range)
    return withoutPartial(scoped.length ? scoped : all)
  }, [all, range])
  const hasVolume = sessions.some((s) => s.volumeLb > 0)
  const [metric, setMetric] = React.useState<Metric>("e1rm")
  const [active, setActive] = React.useState<number | null>(null)

  const m = METRICS[metric]
  const values = sessions.map(m.value)
  const last = sessions.length - 1
  const shownIndex = active ?? last
  const shown = sessions[shownIndex]

  // Personal records: sessions that beat every earlier one on this metric.
  const records = React.useMemo(() => {
    const out = new Set<number>()
    let best = -Infinity
    values.forEach((v, i) => {
      if (v > best) {
        if (i > 0) out.add(i)
        best = v
      }
    })
    return out
  }, [values])

  const heaviest = sessions.reduce((a, b) =>
    b.topWeightLb > a.topWeightLb ? b : a
  )
  const metricOptions = (Object.keys(METRICS) as Metric[])
    .filter((key) => key !== "volume" || hasVolume)
    .map((key) => ({ value: key, label: METRICS[key].label }))

  return (
    <InsightCard label={`${chart.exercise} progress`}>
      <CardTitle
        icon={
          <TrophyIcon className="size-3.5" style={{ color: "var(--viz-4)" }} />
        }
        title={chart.exercise}
        chip={
          metricOptions.length > 1 ? (
            <Segmented
              label="Metric"
              value={metric}
              options={metricOptions}
              onChange={(next) => {
                setMetric(next)
                setActive(null)
              }}
            />
          ) : undefined
        }
      />

      <div className="mt-3">
        <BigNumber
          mode={`${metric}-${range}`}
          value={values[shownIndex]}
          unit="lb"
        />
        <Change
          value={values[shownIndex] - values[0]}
          base={values[0]}
          format={(v) => `${formatLb(v)} lb`}
          label={
            active === null
              ? `since ${shortDate(sessions[0].date)}`
              : `${shortDate(shown.date, true)} · ${setLabel(shown)}${records.has(active) ? " · record" : ""}`
          }
        />
      </div>

      <LineChart
        label={`${chart.exercise} ${m.caption.toLowerCase()}: ${formatLb(values[0])} to ${formatLb(values[last])} lb over ${sessions.length} sessions`}
        series={[
          {
            color: COLOR,
            points: sessions.map((s, i) => ({
              x: Date.parse(s.date),
              y: values[i],
            })),
          },
        ]}
        markers={records}
        active={active}
        onActive={setActive}
        height={128}
      />

      <div className="mt-2 flex items-center justify-between gap-2">
        <Morph
          className="truncate text-[10.5px] text-muted-foreground tabular-nums select-none"
          duration={300}
        >
          {`${m.caption} · ${sessions.length} sessions${hidden ? ` · ${hidden} partial hidden` : ""}`}
        </Morph>
        {ranges.length > 1 && (
          <Segmented
            label="Range"
            value={range}
            options={ranges.map((r) => ({ value: r.value, label: r.label }))}
            onChange={(next) => {
              setRange(next)
              setActive(null)
            }}
          />
        )}
      </div>

      <StatRow>
        <Stat label="Heaviest set" value={setLabel(heaviest)} />
        <Stat label="Records" value={records.size} />
        {hasVolume && (
          <Stat
            label="Total volume"
            value={`${formatLb(sessions.reduce((sum, s) => sum + s.volumeLb, 0))} lb`}
          />
        )}
      </StatRow>
    </InsightCard>
  )
}
