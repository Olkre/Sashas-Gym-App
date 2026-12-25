import { generatedExerciseIconUrl } from '../exercise-icon-url'
import { appHref } from '../app-paths'
import { useCallback, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { ArrowUpRight, ChevronRight, CirclePlus, Footprints, PersonStanding } from 'lucide-react'
import { BarbellIcon } from './AssistantActivityIcons'
import { barY, defineChart, group, lineY, text as chartText } from '@tanstack/charts'
import { scaleBand } from '@tanstack/charts/scales/band'
import { scaleLinear } from '@tanstack/charts/scales/linear'
import { scalePoint } from '@tanstack/charts/scales/point'
import { tooltip } from '@tanstack/charts/tooltip'
import { Chart } from '@tanstack/charts/react/tooltip'
import type { ChartScene } from '@tanstack/charts'
import BodySvg from './BodySvg'
import { resolveMuscleMapIds } from './muscle-usage-types'

export type ExerciseMuscle = {
  name: string
  activation?: number
  role?: 'primary' | 'secondary'
}

export type ExerciseBodyMapProps = {
  title: string
  muscles: ExerciseMuscle[]
  note?: string
}

export type ProgressPoint = {
  label: string
  value: number
  detail?: string
}

export type WorkoutChartSet = {
  weightLb: number
  reps: number
  kind?: 'warmup' | 'working'
  notes?: string
}

export type WorkoutChartSession = {
  label: string
  sets: WorkoutChartSet[]
}

export type ProgressChartProps = {
  title: string
  metric: string
  unit?: string
  chartType?: 'prs' | 'workouts' | 'working-weights'
  points?: ProgressPoint[]
  sessions?: WorkoutChartSession[]
  color?: string
}

export type ExerciseListItem = {
  id?: string
  name: string
  exerciseType?: string
  icon?: string
  activationPercent?: number
  lastUsedAt?: string | null
  usageInfo?: string
  totalSets?: number
  bestPerformance?: string
}

export type ExerciseListProps = {
  title: string
  muscle?: string
  items: ExerciseListItem[]
  onAddExercise?: (name: string) => void
  onSelectExercise?: (item: ExerciseListItem) => void
}

export type MuscleUsageItem = { name: string; sets: number; activation?: number }
type RawMuscleUsageItem = { name: string; sets?: number; directSets?: number; currentSets?: number; weightedSets?: number; activation?: number; activationWeightedSets?: number }
export type MuscleUsageProps = { title: string; period?: string; items?: RawMuscleUsageItem[]; muscles?: RawMuscleUsageItem[] }
export type WeeklyTargetItem = { name: string; currentSets: number; targetSets: number }
export type WeeklyTargetsProps = { title: string; period?: string; items: WeeklyTargetItem[] }

export type SessionOverviewExercise = {
  name: string
  sets?: number
  details?: string
  exerciseType?: string
  icon?: string
}
export type SessionOverviewProps = {
  title: string
  sessionId?: string
  id?: string
  date?: string
  duration?: string
  totalSets?: number
  exercises?: SessionOverviewExercise[]
  plannedBy?: string
  comments?: string
  interactive?: boolean
  onOpenSession?: (sessionId?: string) => void
  onAddExercise?: (name: string) => void
  exerciseActions?: (index: number) => ReactNode
}

const activeColor = 'var(--coach-accent, #1e1eff)'

/** Mirrors iOS SessionExerciseIcon.resolveDefaultIcon so web shows the same artwork. */
function resolveDefaultExerciseIcon(title: string, exerciseType?: string | null): string | null {
  const t = title.toLowerCase()
  if (t.includes('bench')) return 'ExerciseIcons/benchpress'
  if (t.includes('overhead extension') || t.includes('overhead')) return 'ExerciseIcons/tricepoverheadextension'
  if (t.includes('tricep') || t.includes('pushdown')) return 'ExerciseIcons/tricepoverheadextension'
  if (t.includes('lat pull') || t.includes('pulldown')) return 'ExerciseIcons/latpulldown'
  if (t.includes('barbell row')) return 'ExerciseIcons/barbellrow'
  if (t.includes('cable row') || t.includes('seated row')) return 'ExerciseIcons/cablerow'
  if (t.includes('cable lateral') || t.includes('lateral raise')) return 'ExerciseIcons/cablelateralraise'
  if (t.includes('cable')) return 'ExerciseIcons/cable'
  if (t.includes('face pull')) return 'ExerciseIcons/facepull'
  if (t.includes('pec deck') || t.includes('fly')) return 'ExerciseIcons/pecdeck'
  if (t.includes('dip')) return 'ExerciseIcons/dipstation'
  if (t.includes('curl')) return 'ExerciseIcons/hammercurl'
  if (t.includes('squat')) return 'ExerciseIcons/squat'
  if (t.includes('leg press')) return 'ExerciseIcons/legpress'
  if (t.includes('leg extension')) return 'ExerciseIcons/legextension'
  if (t.includes('leg curl') || t.includes('hamstring')) return 'ExerciseIcons/legcurl'
  if (t.includes('smith')) return 'ExerciseIcons/smithmachine'
  if (t.includes('barbell') || t.includes('deadlift')) return 'ExerciseIcons/barbell'
  if (t.includes('pull-up') || t.includes('chin-up')) return 'ExerciseIcons/pullupbar'
  if (t.includes('push-up') || t.includes('bodyweight')) return 'ExerciseIcons/bodyweight'
  if (t.includes('abs') || t.includes('crunch')) return 'ExerciseIcons/absmachine'
  if (t.includes('run') || t.includes('treadmill')) return 'figure.run'
  if (t.includes('walk')) return 'figure.walk'
  if (t.includes('cycle') || t.includes('bike')) return 'figure.outdoor.cycle'
  if (t.includes('machine')) return 'ExerciseIcons/machine'
  const type = exerciseType?.toLowerCase() ?? ''
  if (type === 'barbell') return 'ExerciseIcons/barbell'
  if (type === 'cable') return 'ExerciseIcons/cable'
  if (type === 'machine') return 'ExerciseIcons/machine'
  if (type === 'smith') return 'ExerciseIcons/smithmachine'
  if (type === 'calisthenics') return 'ExerciseIcons/bodyweight'
  if (type === 'cardio') return 'figure.run'
  return null
}

function resolveExerciseIconName(icon?: string | null, name?: string, exerciseType?: string | null): string | null {
  if (icon && icon.startsWith('ExerciseIcons/') && icon !== 'ExerciseIcons/cardio') return icon
  if (icon && !icon.startsWith('ExerciseIcons/')) return icon
  if (icon === 'ExerciseIcons/cardio') return icon
  return resolveDefaultExerciseIcon(name ?? '', exerciseType)
}

function exerciseIconAsset(iconName: string | null | undefined): string | null {
  const generated = generatedExerciseIconUrl(iconName)
  if (generated) return generated
  if (!iconName || !iconName.startsWith('ExerciseIcons/') || iconName === 'ExerciseIcons/cardio') return null
  const slug = iconName.split('/').pop()?.toLowerCase()
  if (!slug) return null
  return appHref(`/exercise-icons/${slug}.svg`)
}

function ExerciseGlyph({ icon, name, exerciseType }: { icon?: string | null; name: string; exerciseType?: string | null }) {
  const resolved = resolveExerciseIconName(icon, name, exerciseType)
  const asset = exerciseIconAsset(resolved)
  if (asset) {
    return <img src={asset} alt="" aria-hidden="true" width={22} height={22} style={{ width: 22, height: 22, objectFit: 'contain' }} />
  }
  const lowerName = name.toLowerCase()
  const lowerType = exerciseType?.toLowerCase() ?? ''
  const lowerResolved = resolved?.toLowerCase() ?? ''
  if (lowerType.includes('cardio') || lowerResolved.includes('run') || lowerResolved.includes('walk') || lowerResolved.includes('cycle') || /\b(run|walk|jog|bike|cycle)\b/.test(lowerName)) {
    return <Footprints size={17} strokeWidth={2.3} aria-hidden="true" />
  }
  if (lowerType.includes('calisthenics') || lowerType.includes('body') || lowerResolved.includes('bodyweight') || lowerResolved.includes('pullup') || name.includes('push-up') || name.includes('pull-up')) {
    return <PersonStanding size={17} strokeWidth={2.3} aria-hidden="true" />
  }
  return <BarbellIcon size={17} />
}

function lastUsedLabel(value?: string | null) {
  if (!value) return 'Not used yet'
  const iso = new Date(value)
  if (!Number.isNaN(iso.getTime())) {
    const startOfDay = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate())
    const days = Math.round((startOfDay(new Date()).getTime() - startOfDay(iso).getTime()) / 86400000)
    if (days <= 0) return 'Today'
    if (days === 1) return 'Yesterday'
    if (days < 7) return `${days} days ago`
    if (days <= 21) {
      const weeks = Math.floor(days / 7)
      return weeks === 1 ? '1 week ago' : `${weeks} weeks ago`
    }
    return iso.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
  }
  return value
}

function usageLabel(item: ExerciseListItem) {
  if (item.usageInfo && item.usageInfo.trim()) return item.usageInfo
  const last = lastUsedLabel(item.lastUsedAt)
  if (item.bestPerformance && item.bestPerformance.trim()) {
    return last === 'Not used yet' ? `Best: ${item.bestPerformance}` : `${last} · Best: ${item.bestPerformance}`
  }
  return last
}

/** Compact anatomy card designed to be rendered inline in AI/MCP answers. */
export function ExerciseBodyMap({ title, muscles, note }: ExerciseBodyMapProps) {
  const activeMuscles = useMemo(() => {
    const map = new Map<number, ExerciseMuscle>()
    for (const muscle of muscles) {
      for (const id of resolveMuscleMapIds(muscle.name)) {
        const current = map.get(id)
        if (!current || (muscle.activation ?? 0) > (current.activation ?? 0)) map.set(id, muscle)
      }
    }
    return map
  }, [muscles])

  return (
    <section className="mcp-ui-card mcp-plain mcp-body-map" aria-label={`${title} muscle map`}>
      <div className="mcp-body-map-content">
        <div className="mcp-body-diagram">
        <BodySvg
          width={280}
          height={220}
          defaultColor="var(--mcp-inactive, #dfe5ed)"
          getMuscleProps={(id) => {
            const muscle = activeMuscles.get(id)
            const intensity = Math.max(0, Math.min(1, (muscle?.activation ?? 0) / 100))
            return {
              fillOpacity: muscle ? 1 : 0.82,
              stroke: 'none',
              strokeWidth: 0,
              style: {
                fill: muscle ? `color-mix(in srgb, var(--coach-accent, #1e1eff) ${Math.max(28, intensity * 100)}%, #dbe3ef)` : 'var(--mcp-inactive, #dfe5ed)',
              },
            }
          }}
        />
        </div>
      </div>
    </section>
  )
}

/** Exercise library card designed to be rendered inline in AI/MCP answers. */
export function ExerciseList({ title, items, onAddExercise, onSelectExercise }: ExerciseListProps) {
  return (
    <section className="mcp-ui-card mcp-exercise-list" aria-label={title}>
      <div className="mcp-ui-heading">
        <h4>{title}</h4>
      </div>
      <div className="mcp-exercise-items">
        {items.map((item) => {
          const key = item.id ?? item.name
          const body = <>
            <span className="mcp-exercise-icon"><ExerciseGlyph icon={item.icon} name={item.name} exerciseType={item.exerciseType} /></span>
            <div className="mcp-exercise-copy">
              <strong>{item.name}{typeof item.activationPercent === 'number' && item.activationPercent >= 50 && <em className="mcp-exercise-activation">{Math.round(item.activationPercent)}%</em>}</strong>
              <span>{usageLabel(item)}</span>
            </div>
          </>
          return <div className="mcp-exercise-item mcp-press" key={key}>
            {onSelectExercise
              ? <button className="mcp-exercise-main" type="button" onClick={() => onSelectExercise(item)} aria-label={`Open ${item.name}`}>{body}</button>
              : body}
            {onAddExercise
              ? <button className="mcp-exercise-add-icon" type="button" onClick={() => onAddExercise(item.name)} aria-label={`Add ${item.name} to workout`}><CirclePlus size={20} aria-hidden="true" /></button>
              : onSelectExercise
                ? <span className="mcp-exercise-chevron" aria-hidden="true">›</span>
                : null}
          </div>
        })}
      </div>
    </section>
  )
}

/** Horizontal bar rows for muscle volume returned by an MCP tool. */
export function MuscleUsage({ title, period, items, muscles }: MuscleUsageProps) {
  // Coach sometimes copies field names straight from sgym_muscle_overview
  // (directSets/weightedSets), so accept those as well as sets.
  const normalized: MuscleUsageItem[] = (items && items.length ? items : muscles ?? []).map((muscle) => ({
    name: muscle.name,
    sets: Math.max(0, Math.round(muscle.sets ?? muscle.directSets ?? muscle.currentSets ?? muscle.weightedSets ?? muscle.activationWeightedSets ?? 0)),
    activation: muscle.activation ?? muscle.activationWeightedSets ?? muscle.weightedSets,
  }))
  const maxSets = Math.max(1, ...normalized.map((item) => item.sets))
  return <section className="mcp-ui-card mcp-plain mcp-usage-card" aria-label={title}>
    <div className="mcp-ui-heading"><h4>{title}</h4>{period && <span className="mcp-ui-period">{period}</span>}</div>
    <div className="mcp-usage-items">{normalized.map((item) => <div className="mcp-usage-row" key={item.name}>
      <div><strong>{item.name}</strong><span>{item.sets} {item.sets === 1 ? 'set' : 'sets'}</span></div>
      <div className="mcp-usage-track"><span style={{ width: `${Math.max(0, Math.min(100, (item.sets / maxSets) * 100))}%` }} /></div>
    </div>)}</div>
  </section>
}

/** Segmented progress bar matching the native Swift weekly-target card. */
function SegmentedBar({ ratio, segments = 12 }: { ratio: number; segments?: number }) {
  const clamped = Math.max(0, Math.min(1, ratio))
  const filled = Math.round(clamped * segments)
  const tone = clamped >= 1 ? 'complete' : clamped >= 0.5 ? 'mid' : 'low'
  return <div className={`mcp-segments ${tone}`} aria-hidden="true">
    {Array.from({ length: segments }, (_, index) => <span key={index} className={index < filled ? 'on' : ''} />)}
  </div>
}

/** Goal progress grid matching the native Swift coach card, laid out without horizontal scrolling on Web. */
export function WeeklyTargets({ title, period, items }: WeeklyTargetsProps) {
  return <section className="mcp-ui-card mcp-targets-card" aria-label={title}>
    <div className="mcp-targets-header"><h4>{title}</h4></div>
    {period && <p className="mcp-ui-note">{period}</p>}
    {items.length === 0
      ? <p className="mcp-ui-note">No weekly targets specified.</p>
      : <div className="mcp-target-grid">{items.map((item) => {
          const ratio = item.targetSets > 0 ? item.currentSets / item.targetSets : 0
          return <div className="mcp-target-card" key={item.name}>
            <div className="mcp-target-card-head"><strong>{item.name}</strong><span>{item.currentSets}/{item.targetSets}</span></div>
            <SegmentedBar ratio={ratio} segments={8} />
          </div>
        })}</div>}
  </section>
}

/** Replay the supplied digit pop-in only when the displayed value changes. */
function TooltipNumber({ value }: { value: string }) {
  return <span className="t-digit-group is-animating" key={value} aria-label={value}>
    {Array.from(value).map((digit, index) => <span
      key={index}
      className={`${/\d/.test(digit) ? 't-digit' : 't-digit-static'}${digit === '@' || /[a-z]/i.test(digit) ? ' t-digit-muted' : ''}`}
      data-stagger={Math.min(index, 2)}
      aria-hidden="true"
    >{digit === ' ' ? '\u00a0' : digit}</span>)}
  </span>
}

function TrophyIcon() {
  return <svg width="18" height="16" viewBox="0 0 18 16" fill="none" aria-hidden="true">
    <path d="M12.5 0H5.5C4.67188 0 3.99687 0.68125 4.02812 1.50625C4.03437 1.67188 4.04063 1.8375 4.05 2H.75C.334375 2 0 2.33437 0 2.75C0 5.64375 1.04688 7.65625 2.45312 9.02188C3.8375 10.3688 5.525 11.0469 6.76875 11.3906C7.5 11.5938 8 12.2031 8 12.8156C8 13.4688 7.46875 14 6.81563 14H6C5.44687 14 5 14.4469 5 15C5 15.5531 5.44687 16 6 16H12C12.5531 16 13 15.5531 13 15C13 14.4469 12.5531 14 12 14H11.1844C10.5312 14 10 13.4688 10 12.8156C10 12.2031 10.4969 11.5906 11.2312 11.3906C12.4781 11.0469 14.1656 10.3688 15.55 9.02188C16.9531 7.65625 18 5.64375 18 2.75C18 2.33437 17.6656 2 17.25 2H13.95C13.9594 1.8375 13.9656 1.675 13.9719 1.50625C14.0031 0.68125 13.3281 0 12.5 0ZM1.52813 3.5H4.16563C4.45 6.31562 5.07812 8.19688 5.7875 9.45625C5.00937 9.1125 4.2 8.62813 3.5 7.94688C2.5 6.975 1.6875 5.57188 1.53125 3.5H1.52813ZM14.5031 7.94688C13.8031 8.62813 12.9937 9.1125 12.2156 9.45625C12.925 8.19688 13.5531 6.31562 13.8375 3.5H16.475C16.3156 5.57188 15.5031 6.975 14.5063 7.94688H14.5031Z" fill="currentColor" />
  </svg>
}

/** One column per workout, with weight tiers rather than summed loads. */
export function WorkingWeightChart({ title, metric, sessions = [], unit = 'lb' }: ProgressChartProps) {
  const data = useMemo(() => {
    const validSessions = sessions.map((session, index) => ({
      ...session, id: `session-${index}`,
      sets: (session.sets ?? []).filter((set) => Number.isFinite(set.weightLb) && set.weightLb > 0 && Number.isFinite(set.reps)),
    }))
    const maximum = Math.max(1, ...validSessions.flatMap((session) => session.sets.map((set) => set.weightLb)))
    const bestReps = Math.max(0, ...validSessions.flatMap((session) => session.sets.filter((set) => set.weightLb === maximum).map((set) => set.reps)))
    const workingColors = ['#315ed8', '#3e6fe0', '#4d7fe7', '#5c8fea', '#6d9fed', '#7eaff0', '#91bdf3', '#a4cbf5']
    const warmupColors = ['#77a0f0', '#83aaf2', '#90b4f4', '#9dbef5', '#aac8f7', '#b7d1f8', '#c4dbfa', '#d1e4fb']
    let highlighted = false
    return validSessions.flatMap((session, sessionIndex) => {
      const weights = [...new Set(session.sets.map((set) => set.weightLb))].sort((a, b) => a - b)
      return weights.map((weight, tier) => {
        const sets = session.sets.filter((set) => set.weightLb === weight)
        const reps = Math.max(...sets.map((set) => set.reps))
        const start = weights[tier - 1] ?? 0
        const top = tier === weights.length - 1
        const best = !highlighted && weight === maximum && reps === bestReps
        if (best) highlighted = true
        const warmup = sets.every((set) => set.kind === 'warmup')
        const short = (weight - start) / maximum < .12
        return {
          id: `${session.id}-${tier}`, session: session.id, date: session.label,
          start, weight, reps, sets, best, top, short,
          fill: best ? '#ffc15b' : warmup ? warmupColors[tier % warmupColors.length]! : workingColors[tier % workingColors.length]!,
          label: `${reps}@${weight}${unit}${sets.length > 1 ? ` ×${sets.length}` : ''}`,
          showLabel: !short || top,
        }
      })
    })
  }, [sessions, unit])
  const [activePoint, setActivePoint] = useState<{ id: string; x: number } | null>(null)
  const [geometry, setGeometry] = useState<{ id: string; left: number; top: number; width: number; height: number }[]>([])
  const [detailsWidth, setDetailsWidth] = useState(150)
  const detailsContentRef = useRef<HTMLDivElement>(null)
  const activeRow = data.find((item) => item.id === activePoint?.id)
  useLayoutEffect(() => {
    const content = detailsContentRef.current
    if (!activeRow || !content) return
    setDetailsWidth(Math.min(228, Math.ceil((content.getBoundingClientRect().width + 16) * 1.2)))
  }, [activeRow?.id, activeRow?.date, activeRow?.reps, activeRow?.weight, unit])
  const positionLayers = useCallback(({ scene }: { scene: ChartScene }) => {
    const x = scene.scales.x
    const y = scene.scales.y
    if (!x || !y) return
    const width = Math.min(56, x.bandwidth)
    const next = data.map((row) => ({
      id: row.id,
      left: x.map(row.session) - width / 2,
      top: y.map(row.weight), width,
      height: Math.max(1, y.map(0) - y.map(row.weight)),
    }))
    setGeometry((previous) => JSON.stringify(previous) === JSON.stringify(next) ? previous : next)
  }, [data])
  const definition = useMemo(() => defineChart({
    marks: [
      // Keep stationary hit targets while the visible weight layers slide out.
      barY(data, {
        x: 'session', y1: 'start', y2: 'weight', key: 'id',
        fill: (row) => row.fill, fillOpacity: 0,
        maxThickness: 56,
      }),
    ],
    scales: {
      x: { scale: () => scaleBand<string>().padding(.02), axis: { line: false, ticks: { size: 0, format: (value) => data.find((row) => row.session === value)?.date ?? String(value) }, tickLabels: { fontSize: 11 } } },
      y: { scale: () => scaleLinear().domain([0, Math.max(1, ...data.map((row) => row.weight)) * 1.5]), axis: false },
    },
    focus: 'nearest',
    focusRing: false,
  }), [data])
  const chartWidth = Math.max(320, sessions.length * 68)
  const scrollRef = useRef<HTMLDivElement>(null)
  useLayoutEffect(() => {
    // Start with the latest workouts, including when streamed data arrives.
    const scroller = scrollRef.current
    if (scroller) scroller.scrollLeft = scroller.scrollWidth
  }, [chartWidth, data.length])
  return <section className="mcp-ui-card mcp-plain mcp-working-weights" aria-label={`${title} working weights`}>
    <div className="mcp-ui-heading"><h4>{title}</h4></div>
    {data.length ? <div className="mcp-working-weights-scroll" ref={scrollRef}>
      <div className="mcp-working-weights-stage" style={{ width: chartWidth }}>
      <Chart className="mcp-chart-host mcp-working-weights-chart" style={{ width: chartWidth, minWidth: chartWidth }} height={290} definition={definition}
        onRender={positionLayers}
        onFocusChange={(point) => setActivePoint(point ? { id: point.datum.id, x: point.x } : null)}
        ariaLabel={data.map((row) => `${row.date}: ${row.sets.map((set) => `${set.reps} reps at ${set.weightLb} ${unit}`).join(', ')}`).join('; ')}
        />
      <div className="mcp-weight-layers" aria-hidden="true">
        {[...data].reverse().map((row) => {
          const box = geometry.find((item) => item.id === row.id)
          if (!box) return null
          return <div key={row.id} className={`mcp-weight-layer${activePoint?.id === row.id ? ' is-active' : ''}`}
            style={{ left: box.left, top: box.top, width: box.width, height: box.height, backgroundColor: row.fill }}>
            {row.showLabel && <span className={`mcp-weight-layer-label${row.short ? ' is-above' : ''}${row.best ? ' is-best' : ''}`}>
              {row.reps}<span className="mcp-weight-label-muted">@</span>{row.weight}<span className="mcp-weight-label-muted">{unit}</span>{row.sets.length > 1 && ` ×${row.sets.length}`}
            </span>}
          </div>
        })}
      </div>
      {activeRow && activePoint && <div className="mcp-weight-details" role="status" style={{
        left: Math.min(Math.max(activePoint.x, detailsWidth / 2 + 4), chartWidth - detailsWidth / 2 - 4),
        width: detailsWidth,
      }}>
        <div className="mcp-weight-details-content" ref={detailsContentRef}>
          <strong>{activeRow.date}</strong>
          <b><TooltipNumber key={`${activeRow.id}-${activeRow.reps}-${activeRow.weight}`} value={`${activeRow.reps}@${activeRow.weight}${unit}`} /></b>
        </div>
        {activeRow.best && <small className="mcp-best-set-badge"><TrophyIcon /> Best set</small>}
      </div>}
      </div>
    </div> : <p className="mcp-ui-note">No weighted sets to display.</p>}
  </section>
}

export function ProgressChart(props: ProgressChartProps) {
  return props.chartType === 'working-weights' ? <WorkingWeightChart {...props} /> : <StandardProgressChart {...props} />
}

/** Interactive TanStack charts for exercise records and logged workouts. */
function StandardProgressChart({ title, metric, unit = 'lb', chartType = 'prs', points = [], sessions = [], color = activeColor }: ProgressChartProps) {
  const recordData = useMemo(() => points.map((point, index) => {
    const previous = index > 0 ? points[index - 1]!.value : 0
    return {
      ...point,
      id: `${index}-${point.label}`,
      hasPrevious: index > 0,
      start: previous,
      end: point.value,
      change: point.value - previous,
    }
  }), [points])
  const workoutData = useMemo(() => sessions.flatMap((session, sessionIndex) => session.sets.map((set, setIndex) => ({
    ...set,
    id: `${sessionIndex}-${setIndex}`,
    session: session.label,
    setNumber: setIndex + 1,
    setSeries: `Set ${setIndex + 1}`,
    kind: set.kind ?? 'working',
  }))), [sessions])
  const recordsDefinition = useMemo(() => defineChart({
    marks: [
      lineY(recordData, {
        x: 'label',
        y: 'value',
        stroke: color,
        strokeWidth: 2.5,
        points: true,
      }),
    ],
    scales: {
      x: {
        scale: () => scalePoint<string>().padding(0.2),
        axis: {
          line: false,
          ticks: { size: 0, count: Math.min(recordData.length, 6) },
          tickLabels: { fontSize: 10, opacity: 0.65, thin: { priority: 'ends', minGap: 14 } },
        },
      },
      y: {
        scale: scaleLinear,
        nice: true,
        grid: { stroke: 'var(--coach-hairline)', strokeOpacity: 0.8 },
        axis: {
          line: false,
          ticks: { size: 0, count: 3, format: (value) => unit ? `${value} ${unit}` : String(value) },
          tickLabels: { fontSize: 10, opacity: 0.65 },
        },
      },
    },
    focus: 'nearest-x',
    tooltip: { use: tooltip, anchor: 'pointer', placement: ['top-right', 'top-left', 'bottom-right', 'bottom-left'], offset: 14, motion: false },
  }), [color, recordData, unit])
  const workoutsDefinition = useMemo(() => defineChart({
    marks: [
      barY(workoutData, {
        x: 'session',
        y: 'weightLb',
        z: 'setSeries',
        color: 'kind',
        layout: group({ padding: 0.12 }),
        radius: 3,
        maxThickness: 18,
      }),
    ],
    scales: {
      x: {
        scale: () => scaleBand<string>().padding(0.28),
        axis: {
          line: false,
          ticks: { size: 0, count: Math.min(sessions.length, 6) },
          tickLabels: { fontSize: 10, opacity: 0.65, thin: { priority: 'ends', minGap: 14 } },
        },
      },
      y: {
        scale: scaleLinear,
        nice: true,
        grid: { stroke: 'var(--coach-hairline)', strokeOpacity: 0.8 },
        axis: {
          line: false,
          ticks: { size: 0, count: 3, format: (value) => unit ? `${value} ${unit}` : String(value) },
          tickLabels: { fontSize: 10, opacity: 0.65 },
        },
      },
    },
    color: { domain: ['warmup', 'working'], range: ['#98a3b2', color] },
    focus: 'nearest-x',
    tooltip: { use: tooltip, anchor: 'pointer', placement: ['top-right', 'top-left', 'bottom-right', 'bottom-left'], offset: 14, motion: false },
  }), [color, sessions.length, unit, workoutData])

  const formatLoad = (value: number) => `${Number.isInteger(value) ? value : value.toFixed(1)}${unit ? ` ${unit}` : ''}`
  const isWorkoutChart = chartType === 'workouts'
  const latestRecord = points.at(-1)

  return (
    <section className="mcp-ui-card mcp-plain mcp-progress-chart" aria-label={`${title} ${isWorkoutChart ? 'workout' : 'PR'} chart`}>
      <div className="mcp-ui-heading">
        <h4>{title}</h4>
        <div className="mcp-chart-value"><strong>{isWorkoutChart ? `${sessions.length} sessions` : latestRecord ? formatLoad(latestRecord.value) : '—'}</strong></div>
      </div>
      {isWorkoutChart ? <Chart
        className="mcp-chart-host"
        definition={workoutsDefinition}
        height={170}
        ariaLabel={`${metric}: ${workoutData.map((set) => `${set.session}, ${set.kind} set ${set.setNumber}, ${formatLoad(set.weightLb)} for ${set.reps} reps`).join('; ')}`}
        renderTooltipBody={({ primaryPoint, points: hoveredPoints }) => {
          const set = (primaryPoint?.datum ?? hoveredPoints[0]?.datum) as (typeof workoutData)[number] | undefined
          if (!set) return null
          return <div className="mcp-chart-tooltip">
            <div className="mcp-chart-tooltip-head"><strong key={set.session} className="mcp-tooltip-label">{set.session}</strong><b><TooltipNumber value={formatLoad(set.weightLb)} /></b></div>
            <small key={set.id} className="mcp-tooltip-label">{set.kind === 'warmup' ? 'Warm-up' : 'Working'} set {set.setNumber} · <TooltipNumber value={String(set.reps)} /> reps{set.notes ? ` · ${set.notes}` : ''}</small>
          </div>
        }}
      /> : <Chart
        className="mcp-chart-host"
        definition={recordsDefinition}
        height={170}
        ariaLabel={`${metric}: ${points.map((point) => `${point.label} ${formatLoad(point.value)}`).join(', ')}`}
        renderTooltipBody={({ primaryPoint, points: hoveredPoints }) => {
          const point = (primaryPoint?.datum ?? hoveredPoints[0]?.datum) as (typeof recordData)[number] | undefined
          if (!point) return null
          const changeLabel = point.change > 0 ? `+${formatLoad(point.change)}` : formatLoad(point.change)
          return <div className="mcp-chart-tooltip">
            <div className="mcp-chart-tooltip-head"><strong key={point.label} className="mcp-tooltip-label">{point.label}</strong><b><TooltipNumber value={formatLoad(point.value)} /></b></div>
            {point.detail && <small key={point.detail} className="mcp-tooltip-label">{point.detail}</small>}
            {point.hasPrevious && point.change > 0 && <small><TooltipNumber value={changeLabel} /> PR</small>}
          </div>
        }}
      />}
      {isWorkoutChart && <div className="mcp-chart-legend" aria-label="Set types">
        <span><i className="is-warmup" />Warm-up</span><span><i className="is-working" />Working</span>
      </div>}
    </section>
  )
}

/** Workout overview card matching the native Swift coach block. */
export function SessionOverview({ title, sessionId, id, date, duration, exercises = [], plannedBy, comments, interactive = true, onOpenSession, onAddExercise, exerciseActions }: SessionOverviewProps) {
  const resolvedId = sessionId ?? id
  const trimmedDuration = duration?.trim()
  const showDuration = !!trimmedDuration && !['—', '-', '0m'].includes(trimmedDuration)
  const dateLine = [date?.trim() || null, showDuration ? trimmedDuration : null].filter(Boolean).join(' · ')
  const open = () => onOpenSession?.(resolvedId)
  const header = <div className="mcp-session-header-content">
    <div className="mcp-session-title">
      {plannedBy && <span className="mcp-session-planner">Planned by {plannedBy}</span>}
      <h4>{title || 'Session overview'}</h4>
    </div>
    <span className="mcp-session-topright">{dateLine && <span className="mcp-session-date">{dateLine}</span>}{interactive && <ChevronRight size={15} aria-hidden="true" className="mcp-session-chevron" />}</span>
  </div>
  return (
    <section className="mcp-ui-card mcp-session-card" aria-label={title || 'Session overview'}>
      {interactive ? <button className="mcp-session-header" type="button" onClick={open} aria-label={`Open ${title || 'workout'}`}>{header}</button> : <div className="mcp-session-header">{header}</div>}
      {exercises.length > 0 && <div className="mcp-session-exercises">
        {exercises.map((exercise, index) => <div className="mcp-session-row" key={`${exercise.name}-${exercise.details ?? ''}`}>
          {interactive ? <button className="mcp-session-row-main mcp-press" type="button" onClick={open} aria-label={`Open ${exercise.name}`}>
            <span className="mcp-exercise-icon"><ExerciseGlyph icon={exercise.icon} name={exercise.name} exerciseType={exercise.exerciseType} /></span>
            <span className="mcp-exercise-copy"><strong>{exercise.name}</strong>{exercise.details && <ExerciseSetDetails details={exercise.details} />}</span>
          </button> : <div className="mcp-session-row-main">
            <span className="mcp-exercise-icon"><ExerciseGlyph icon={exercise.icon} name={exercise.name} exerciseType={exercise.exerciseType} /></span>
            <span className="mcp-exercise-copy"><strong>{exercise.name}</strong>{exercise.details && <ExerciseSetDetails details={exercise.details} />}</span>
          </div>}
          {exerciseActions?.(index)}
          {onAddExercise && <button className="mcp-exercise-add-icon" type="button" onClick={(event) => { event.stopPropagation(); onAddExercise(exercise.name) }} aria-label={`Add ${exercise.name} to workout`}><CirclePlus size={20} aria-hidden="true" /></button>}
        </div>)}
      </div>}
      {comments && <p className="mcp-session-comments">{comments}</p>}
      {interactive && <button className="mcp-session-open" type="button" onClick={open}>Open Workout <ArrowUpRight size={11} aria-hidden="true" /></button>}
    </section>
  )
}

function ExerciseSetDetails({ details }: { details: string }) {
  const parts = details.split(/(\d+(?:\.\d+)?)/g)
  return (
    <span className="mcp-exercise-details">
      {parts.map((part, index) => /\d/.test(part)
        ? <span className="mcp-exercise-digit" key={`${part}-${index}`}>{part}</span>
        : part)}
    </span>
  )
}
