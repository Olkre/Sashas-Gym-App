import * as React from "react"
import {
  ChartNoAxesCombinedIcon,
} from "@/components/icons"
import {
  BigNumber,
  CardTitle,
  Change,
  EASE,
  InsightCard,
  LineChart,
  Morph,
} from "@/components/chart-kit"
import { BodyMapCard, MuscleMapCard } from "@/components/body-map/body-map-card"
import { MuscleRecoveryCard } from "@/components/body-map/muscle-recovery-card"
export { MuscleRecoveryCard } from "@/components/body-map/muscle-recovery-card"
import { SessionCard } from "@/components/session-card"

import type {
  CustomChart,
  ChartInsight,
} from "@/lib/sse"

/** Renders whichever card an insight event carries. */
export function InsightView({
  insight,
  onChange,
}: {
  insight: ChartInsight
  /** Lets editable cards (an unsaved plan) save the user's changes. */
  onChange?: (insight: ChartInsight) => void
}) {
  // Recent workouts cards were removed; older saved chats skip them.
  if (insight.kind === "recent-workouts") return null
  // Exercise suggestions render in ReplyBody, which can pass onAsk.
  if (insight.kind === "exercises") return null
  if (insight.kind === "muscle-recovery")
    return (
      <div className="grid w-full gap-4">
        <BodyMapCard data={insight.data} />
        <MuscleRecoveryCard data={insight.data} />
      </div>
    )
  if (insight.kind === "body-map") return <MuscleMapCard data={insight.data} />
  if (insight.kind === "session")
    return (
      <SessionCard
        data={insight.data}
        onChange={
          onChange && ((data) => onChange({ kind: "session", data }))
        }
      />
    )
  return <CustomChartCard chart={insight.data} />
}

/* ───────────────────────── Custom charts ───────────────────────── */

const SERIES_COLORS = ["var(--viz-1)", "var(--viz-2)", "var(--viz-3)"]

function formatValue(v: number, unit?: string) {
  const abs = Math.abs(v)
  const text =
    abs >= 10000
      ? `${(v / 1000).toFixed(1)}k`
      : Number.isInteger(v)
        ? v.toLocaleString()
        : v.toLocaleString(undefined, { maximumFractionDigits: 1 })
  return unit ? `${text} ${unit}` : text
}

function Legend({ chart }: { chart: CustomChart }) {
  if (chart.series.length < 2) return null
  return (
    <div className="mt-2 flex flex-wrap gap-x-3 gap-y-0.5 text-[11px] text-muted-foreground">
      {chart.series.map((s, i) => (
        <span key={s.name} className="flex items-center gap-1">
          <span className="size-1.5 rounded-full" style={{ background: SERIES_COLORS[i] }} />
          {s.name}
        </span>
      ))}
    </div>
  )
}

function CustomLine({ chart }: { chart: CustomChart }) {
  const [active, setActive] = React.useState<number | null>(null)
  const first = chart.series[0]
  const last = chart.labels.length - 1
  const index = active ?? last
  const single = chart.series.length === 1

  return (
    <>
      {single ? (
        <div className="mt-3">
          <BigNumber
            value={first.values[index]}
            decimals={Number.isInteger(first.values[index]) ? 0 : 1}
            unit={chart.unit}
          />
          <Change
            value={first.values[index] - first.values[0]}
            base={first.values[0]}
            format={(v) => formatValue(v, chart.unit)}
            label={active === null ? `since ${chart.labels[0]}` : chart.labels[index]}
          />
        </div>
      ) : (
        <div className="mt-3 flex flex-wrap gap-x-4 gap-y-1">
          {chart.series.map((s, i) => (
            <div key={s.name}>
              <div className="flex items-center gap-1 text-[11px] text-muted-foreground">
                <span className="size-1.5 rounded-full" style={{ background: SERIES_COLORS[i] }} />
                {s.name}
              </div>
              <Morph className="block text-[18px] font-semibold tracking-[-0.01em] tabular-nums">
                {formatValue(s.values[index], chart.unit)}
              </Morph>
            </div>
          ))}
          <Morph className="ml-auto self-end text-[11px] text-muted-foreground tabular-nums">
            {chart.labels[index]}
          </Morph>
        </div>
      )}
      <LineChart
        label={chart.title}
        series={chart.series.map((s, i) => ({
          color: SERIES_COLORS[i],
          points: s.values.map((y, x) => ({ x, y })),
        }))}
        active={active}
        onActive={setActive}
        height={116}
      />
      <div className="mt-1 flex justify-between text-[10.5px] text-muted-foreground tabular-nums">
        <span>{chart.labels[0]}</span>
        <span>{chart.labels[last]}</span>
      </div>
    </>
  )
}

function CustomBars({ chart }: { chart: CustomChart }) {
  const [active, setActive] = React.useState<number | null>(null)
  const max = Math.max(1e-9, ...chart.series.flatMap((s) => s.values.map(Math.abs)))
  return (
    <div className="mt-3 space-y-1" onPointerLeave={() => setActive(null)}>
      {chart.labels.map((label, i) => (
        <div
          key={`${label}-${i}`}
          className="grid grid-cols-[minmax(0,6.5rem)_1fr_auto] items-center gap-2 rounded-md py-0.5 text-[11.5px]"
          onPointerEnter={() => setActive(i)}
          style={{ opacity: active !== null && active !== i ? 0.5 : 1, transition: "opacity 140ms" }}
        >
          <span className="truncate">{label}</span>
          <span className="flex flex-col gap-[3px]">
            {chart.series.map((s, si) => (
              <span
                key={s.name}
                className="block rounded-full"
                style={{
                  height: chart.series.length > 1 ? 5 : 8,
                  width: `${Math.max(1.5, (Math.abs(s.values[i]) / max) * 100)}%`,
                  background: SERIES_COLORS[si],
                  transformOrigin: "left",
                  animation: `segment-in 560ms ${EASE} ${i * 35}ms backwards`,
                }}
              />
            ))}
          </span>
          <span className="text-right tabular-nums">
            {chart.series.map((s, si) => (
              <span key={s.name} className={si > 0 ? "ml-1.5 text-muted-foreground" : "font-medium"}>
                {formatValue(s.values[i])}
              </span>
            ))}
          </span>
        </div>
      ))}
      <Legend chart={chart} />
    </div>
  )
}

function CustomTable({ chart }: { chart: CustomChart }) {
  const columns = chart.columns ?? []
  const rows = chart.rows ?? []
  const numeric = columns.map((_, c) =>
    rows.every((row) => typeof row[c] === "number" || row[c] === "")
  )
  return (
    <div className="-mx-1 mt-3 overflow-x-auto">
      <table className="w-full border-collapse text-[11.5px] tabular-nums">
        <thead>
          <tr>
            {columns.map((col, c) => (
              <th
                key={c}
                className={`border-b border-border/70 px-1 pb-1.5 text-[10.5px] font-medium text-muted-foreground ${numeric[c] ? "text-right" : "text-left"}`}
              >
                {col}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, r) => (
            <tr key={r} className="transition-colors hover:bg-muted/60" style={{ animation: `fade-in 300ms ease-out ${r * 30}ms backwards` }}>
              {columns.map((_, c) => (
                <td
                  key={c}
                  className={`border-b border-border/40 px-1 py-1.5 ${numeric[c] ? "text-right" : "text-left"} ${c === 0 ? "font-medium" : ""}`}
                >
                  {typeof row[c] === "number" ? formatValue(row[c] as number) : row[c]}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}

/** A chart the model drew with show_chart from tool data. */
export function CustomChartCard({ chart }: { chart: CustomChart }) {
  return (
    <InsightCard label={chart.title}>
      <CardTitle
        icon={<ChartNoAxesCombinedIcon className="size-3.5" style={{ color: "var(--viz-1)" }} />}
        title={chart.title}
        chip={chart.unit && chart.kind !== "line" ? chart.unit : undefined}
      />
      {chart.kind === "line" && <CustomLine chart={chart} />}
      {chart.kind === "bars" && <CustomBars chart={chart} />}
      {chart.kind === "table" && <CustomTable chart={chart} />}
      {chart.note && (
        <div className="mt-2.5 text-[10.5px] text-muted-foreground">{chart.note}</div>
      )}
    </InsightCard>
  )
}
