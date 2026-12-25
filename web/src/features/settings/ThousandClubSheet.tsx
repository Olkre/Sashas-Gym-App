import { AppIcon } from '../../components/icons/AppIcon'
import { Component, useState, useMemo, type ReactNode } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { SettingsModal } from './SettingsModal'
import { Switch } from '@base-ui/react/switch'
import { appHref } from '../../app-paths'

export type ThousandClubLift = 'squat' | 'bench' | 'deadlift'

export type ThousandClubLiftStats = {
  lift: ThousandClubLift
  exerciseId: string | null
  exerciseName: string | null
  recordedLb: number | null
  recordedReps: number | null
  recordedDate?: number | null
  estimatedLb: number | null
  volumeWeightLb: number | null
  volumeReps: number | null
  estimatedDate?: number | null
}

export type HistoryPoint = {
  date: number
  recordedTotalLb: number | null
  estimatedTotalLb: number | null
  recordedLifts: number[] | null
  estimatedLifts: number[] | null
}

export type ThousandClubSummary = {
  goalLb: number
  lifts: ThousandClubLiftStats[]
  recordedTotalLb: number | null
  estimatedTotalLb: number | null
  historyPoints?: HistoryPoint[]
}

const LIFT_CONFIG: Record<
  ThousandClubLift,
  { title: string; color: string; bg: string; iconFile: string }
> = {
  squat: {
    title: 'Squat',
    color: '#f59e0b',
    bg: 'rgba(245, 158, 11, 0.16)',
    iconFile: 'squat',
  },
  bench: {
    title: 'Bench',
    color: '#f97316',
    bg: 'rgba(249, 115, 22, 0.16)',
    iconFile: 'benchpress',
  },
  deadlift: {
    title: 'Deadlift',
    color: '#ef4444',
    bg: 'rgba(239, 68, 68, 0.16)',
    iconFile: 'barbell',
  },
}

function formatTimeAgo(timestamp: number | null | undefined): string | null {
  if (!timestamp) return null
  const now = Date.now()
  const diffMs = now - timestamp
  if (diffMs < 0) return 'Today'
  const diffHours = Math.floor(diffMs / (1000 * 60 * 60))
  if (diffHours < 24) return 'Today'
  const diffDays = Math.floor(diffHours / 24)
  if (diffDays === 1) return 'Yesterday'
  if (diffDays < 7) return `${diffDays}d ago`
  if (diffDays < 30) return `${Math.floor(diffDays / 7)}w ago`
  if (diffDays < 365) return `${Math.floor(diffDays / 30)}mo ago`
  return `${Math.floor(diffDays / 365)}y ago`
}

function formatDateLabel(timestamp: number): string {
  const date = new Date(timestamp)
  return date.toLocaleDateString(undefined, {
    month: 'short',
    day: 'numeric',
    year: date.getFullYear() !== new Date().getFullYear() ? 'numeric' : undefined,
  })
}

function getLiftDetail(
  lift: ThousandClubLiftStats,
  estimated: boolean,
  unit: string,
  mult: number,
): { exercise: string; source: string; timeAgo: string | null } {
  const exercise = lift.exerciseName ?? 'Not logged yet'
  const timeAgo = formatTimeAgo(estimated ? lift.estimatedDate : lift.recordedDate)

  if (estimated) {
    if (lift.volumeWeightLb != null && lift.volumeReps != null) {
      const wt = Math.round(lift.volumeWeightLb * mult)
      const reps = lift.volumeReps
      const source = reps <= 1 ? `from ${wt} ${unit}` : `from ${reps} @ ${wt} ${unit}`
      return { exercise, source, timeAgo }
    }
    return { exercise, source: '', timeAgo: null }
  } else {
    if (lift.recordedReps != null && lift.recordedLb != null) {
      const wt = Math.round(lift.recordedLb * mult)
      const reps = lift.recordedReps
      const source = reps <= 1 ? 'recorded single' : `heaviest ${reps} × ${wt} ${unit}`
      return { exercise, source, timeAgo }
    }
    return { exercise, source: '', timeAgo: null }
  }
}

function LiftIconBadge({ lift, color, bg }: { lift: ThousandClubLift; color: string; bg: string }) {
  const [imgError, setImgError] = useState(false)
  const config = LIFT_CONFIG[lift]
  const iconUrl = appHref(`/exercise-icons/${config.iconFile}.svg`)

  return (
    <div
      className="flex size-11 shrink-0 items-center justify-center rounded-xl"
      style={{ backgroundColor: bg }}
    >
      {!imgError ? (
        <span
          className="size-6 shrink-0"
          style={{
            backgroundColor: color,
            maskImage: `url("${iconUrl}")`,
            WebkitMaskImage: `url("${iconUrl}")`,
            maskPosition: 'center',
            WebkitMaskPosition: 'center',
            maskRepeat: 'no-repeat',
            WebkitMaskRepeat: 'no-repeat',
            maskSize: 'contain',
            WebkitMaskSize: 'contain',
          }}
          onError={() => setImgError(true)}
          aria-hidden="true"
        />
      ) : (
        <AppIcon name="dumbbell" size={20} className="size-5" style={{ color }} />
      )}
    </div>
  )
}

function SegmentedRing({
  lifts,
  goalLb,
  totalLb,
  estimated,
  displayTotal,
  displayGoal,
  unit,
}: {
  lifts: ThousandClubLiftStats[]
  goalLb: number
  totalLb: number | null
  estimated: boolean
  displayTotal: number | null
  displayGoal: number
  unit: string
}) {
  const size = 188
  const strokeWidth = 16
  const radius = (size - strokeWidth) / 2
  const center = size / 2
  const circumference = 2 * Math.PI * radius

  const values = lifts.map(l => (estimated ? l.estimatedLb : l.recordedLb) ?? 0)
  const sum = values.reduce((a, b) => a + b, 0)
  const scale = Math.max(goalLb, sum > 0 ? sum : 1)

  let accumulated = 0
  const nonZeroCount = values.filter(v => v > 0).length
  const gap = nonZeroCount > 1 ? 2.5 : 0

  const segments = lifts.map(lift => {
    const val = (estimated ? lift.estimatedLb : lift.recordedLb) ?? 0
    const fraction = val > 0 ? val / scale : 0
    const strokeLength = fraction * circumference
    const offset = accumulated * circumference
    accumulated += fraction
    return {
      lift: lift.lift,
      fraction,
      strokeLength,
      offset,
      color: LIFT_CONFIG[lift.lift]?.color ?? '#f59e0b',
    }
  })

  return (
    <div className="relative mx-auto size-[188px]">
      <svg
        className="size-full -rotate-90"
        viewBox={`0 0 ${size} ${size}`}
        aria-hidden="true"
      >
        {/* Track circle */}
        <circle
          cx={center}
          cy={center}
          r={radius}
          fill="none"
          stroke="currentColor"
          strokeWidth={strokeWidth}
          className="text-muted/30"
        />
        {/* Segment arcs */}
        {sum > 0 &&
          segments.map(seg => {
            if (seg.strokeLength <= 0) return null
            const dashLength = Math.max(0, seg.strokeLength - gap)
            return (
              <circle
                key={seg.lift}
                cx={center}
                cy={center}
                r={radius}
                fill="none"
                stroke={seg.color}
                strokeWidth={strokeWidth}
                strokeDasharray={`${dashLength} ${circumference}`}
                strokeDashoffset={-seg.offset}
                strokeLinecap="butt"
                className="transition-all duration-500 ease-out"
              />
            )
          })}
      </svg>

      {/* Center text matching iOS centerStack */}
      <div className="absolute inset-0 flex flex-col items-center justify-center text-center">
        <span className="font-mono text-3xl font-bold tracking-tight text-foreground tabular-nums">
          {displayTotal != null ? displayTotal : totalLb != null ? Math.round(totalLb) : '—'}
        </span>
        <span className="text-xs font-semibold text-muted-foreground">
          of {displayGoal} {unit}
        </span>
      </div>
    </div>
  )
}

function ProgressionChart({
  points,
  goalLb,
  mult,
  unit,
  estimated,
  now,
}: {
  points: HistoryPoint[]
  goalLb: number
  mult: number
  unit: string
  estimated: boolean
  now: number
}) {
  const [hoverIndex, setHoverIndex] = useState<number | null>(null)

  const activePoints = useMemo(() => {
    return points
      .map(p => {
        const total = estimated ? p.estimatedTotalLb : p.recordedTotalLb
        const lifts = estimated ? p.estimatedLifts : p.recordedLifts
        return {
          date: p.date,
          total: total != null ? Math.round(total * mult) : null,
          lifts: lifts ? lifts.map(l => Math.round(l * mult)) : null,
        }
      })
      .filter((p): p is { date: number; total: number; lifts: number[] | null } => p.total != null && p.total > 0)
  }, [points, estimated, mult])

  const goal = Math.round(goalLb * mult)

  if (activePoints.length === 0) {
    return (
      <div className="rounded-2xl border border-border bg-card p-4 text-center">
        <div className="flex items-center justify-center gap-1.5 text-xs font-semibold text-muted-foreground">
          <AppIcon name="trend" size={16} className="size-4" />
          <span>Total over time</span>
        </div>
        <p className="mt-3 text-xs text-muted-foreground">
          Log squat, bench press, and deadlift to track your total progression.
        </p>
      </div>
    )
  }

  const width = 440
  const height = 150
  const padX = 14
  const padYTop = 18
  const padYBottom = 22
  const plotW = width - padX * 2
  const plotH = height - padYTop - padYBottom

  const dates = activePoints.map(p => p.date)
  const minDate = dates[0]
  const maxDate = Math.max(now, dates[dates.length - 1])
  const dateSpan = maxDate - minDate || 86400000

  const totals = activePoints.map(p => p.total)
  const minVal = Math.min(...totals)
  const maxVal = Math.max(...totals, goal)
  const valSpan = Math.max(50, maxVal - minVal)
  const yLow = Math.max(0, minVal - valSpan * 0.15)
  const yHigh = maxVal + valSpan * 0.1
  const ySpan = yHigh - yLow || 1

  const getX = (d: number) => padX + ((d - minDate) / dateSpan) * plotW
  const getY = (v: number) => padYTop + (1 - (v - yLow) / ySpan) * plotH

  // Build step-after path
  let pathD = `M ${getX(activePoints[0].date)} ${getY(activePoints[0].total)}`
  for (let i = 1; i < activePoints.length; i++) {
    const prev = activePoints[i - 1]
    const curr = activePoints[i]
    pathD += ` L ${getX(curr.date)} ${getY(prev.total)} L ${getX(curr.date)} ${getY(curr.total)}`
  }
  // Extend to current date
  const lastPoint = activePoints[activePoints.length - 1]
  const finalX = padX + plotW
  pathD += ` L ${finalX} ${getY(lastPoint.total)}`

  // Closed area path
  const areaD = `${pathD} L ${finalX} ${height - padYBottom} L ${getX(activePoints[0].date)} ${height - padYBottom} Z`

  const goalY = getY(goal)

  const activeIndex = hoverIndex != null ? hoverIndex : activePoints.length - 1
  const activeItem = activePoints[activeIndex]
  const markerX = getX(activeItem.date)
  const markerY = getY(activeItem.total)

  return (
    <div className="rounded-3xl border border-border bg-card p-4 shadow-xs sm:p-5">
      {/* Header with inspectable stats */}
      <div className="flex flex-wrap items-baseline justify-between gap-2 border-b border-border/50 pb-3">
        <div className="grid gap-0.5">
          <span className="text-xs font-semibold uppercase tracking-wider text-muted-foreground">
            Total over time
          </span>
          <div className="flex items-baseline gap-2 font-mono">
            <span className="text-2xl font-bold tracking-tight text-foreground tabular-nums">
              {activeItem.total}
            </span>
            <span className="text-xs font-semibold text-muted-foreground">{unit}</span>
          </div>
        </div>

        <div className="text-right text-xs">
          <div className="font-medium text-foreground">{formatDateLabel(activeItem.date)}</div>
          {activeItem.lifts && (
            <div className="mt-0.5 flex gap-2 font-mono text-[11px] text-muted-foreground">
              <span className="text-amber-500 font-semibold">{activeItem.lifts[0]}s</span>
              <span className="text-orange-500 font-semibold">{activeItem.lifts[1]}b</span>
              <span className="text-rose-500 font-semibold">{activeItem.lifts[2]}d</span>
            </div>
          )}
        </div>
      </div>

      {/* Stepped line SVG */}
      <div className="relative mt-2 select-none">
        <svg
          viewBox={`0 0 ${width} ${height}`}
          className="w-full overflow-visible touch-none"
          onPointerLeave={() => setHoverIndex(null)}
          onPointerMove={e => {
            const rect = e.currentTarget.getBoundingClientRect()
            const relX = ((e.clientX - rect.left) / rect.width) * width
            let closest = 0
            let closestDist = Infinity
            for (let i = 0; i < activePoints.length; i++) {
              const dist = Math.abs(getX(activePoints[i].date) - relX)
              if (dist < closestDist) {
                closestDist = dist
                closest = i
              }
            }
            setHoverIndex(closest)
          }}
        >
          <defs>
            <linearGradient id="stepGradient" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor="#f59e0b" stopOpacity="0.25" />
              <stop offset="100%" stopColor="#f59e0b" stopOpacity="0.0" />
            </linearGradient>
          </defs>

          {/* Goal line */}
          <line
            x1={padX}
            y1={goalY}
            x2={padX + plotW}
            y2={goalY}
            stroke="currentColor"
            strokeDasharray="4 4"
            className="text-muted-foreground/40"
            strokeWidth="1.5"
          />
          <text
            x={padX + plotW - 2}
            y={goalY - 5}
            textAnchor="end"
            className="fill-muted-foreground font-mono text-[10px] font-semibold"
          >
            {goal} {unit}
          </text>

          {/* Stepped area & line */}
          <path d={areaD} fill="url(#stepGradient)" />
          <path
            d={pathD}
            fill="none"
            stroke="#f59e0b"
            strokeWidth="3"
            strokeLinecap="round"
            strokeLinejoin="round"
          />

          {/* Milestone step dots */}
          {activePoints.map((pt, i) => (
            <circle
              key={pt.date}
              cx={getX(pt.date)}
              cy={getY(pt.total)}
              r={i === activeIndex ? 5 : 3}
              className={`transition-all ${
                i === activeIndex
                  ? 'fill-amber-500 stroke-background stroke-2'
                  : 'fill-amber-500/70'
              }`}
            />
          ))}

          {/* Interactive cursor line */}
          {hoverIndex != null && (
            <>
              <line
                x1={markerX}
                y1={padYTop}
                x2={markerX}
                y2={height - padYBottom}
                stroke="currentColor"
                strokeWidth="1"
                strokeDasharray="2 2"
                className="text-foreground/40"
              />
              <circle
                cx={markerX}
                cy={markerY}
                r={6}
                className="fill-amber-500 stroke-background stroke-2"
              />
            </>
          )}
        </svg>

        {/* Date axis labels */}
        <div className="flex justify-between px-2 pt-1 font-mono text-[10px] text-muted-foreground">
          <span>{formatDateLabel(minDate)}</span>
          <span>Today</span>
        </div>
      </div>

      <p className="mt-2 text-center text-[11px] text-muted-foreground">
        Each step is a new combined best. Tap or drag across the chart to inspect.
      </p>
    </div>
  )
}

class LeaderboardErrorBoundary extends Component<{ children: ReactNode }, { hasError: boolean }> {
  state = { hasError: false }

  static getDerivedStateFromError() {
    return { hasError: true }
  }

  render() {
    return this.state.hasError ? <p>Couldn’t load leaderboard.</p> : this.props.children
  }
}

type Ranking = { userId: string; name: string; imageUrl?: string | null; totalLb: number; isSelf: boolean; squatLb?: number; benchLb?: number; deadliftLb?: number }

function RankingAvatar({ row }: { row: Ranking }) {
  const [imageFailed, setImageFailed] = useState(false)
  const initials = row.name.split(/\s+/).filter(Boolean).slice(0, 2).map((part) => part[0]).join('').toUpperCase() || 'M'
  return <span className="grid size-8 shrink-0 place-items-center overflow-hidden rounded-full bg-muted text-xs font-bold">
    {row.imageUrl && !imageFailed
      ? <img src={row.imageUrl} alt="" className="size-full object-cover" onError={() => setImageFailed(true)} />
      : initials}
  </span>
}

function LeaderboardRows({ estimated, mult, unit }: { estimated: boolean; mult: number; unit: 'lb' | 'kg' }) {
  const rankings = useQuery(anyApi.thousandClub.leaderboard, { estimated }) as Ranking[] | undefined

  if (rankings === undefined) return <p>Loading leaderboard…</p>
  if (rankings.length === 0) return <p>No rankings yet.</p>
  return (
    <ol className="mt-3 grid gap-2">
      {rankings.map((row, index) => <li key={row.userId}>
        <a href={appHref(`/users/${encodeURIComponent(row.userId)}`)} aria-label={`View ${row.name}’s profile`}
          className="flex items-center justify-between gap-3 rounded-md hover:bg-muted/60">
          <div className="flex items-center gap-2">
            <span className="w-5 text-right">{index + 1}.</span>
            <RankingAvatar row={row} />
            <div>
              <span>{row.name}{row.isSelf ? ' (You)' : ''}</span>
              {row.squatLb != null && row.benchLb != null && row.deadliftLb != null && (
                <div className="text-xs text-muted-foreground">
                  S {Math.round(row.squatLb * mult)} · B {Math.round(row.benchLb * mult)} · D {Math.round(row.deadliftLb * mult)} {unit}
                </div>
              )}
            </div>
          </div>
          <span>{Math.round(row.totalLb * mult)} {unit}</span>
        </a>
      </li>)}
    </ol>
  )
}

export function ThousandClubSheet({
  open,
  onClose,
  unit = 'lb',
}: {
  open: boolean
  onClose: () => void
  unit?: 'lb' | 'kg'
}) {
  const [now] = useState(() => Date.now())
  const [estimated, setEstimated] = useState(() => {
    if (typeof window === 'undefined') return true
    return localStorage.getItem('FastGym.thousandClubEstimated') !== 'false'
  })

  const handleEstimatedChange = (checked: boolean) => {
    setEstimated(checked)
    try {
      localStorage.setItem('FastGym.thousandClubEstimated', String(checked))
    } catch (e) {
      void e
    }
  }

  const data = useQuery(
    anyApi.thousandClub.getMine,
    open ? {} : 'skip',
  ) as ThousandClubSummary | undefined

  const goalLb = data?.goalLb ?? 1000
  const totalLb = estimated ? data?.estimatedTotalLb ?? null : data?.recordedTotalLb ?? null

  const mult = unit === 'kg' ? 0.45359237 : 1
  const displayGoal = Math.round(goalLb * mult)
  const displayTotal = totalLb != null ? Math.round(totalLb * mult) : null

  // Ensure 3 lifts ordered squat, bench, deadlift
  const liftsOrder: ThousandClubLift[] = ['squat', 'bench', 'deadlift']
  const liftsMap = new Map((data?.lifts ?? []).map(l => [l.lift, l]))
  const lifts: ThousandClubLiftStats[] = liftsOrder.map(
    key =>
      liftsMap.get(key) ?? {
        lift: key,
        exerciseId: null,
        exerciseName: null,
        recordedLb: null,
        recordedReps: null,
        estimatedLb: null,
        volumeWeightLb: null,
        volumeReps: null,
      },
  )

  // Progress message matching iOS progressLabel
  let progressText: string
  let isCleared = false
  if (displayTotal != null) {
    const remaining = Math.max(0, displayGoal - displayTotal)
    if (remaining <= 0.05) {
      isCleared = true
      progressText = estimated
        ? `Estimated total clears the ${displayGoal} ${unit} club`
        : `You’re in the ${displayGoal} ${unit} club`
    } else {
      const percent = Math.min(100, Math.floor((displayTotal / displayGoal) * 100))
      progressText = `${remaining} ${unit} to go · ${percent}%`
    }
  } else {
    progressText = estimated
      ? 'Need logged sets for each lift to estimate a total.'
      : 'Need recorded sets for squat, bench, and deadlift.'
  }

  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="1000 club"
      description="Squat, bench press, and deadlift combined total towards 1000 lb."
      maxWidth="max-w-lg"
    >
      <div className="grid gap-5">
        {data === undefined ? (
          <div className="grid gap-3 py-4">
            <div className="mx-auto size-44 animate-pulse rounded-full bg-muted/60" />
            <div className="mx-auto h-4 w-48 animate-pulse rounded-md bg-muted/60" />
            <div className="mt-4 grid gap-2">
              {[1, 2, 3].map(i => (
                <div key={i} className="h-16 animate-pulse rounded-2xl bg-muted/60" />
              ))}
            </div>
          </div>
        ) : (
          <>
            {/* Hero Card matching iOS ThousandClubCell */}
            <div className="rounded-3xl border border-border bg-card p-5 shadow-xs">
              {/* Ring View */}
              <SegmentedRing
                lifts={lifts}
                goalLb={goalLb}
                totalLb={totalLb}
                estimated={estimated}
                displayTotal={displayTotal}
                displayGoal={displayGoal}
                unit={unit}
              />

              {/* Progress message below ring */}
              <p
                className={`mt-4 text-center text-sm font-semibold transition-colors ${
                  isCleared
                    ? 'text-amber-500 dark:text-amber-400'
                    : displayTotal != null
                      ? 'text-foreground'
                      : 'text-muted-foreground'
                }`}
              >
                {progressText}
              </p>

              {/* Recorded total note when estimated is ON */}
              {estimated &&
                data.recordedTotalLb != null &&
                data.recordedTotalLb > 0 &&
                data.recordedTotalLb !== data.estimatedTotalLb && (
                  <p className="mt-1 text-center text-xs text-muted-foreground">
                    Recorded total (heaviest lifts):{' '}
                    <span className="font-mono font-semibold tabular-nums text-foreground">
                      {Math.round(data.recordedTotalLb * mult)} {unit}
                    </span>
                  </p>
                )}

              {/* Big Three Lifts Stack */}
              <div className="mt-6 grid divide-y divide-border/60 border-t border-border/60">
                {lifts.map(lift => {
                  const conf = LIFT_CONFIG[lift.lift]
                  const rawVal = estimated ? lift.estimatedLb : lift.recordedLb
                  const displayVal = rawVal != null ? Math.round(rawVal * mult) : null
                  const detail = getLiftDetail(lift, estimated, unit, mult)

                  return (
                    <div
                      key={lift.lift}
                      className="flex items-center justify-between gap-3 py-3.5 first:pt-4 last:pb-4"
                    >
                      <div className="flex items-center gap-3 min-w-0">
                        <LiftIconBadge lift={lift.lift} color={conf.color} bg={conf.bg} />
                        <div className="grid min-w-0 gap-0.5">
                          <span className="text-sm font-semibold text-foreground">
                            {conf.title}
                          </span>
                          <div className="flex items-center gap-1.5 truncate text-xs text-muted-foreground">
                            <span className="truncate">{detail.exercise}</span>
                            {detail.source && (
                              <span className="shrink-0">· {detail.source}</span>
                            )}
                            {detail.timeAgo && (
                              <span className="shrink-0 rounded-full bg-muted/60 px-1.5 py-0.2 text-[10px] font-medium text-foreground">
                                {detail.timeAgo}
                              </span>
                            )}
                          </div>
                        </div>
                      </div>

                      <div className="shrink-0 text-right">
                        <div className="flex items-baseline justify-end gap-1 font-mono font-bold tabular-nums text-foreground">
                          <span className="text-base sm:text-lg">
                            {displayVal != null ? displayVal : '—'}
                          </span>
                          {displayVal != null && (
                            <span className="text-xs font-semibold text-muted-foreground">
                              {unit}
                            </span>
                          )}
                        </div>
                      </div>
                    </div>
                  )
                })}
              </div>

              {/* Estimated Switch Row with bulletproof native iOS styling */}
              <div className="border-t border-border/60 pt-4">
                <label className="flex cursor-pointer items-center justify-between gap-4">
                  <div className="grid gap-0.5">
                    <span className="text-sm font-semibold text-foreground">Estimated</span>
                    <span className="text-xs text-muted-foreground">
                      {estimated ? 'Epley 1RM across your history' : 'Heaviest bar weight lifted'}
                    </span>
                  </div>
                  <Switch.Root
                    className={`relative inline-flex h-7 w-12 shrink-0 cursor-pointer items-center rounded-full transition-colors duration-200 ease-in-out focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 ${
                      estimated
                        ? 'bg-amber-500'
                        : 'bg-zinc-300 dark:bg-zinc-700'
                    }`}
                    checked={estimated}
                    onCheckedChange={handleEstimatedChange}
                    aria-label="Estimated 1RM"
                  >
                    <Switch.Thumb
                      className={`pointer-events-none block size-5 rounded-full bg-white shadow-md ring-0 transition-transform duration-200 ease-in-out ${
                        estimated ? 'translate-x-6' : 'translate-x-1'
                      }`}
                    />
                  </Switch.Root>
                </label>
              </div>
            </div>

            {/* Progression Chart (iOS Total over time) */}
            <ProgressionChart
              points={data.historyPoints ?? []}
              goalLb={goalLb}
              mult={mult}
              unit={unit}
              estimated={estimated}
              now={now}
            />

            <section className="rounded-3xl border border-border bg-card p-5">
              <h3 className="font-semibold">Leaderboard</h3>
              <p className="text-xs text-muted-foreground">Rankings refresh hourly and include public profiles with all three lifts.</p>
              <LeaderboardErrorBoundary key={String(estimated)}>
                <LeaderboardRows estimated={estimated} mult={mult} unit={unit} />
              </LeaderboardErrorBoundary>
            </section>

            {/* iOS matching explanatory footer */}
            <p className="px-1 text-xs leading-relaxed text-muted-foreground">
              {estimated
                ? 'Estimated uses the same Epley 1RM as the exercise chart: the best set across your history and current workout, including true singles. It is never lower than your recorded bar weight.'
                : 'Recorded values use the heaviest bar weight you lifted for any reps, including sets in your current workout. Turn on Estimated for the chart’s 1RM.'}
            </p>
          </>
        )}
      </div>
    </SettingsModal>
  )
}
