import * as React from "react"
import { ActivityIcon, CheckIcon, TargetIcon } from "@/components/icons"
import {
  AnimatedHeight,
  BigNumber,
  CardTitle,
  ChartTooltip,
  EASE,
  InsightCard,
  Morph,
  Segmented,
  Stage,
  Stat,
  StatRow,
  formatLb,
  shortDate,
  useWidth,
} from "@/components/chart-kit"

import type { TrainingLoad, WeeklyFocus } from "@/lib/sse"

const DAY = 86400000
const TEAL = "var(--fitness-teal)"

function dayKey(date: Date) {
  return `${date.getFullYear()}-${date.getMonth()}-${date.getDate()}`
}

function startOfDay(date: Date) {
  const d = new Date(date)
  d.setHours(0, 0, 0, 0)
  return d
}

type Day = { date: Date; count: number }
type Week = { start: Date; end: Date; count: number }

/** The window as days (oldest first, ending today) and as 7-day weeks. */
function buildCalendar(data: TrainingLoad) {
  const counts = new Map<string, number>()
  for (const raw of data.sessionDates) {
    const key = dayKey(new Date(raw))
    counts.set(key, (counts.get(key) ?? 0) + 1)
  }
  const today = startOfDay(new Date())
  const total = Math.max(7, Math.ceil(data.days / 7) * 7)
  const days: Day[] = Array.from({ length: total }, (_, i) => {
    const date = new Date(today.getTime() - (total - 1 - i) * DAY)
    return { date, count: counts.get(dayKey(date)) ?? 0 }
  })
  const weeks: Week[] = []
  for (let i = 0; i < days.length; i += 7) {
    const chunk = days.slice(i, i + 7)
    weeks.push({
      start: chunk[0].date,
      end: chunk[chunk.length - 1].date,
      count: chunk.reduce((sum, d) => sum + d.count, 0),
    })
  }
  // Longest run of rest days between (or since) workouts.
  let longestRest = 0
  let run = 0
  let seenWorkout = false
  for (const d of days) {
    if (d.count > 0) {
      if (seenWorkout) longestRest = Math.max(longestRest, run)
      seenWorkout = true
      run = 0
    } else run += 1
  }
  longestRest = Math.max(longestRest, seenWorkout ? run : 0)
  return { days, weeks, longestRest }
}

function weekRange(week: Week) {
  return `${shortDate(week.start)} – ${shortDate(week.end)}`
}

const BAR_H = 132
const BAR_PAD = { top: 34, bottom: 20, x: 14 }

function WeekBars({ weeks, average }: { weeks: Week[]; average: number }) {
  const [ref, width] = useWidth<HTMLDivElement>()
  const [active, setActive] = React.useState<number | null>(null)
  const peak = Math.max(1, average, ...weeks.map((w) => w.count))
  const plotH = BAR_H - BAR_PAD.top - BAR_PAD.bottom
  const slot = (width - BAR_PAD.x * 2) / weeks.length
  const barW = Math.min(44, slot * 0.62)
  const y = (v: number) => BAR_PAD.top + (1 - v / peak) * plotH
  const avgY = y(average)

  return (
    <div
      ref={ref}
      className="relative select-none"
      style={{ height: BAR_H }}
      onPointerLeave={() => setActive(null)}
    >
      {width > 0 && (
        <svg width={width} height={BAR_H} className="absolute inset-0 block">
          <line
            x1={BAR_PAD.x}
            x2={width - BAR_PAD.x}
            y1={BAR_H - BAR_PAD.bottom}
            y2={BAR_H - BAR_PAD.bottom}
            stroke="currentColor"
            className="text-border"
          />
          {weeks.map((week, i) => {
            const cx = BAR_PAD.x + slot * (i + 0.5)
            const top = y(week.count)
            const h = BAR_H - BAR_PAD.bottom - top
            const isLatest = i === weeks.length - 1
            const dim = active !== null && active !== i
            return (
              <g
                key={i}
                onPointerEnter={() => setActive(i)}
                onPointerDown={() => setActive(i)}
                style={{ cursor: "default" }}
              >
                {/* Full-height hit target, bigger than the bar. */}
                <rect
                  x={cx - slot / 2}
                  y={0}
                  width={slot}
                  height={BAR_H}
                  fill="transparent"
                />
                {h > 0 && (
                  <path
                    d={`M${cx - barW / 2},${BAR_H - BAR_PAD.bottom}V${top + 4}q0,-4 4,-4h${barW - 8}q4,0 4,4V${BAR_H - BAR_PAD.bottom}Z`}
                    fill={TEAL}
                    opacity={dim ? 0.35 : isLatest ? 1 : 0.72}
                    style={{
                      transformBox: "fill-box",
                      transformOrigin: "bottom",
                      transition: `opacity 160ms ${EASE}`,
                      animation: `bar-rise 650ms ${EASE} ${i * 60}ms backwards`,
                    }}
                  />
                )}
                {h >= 18 && (
                  <text
                    x={cx}
                    y={top + 13}
                    textAnchor="middle"
                    className="pointer-events-none fill-white text-[11px] font-semibold tabular-nums"
                    opacity={dim ? 0.5 : 1}
                    style={{
                      animation: `fade-in 300ms ease-out ${400 + i * 60}ms both`,
                    }}
                  >
                    {week.count}
                  </text>
                )}
                <text
                  x={cx}
                  y={BAR_H - 6}
                  textAnchor="middle"
                  className="fill-muted-foreground text-[10px]"
                >
                  {isLatest ? "This week" : shortDate(week.start)}
                </text>
              </g>
            )
          })}
          <line
            x1={BAR_PAD.x}
            x2={width - BAR_PAD.x}
            y1={avgY}
            y2={avgY}
            stroke="currentColor"
            className="pointer-events-none text-foreground/45"
            strokeDasharray="3 4"
            strokeLinecap="round"
          />
          <text
            x={BAR_PAD.x}
            y={avgY - 5}
            className="pointer-events-none fill-muted-foreground text-[10px] tabular-nums"
          >
            avg {average}
          </text>
        </svg>
      )}
      {active !== null && width > 0 && (
        <ChartTooltip
          x={(BAR_PAD.x + slot * (active + 0.5)) / width}
          title={weekRange(weeks[active])}
          rows={[
            {
              color: TEAL,
              value: `${weeks[active].count} ${weeks[active].count === 1 ? "workout" : "workouts"}`,
            },
          ]}
        />
      )}
    </div>
  )
}

const WEEKDAY = new Intl.DateTimeFormat(undefined, { weekday: "narrow" })

function DayGrid({ days }: { days: Day[] }) {
  const [active, setActive] = React.useState<number | null>(null)
  const today = dayKey(new Date())

  return (
    <div
      className="relative px-3 pt-2.5 pb-1"
      onPointerLeave={() => setActive(null)}
    >
      <div className="grid grid-cols-7 gap-1">
        {days.slice(0, 7).map((d) => (
          <span
            key={d.date.getTime()}
            className="text-center text-[9.5px] text-muted-foreground"
          >
            {WEEKDAY.format(d.date)}
          </span>
        ))}
        {days.map((d, i) => {
          const isToday = dayKey(d.date) === today
          return (
            <button
              key={d.date.getTime()}
              type="button"
              aria-label={`${shortDate(d.date)}: ${d.count ? `${d.count} ${d.count === 1 ? "workout" : "workouts"}` : "rest day"}`}
              onPointerEnter={() => setActive(i)}
              onFocus={() => setActive(i)}
              onBlur={() => setActive(null)}
              className="aspect-[1.6] rounded-[5px] outline-none focus-visible:ring-2 focus-visible:ring-ring"
              style={{
                background: d.count
                  ? `color-mix(in oklab, ${TEAL} ${d.count > 1 ? 100 : 62}%, var(--card))`
                  : "var(--viz-gap)",
                boxShadow: isToday
                  ? "0 0 0 1.5px var(--card), 0 0 0 3px var(--foreground)"
                  : undefined,
                opacity: active !== null && active !== i ? 0.55 : 1,
                transition: `opacity 140ms ${EASE}`,
                animation: `dot-in 360ms ${EASE} ${i * 12}ms backwards`,
              }}
            />
          )
        })}
      </div>
    </div>
  )
}

/** Workouts per week and a day-by-day calendar for the window. */
export function TrainingLoadCard({ data }: { data: TrainingLoad }) {
  const { days, weeks, longestRest } = React.useMemo(
    () => buildCalendar(data),
    [data]
  )
  const [view, setView] = React.useState<"weeks" | "days">("weeks")
  const avgMinutes = data.sessions
    ? Math.round(data.totalDurationMinutes / data.sessions)
    : 0

  return (
    <InsightCard label="Training consistency">
      <CardTitle
        icon={<ActivityIcon className="size-3.5" style={{ color: TEAL }} />}
        title="Training consistency"
        chip={
          <Segmented
            label="View"
            value={view}
            options={[
              { value: "weeks", label: "Weeks" },
              { value: "days", label: "Days" },
            ]}
            onChange={setView}
          />
        }
      />
      <div className="mt-3 flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <BigNumber
          value={data.averageSessionsPerWeek}
          decimals={Number.isInteger(data.averageSessionsPerWeek) ? 0 : 1}
          unit="workouts / week"
          sizeClassName="text-[26px]"
          unitClassName="ml-1.5 text-[26px] font-medium tracking-normal text-muted-foreground"
        />
      </div>

      <Stage
        caption={
          view === "weeks"
            ? `${data.sessions} workouts, by week`
            : `${days.filter((d) => d.count > 0).length} of ${days.length} days trained`
        }
      >
        <AnimatedHeight animationKey={view}>
          <div key={view} style={{ animation: `view-in 380ms ${EASE} both` }}>
            {view === "weeks" ? (
              <WeekBars weeks={weeks} average={data.averageSessionsPerWeek} />
            ) : (
              <DayGrid days={days} />
            )}
          </div>
        </AnimatedHeight>
      </Stage>

      <StatRow>
        <Stat label="Sets" value={data.totalSets} />
        <Stat label="Volume" value={`${formatLb(data.totalVolumeLb)} lb`} />
        <Stat label="Avg session" value={`${avgMinutes} min`} />
        <Stat
          label="Longest break"
          value={`${longestRest} ${longestRest === 1 ? "day" : "days"}`}
        />
      </StatRow>
    </InsightCard>
  )
}

function ProgressRing({ value }: { value: number }) {
  const r = 17
  const c = 2 * Math.PI * r
  const pct = Math.min(1, Math.max(0, value))
  return (
    <span className="relative grid size-11 shrink-0 place-items-center">
      <svg width="44" height="44" viewBox="0 0 44 44" className="-rotate-90">
        <circle
          cx="22"
          cy="22"
          r={r}
          fill="none"
          stroke="var(--viz-gap)"
          strokeWidth="4"
        />
        <circle
          cx="22"
          cy="22"
          r={r}
          fill="none"
          stroke={pct >= 1 ? "var(--viz-good)" : "var(--foreground)"}
          strokeWidth="4"
          strokeLinecap="round"
          strokeDasharray={c}
          style={{
            strokeDashoffset: c * (1 - pct),
            transition: `stroke-dashoffset 800ms ${EASE}`,
          }}
        />
      </svg>
      <span className="absolute text-[10.5px] font-semibold tabular-nums">
        {Math.round(pct * 100)}%
      </span>
    </span>
  )
}

function daysSince(date: string | null | undefined) {
  if (!date) return Infinity
  return Math.max(
    0,
    Math.round(
      (startOfDay(new Date()).getTime() - startOfDay(new Date(date)).getTime()) /
        DAY
    )
  )
}

function lastTrainedLabel(date: string | null | undefined) {
  const days = daysSince(date)
  if (!Number.isFinite(days)) return "not trained recently"
  if (days === 0) return "trained today"
  if (days === 1) return "trained yesterday"
  return `trained ${days} days ago`
}

type FocusRow = WeeklyFocus[number] & { ratio: number; hit: boolean }

/** How far along a row is: the fill color, from "barely started" to "done". */
function focusTone(row: FocusRow) {
  if (row.hit) return "var(--viz-good)"
  if (row.ratio < 1 / 3) return "var(--fitness-coral)"
  if (row.ratio < 2 / 3) return "var(--fitness-amber)"
  return "color-mix(in oklab, var(--foreground) 70%, var(--card))"
}

function FocusBar({ row, delay }: { row: FocusRow; delay: number }) {
  const fill = Math.min(1, row.ratio)
  return (
    <span
      className="relative h-1.5 overflow-hidden rounded-full"
      style={{ background: "var(--viz-gap)" }}
    >
      {fill > 0 && (
        <span
          className="absolute inset-y-0 left-0 rounded-full"
          style={{
            width: `max(6px, ${fill * 100}%)`,
            background: focusTone(row),
            transformOrigin: "left",
            animation: `segment-in 600ms ${EASE} ${delay}ms both`,
          }}
        />
      )}
    </span>
  )
}

/**
 * This week's sets against each muscle group's target. Rows run from the
 * group that's furthest behind (lowest share of its target) to the ones
 * already done, which sit under their own divider.
 */
export function WeeklyFocusCard({ data }: { data: WeeklyFocus }) {
  const rangeEnd = new Date()
  const rangeStart = new Date(rangeEnd.getTime() - 7 * DAY)
  const crossesYear = rangeStart.getFullYear() !== rangeEnd.getFullYear()
  const rangeFormatter = new Intl.DateTimeFormat(undefined, {
    month: "short",
    day: "numeric",
    ...(crossesYear ? { year: "numeric" } : {}),
  })
  const dateRange = `${rangeFormatter.format(rangeStart)} – ${rangeFormatter.format(rangeEnd)}`

  const rows = React.useMemo<FocusRow[]>(
    () =>
      data
        .map((r) => {
          const ratio = r.targetSets > 0 ? r.currentSets / r.targetSets : 1
          return { ...r, ratio, hit: ratio >= 1 }
        })
        // Lowest share of target first; bigger gap breaks ties.
        .sort(
          (a, b) =>
            Math.min(1, a.ratio) - Math.min(1, b.ratio) ||
            b.remainingSets - a.remainingSets ||
            a.name.localeCompare(b.name)
        ),
    [data]
  )
  const behind = rows.filter((r) => !r.hit)
  const hit = rows.filter((r) => r.hit)
  const untouched = behind.filter((r) => r.currentSets === 0).length

  const [selectedName, setSelectedName] = React.useState<string | null>(null)
  const selected = rows.find((r) => r.name === selectedName) ?? null
  const toggle = (name: string) =>
    setSelectedName((current) => (current === name ? null : name))

  const done = rows.reduce(
    (s, r) => s + Math.min(r.currentSets, r.targetSets),
    0
  )
  const target = rows.reduce((s, r) => s + r.targetSets, 0)
  const progress = selected
    ? Math.min(1, selected.ratio)
    : target
      ? done / target
      : 0

  const summary = selected
    ? selected.hit
      ? `Target hit · ${lastTrainedLabel(selected.lastTrainedAt)}`
      : `${selected.remainingSets} to go · ${lastTrainedLabel(selected.lastTrainedAt)}`
    : behind.length === 0
      ? "Every group hit its target"
      : [
          `${behind.length} ${behind.length === 1 ? "group" : "groups"} behind`,
          untouched > 0 ? `${untouched} not started` : null,
          hit.length > 0 ? `${hit.length} done` : null,
        ]
          .filter(Boolean)
          .join(" · ")

  const renderRow = (row: FocusRow, i: number) => {
    const on = selected?.name === row.name
    const over = Math.max(0, row.currentSets - row.targetSets)
    return (
      <li key={row.name}>
        <button
          type="button"
          aria-pressed={on}
          onClick={() => toggle(row.name)}
          className={`grid w-full grid-cols-[6rem_1fr_4.75rem] items-center gap-3 rounded-lg px-2 py-[6px] text-left transition-[background-color,opacity] duration-150 outline-none focus-visible:ring-2 focus-visible:ring-ring ${on ? "bg-muted" : "hover:bg-muted/60"}`}
          style={{ opacity: selected && !on ? 0.5 : 1 }}
        >
          <span className="truncate text-[12px] font-medium">{row.name}</span>
          <FocusBar row={row} delay={120 + i * 35} />
          <span className="flex items-baseline justify-end gap-1.5 text-[11px] tabular-nums">
            {row.hit ? (
              <span
                className="inline-flex items-center gap-0.5 font-medium"
                style={{ color: "var(--viz-good)" }}
              >
                <CheckIcon className="size-3 self-center" aria-hidden />
                {over > 0 ? `+${over}` : "Done"}
              </span>
            ) : (
              <span className="text-muted-foreground">
                {row.remainingSets} left
              </span>
            )}
            <span>
              <span
                className={
                  row.currentSets ? "font-semibold" : "text-muted-foreground"
                }
              >
                {row.currentSets}
              </span>
              <span className="text-muted-foreground">/{row.targetSets}</span>
            </span>
          </span>
        </button>
      </li>
    )
  }

  return (
    <InsightCard label="Weekly muscle targets">
      <CardTitle
        chipOverlay
        icon={
          <TargetIcon
            className="size-3.5"
            style={{ color: "var(--fitness-coral)" }}
          />
        }
        title={
          <span className="inline-flex min-w-0 items-center gap-2">
            <span className="truncate">Weekly muscle targets</span>
            <span className="shrink-0 text-[10.5px] font-normal tabular-nums">
              {dateRange}
            </span>
          </span>
        }
        chip={<ProgressRing value={progress} />}
      />

      <div className="mt-3 flex flex-wrap items-baseline gap-x-1.5 gap-y-1 pr-12">
        <BigNumber
          value={selected ? selected.currentSets : done}
          sizeClassName="text-[26px]"
        />
        <span className="inline-flex min-w-0 items-baseline gap-1 text-[26px] leading-none font-medium tracking-normal text-muted-foreground">
          <Morph>of</Morph>
          <Morph>{selected ? selected.targetSets : target}</Morph>
          <Morph className="truncate">
            {selected ? `sets · ${selected.name}` : "sets"}
          </Morph>
        </span>
      </div>

      <Stage
        caption={summary}
        controls={
          selected && (
            <button
              type="button"
              onClick={() => setSelectedName(null)}
              className="rounded-full px-2 py-0.5 text-[10.5px] font-medium text-muted-foreground transition-colors hover:text-foreground"
            >
              Show all
            </button>
          )
        }
      >
        <ul className="-mx-2">{behind.map((row, i) => renderRow(row, i))}</ul>
        {hit.length > 0 && (
          <>
            <div className="mt-2 mb-1 flex items-center gap-2 text-[10.5px] font-medium text-muted-foreground">
              <span>Target hit</span>
              <span className="h-px flex-1 bg-border" />
            </div>
            <ul className="-mx-2">
              {hit.map((row, i) => renderRow(row, behind.length + i))}
            </ul>
          </>
        )}
      </Stage>
    </InsightCard>
  )
}
