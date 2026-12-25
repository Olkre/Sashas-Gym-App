import type { WeightUnit } from './weight-unit'
import { relativeDate } from './relative-date'
import { Fragment, useId, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type ReactNode } from 'react'

/**
 * "Previously" for lifts, ported from Fast Gym's HistoryChartView: one bar per
 * workout that scrolls sideways, a Reps/Weight/1RM switch, a "Current" glass bar
 * for this workout, and a caption for the picked bar.
 */
export type ChartSet = { reps: number; weight: number }
export type ChartSession = { id: string; date: Date | null; sets: ChartSet[]; current?: boolean }
type Axis = 'reps' | 'weight' | 'oneRepMax'
type Segment = { sets: ChartSet[]; height: number; colorIndex: number; isRecord: boolean; oneRepMax?: number }

const CHART_HEIGHT = 200
const BAR_WIDTH = 58
const SELECTED_GROWTH = 14
/** Each set is tinted glass on iOS; these are the colors that glass shows (session-editor.css). */
const STACK_COLORS = ['var(--ios-bar-1)', 'var(--ios-bar-2)', 'var(--ios-bar-3)', 'var(--ios-bar-4)']
const RECORD_COLOR = 'var(--ios-bar-record)'
/** iOS's tight, unbreakable gaps: "6 @ 135lb" stays on one line. */
const GAP = '\u00A0'
const HAIR = '\u2060\u200A\u2060'

const shortDate = (date: Date) => date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
const fmt = (value: number) => Number.isInteger(value) ? String(value) : value.toFixed(1)

/** Epley, as on iOS; a single rep is its own max. */
function estimatedOneRepMax(set: ChartSet) {
  if (set.weight <= 0 || set.reps <= 0) return 0
  return set.reps <= 1 ? set.weight : set.weight * (1 + set.reps / 30)
}

const relative = (date: Date | null) => date ? relativeDate(date) : ''

/** "6 @ 135 lb" with the "@" and unit muted, as SetSummary draws it. */
function SetText({ set, unit = 'lb' }: { set: ChartSet; unit?: string }) {
  if (set.weight <= 0) return <>{fmt(set.reps)}<span className="ios-chart-muted">{HAIR}{set.reps === 1 ? 'rep' : 'reps'}</span></>
  return <>{fmt(set.reps)}<span className="ios-chart-muted">{GAP}@{GAP}</span>{fmt(set.weight)}<span className="ios-chart-muted">{HAIR}{unit}</span></>
}

const isWorse = (a: ChartSet, b: ChartSet) => a.weight !== b.weight ? a.weight < b.weight : a.reps < b.reps

export function HistoryChart({ sessions, title = 'Previously', unit = 'lb' }: { sessions: ChartSession[]; title?: ReactNode; unit?: WeightUnit }) {
  const gradientId = useId()
  const hasWeight = sessions.some((session) => session.sets.some((set) => set.weight > 0))
  const [axis, setAxis] = useState<Axis>(hasWeight ? 'weight' : 'reps')
  const [selectedId, setSelectedId] = useState<string | null | undefined>(undefined)
  const selected = selectedId === undefined ? sessions[sessions.length - 1]?.id ?? null : selectedId
  const scroller = useRef<HTMLDivElement>(null)

  const value = (set: ChartSet) => axis === 'reps' ? Math.max(set.reps, 0) : axis === 'weight' ? Math.max(set.weight, 0) : estimatedOneRepMax(set)
  const bestOneRepMax = (sets: ChartSet[]) => sets.map((set) => ({ set, value: estimatedOneRepMax(set) })).filter((item) => item.value > 0).sort((a, b) => b.value - a.value)[0]

  const { bars, record, oneRepMaxRecord } = useMemo(() => {
    const all = sessions.flatMap((session) => session.sets.map((set) => ({ session, set })))
    const ranked = all.filter((item) => item.set.weight > 0)
    const best = ranked.reduce<typeof ranked[number] | undefined>((top, item) => !top || isWorse(top.set, item.set) ? item : top, undefined)
    let ormRecord: { session: ChartSession; set: ChartSet; value: number } | undefined
    for (const session of sessions) {
      const top = bestOneRepMax(session.sets)
      if (top && (!ormRecord || top.value > ormRecord.value + 0.001)) ormRecord = { session, ...top }
    }
    const maximum = Math.max(1, axis === 'reps'
      ? Math.max(0, ...sessions.map((session) => session.sets.reduce((sum, set) => sum + value(set), 0)))
      : Math.max(0, ...sessions.flatMap((session) => session.sets.map(value))))
    const isRecord = (session: ChartSession, set: ChartSet) => best?.session.id === session.id && best.set === set

    const result = sessions.map((session) => {
      if (axis === 'oneRepMax') {
        const top = bestOneRepMax(session.sets)
        const segments: Segment[] = top ? [{ sets: [top.set], height: Math.max(top.value / maximum * CHART_HEIGHT * 0.84, 1), colorIndex: 0, isRecord: ormRecord?.session.id === session.id, oneRepMax: top.value }] : []
        return { session, segments }
      }
      const raw: { sets: ChartSet[]; value: number; isRecord: boolean }[] = []
      if (axis === 'reps') {
        let used = false
        for (const set of [...session.sets].sort((a, b) => a.reps !== b.reps ? a.reps - b.reps : a.weight - b.weight)) {
          const marks = !used && isRecord(session, set)
          if (marks) used = true
          raw.push({ sets: [set], value: value(set), isRecord: marks })
        }
      } else {
        const weights = [...new Set(session.sets.filter((set) => set.weight > 0).map((set) => set.weight))].sort((a, b) => a - b)
        let previous = 0
        for (const weight of weights) {
          const step = weight - previous
          previous = weight
          if (step <= 0) continue
          const sets = session.sets.filter((set) => set.weight === weight).sort((a, b) => b.reps - a.reps)
          raw.push({ sets, value: step, isRecord: sets.some((set) => isRecord(session, set)) })
        }
      }
      const total = raw.reduce((sum, item) => sum + item.value, 0)
      if (total <= 0) return { session, segments: [] as Segment[] }
      const scaled = total / maximum * CHART_HEIGHT
      const totalHeight = axis === 'weight' ? scaled : Math.max(scaled, 1)
      return { session, segments: raw.map((item, index): Segment => ({ sets: item.sets, height: item.value / total * totalHeight, colorIndex: index, isRecord: item.isRecord })) }
    })
    return { bars: result, record: best, oneRepMaxRecord: ormRecord }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [sessions, axis])

  // Start on the newest workouts. The sheet may still be opening, so wait for a width.
  useLayoutEffect(() => {
    const element = scroller.current
    if (!element) return
    const toEnd = () => { element.scrollLeft = element.scrollWidth }
    toEnd()
    let width = element.clientWidth
    const observer = new ResizeObserver(() => { if (element.clientWidth !== width) { width = element.clientWidth; toEnd() } })
    observer.observe(element)
    return () => observer.disconnect()
  }, [sessions.length])

  const selectedSession = sessions.find((session) => session.id === selected)
  let caption: { title: string; detail: string; body: ReactNode } | null = null
  if (selectedSession) {
    const top = bestOneRepMax(selectedSession.sets)
    caption = {
      title: selectedSession.current ? 'Now' : selectedSession.date ? shortDate(selectedSession.date) : '',
      detail: selectedSession.current ? 'Current session' : relative(selectedSession.date),
      body: axis === 'oneRepMax'
        ? top ? <><span className="ios-chart-muted">≈ </span>{fmt(Math.round(top.value))}<span className="ios-chart-muted"> {unit} est. 1RM · from </span><SetText set={top.set} unit={unit} /></> : 'No weighted sets'
        : selectedSession.sets.map((set, index) => <Fragment key={index}>{index > 0 && <span className="ios-chart-muted">, </span>}<span className="ios-chart-set"><SetText set={set} unit={unit} /></span></Fragment>),
    }
  } else if (axis === 'oneRepMax' && oneRepMaxRecord) {
    caption = { title: 'Best estimated 1RM', detail: relative(oneRepMaxRecord.session.date), body: <><span className="ios-chart-muted">≈ </span>{fmt(Math.round(oneRepMaxRecord.value))}<span className="ios-chart-muted"> {unit} est. 1RM · from </span><SetText set={oneRepMaxRecord.set} unit={unit} /></> }
  } else if (record) {
    caption = { title: 'Personal record', detail: relative(record.session.date), body: <SetText set={record.set} unit={unit} /> }
  }

  const dots = axis === 'oneRepMax' ? bars.map((bar, index) => ({ index, height: bar.segments[0]?.height })).filter((dot) => dot.height != null) : []
  const columnX = (index: number) => {
    let x = 0
    for (let i = 0; i < index; i += 1) x += (bars[i].session.id === selected && axis !== 'oneRepMax' ? BAR_WIDTH + SELECTED_GROWTH : BAR_WIDTH) + 6
    const width = bars[index].session.id === selected && axis !== 'oneRepMax' ? BAR_WIDTH + SELECTED_GROWTH : BAR_WIDTH
    return x + width / 2
  }
  const trendPoints = dots.map((dot) => ({ x: columnX(dot.index), y: CHART_HEIGHT - dot.height! }))
  const trendPath = trendPoints.map((point, index) => {
    if (index === 0) return `M ${point.x} ${point.y}`
    const previous = trendPoints[index - 1]
    const middle = (previous.x + point.x) / 2
    return `C ${middle} ${previous.y}, ${middle} ${point.y}, ${point.x} ${point.y}`
  }).join(' ')

  return <section className="ios-chart" aria-label={`${typeof title === 'string' ? title : 'Previously'} chart`}>
    <header className="ios-chart-header">
      <h3 className="session-history-title">{title}</h3>
      <div className="ios-segment" role="radiogroup" aria-label="Chart axis">
        {([['reps', 'Reps'], ['weight', 'Weight'], ['oneRepMax', '1RM']] as const).map(([key, label]) =>
          <button type="button" key={key} role="radio" aria-checked={axis === key} className={axis === key ? 'is-selected' : ''} onClick={() => setAxis(key)}>{label}</button>)}
      </div>
    </header>
    <div className="ios-chart-scroll" ref={scroller} onClick={(event) => { if (!(event.target as Element).closest('.ios-bar')) setSelectedId(null) }}>
      <div className="ios-chart-bars">
        {dots.length > 1 && <svg className="ios-chart-trend" aria-hidden="true" width="100%" height={CHART_HEIGHT}>
                      <defs><linearGradient id={gradientId} x1="0" y1="0" x2="0" y2="1"><stop stopColor="rgb(54 133 250)" stopOpacity=".24" /><stop offset=".6" stopColor="rgb(54 133 250)" stopOpacity=".08" /><stop offset="1" stopColor="rgb(54 133 250)" stopOpacity="0" /></linearGradient></defs>
            <path d={`${trendPath} L ${trendPoints[trendPoints.length - 1].x} ${CHART_HEIGHT} L ${trendPoints[0].x} ${CHART_HEIGHT} Z`} fill={`url(#${gradientId})`} />
            <path d={trendPath} fill="none" stroke="rgb(54 133 250)" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round" />
        </svg>}
        {bars.map(({ session, segments }) => {
          const isSelected = session.id === selected
          const total = segments.reduce((sum, segment) => sum + segment.height, 0)
          let bottom = 0
          return <button type="button" key={session.id}
            className={`ios-bar${session.current ? ' is-current' : ''}${isSelected ? ' is-selected' : ''}${axis === 'oneRepMax' ? ' is-dot' : ''}`}
            aria-pressed={isSelected}
            aria-label={`${session.current ? 'Current session' : session.date ? shortDate(session.date) : ''}: ${session.sets.map((set) => `${set.reps} reps at ${fmt(set.weight)} ${unit}`).join(', ')}`}
            onClick={() => setSelectedId(isSelected ? null : session.id)}>
            <span className="ios-bar-column" style={{ height: CHART_HEIGHT }}>
              {axis === 'oneRepMax' && segments[0]
                ? <>
                  <span className="ios-bar-dot" style={{ bottom: segments[0].height - 10 }} />
                  <span className={`ios-bar-label is-above${segments[0].isRecord ? ' is-record' : ''}`} style={{ bottom: segments[0].height + 12 }}><span>{fmt(Math.round(segments[0].oneRepMax ?? 0))}<span className="ios-chart-muted"> {unit}</span></span></span>
                </>
                : <>
                  {total > 0 && <span className="ios-bar-fill" style={{ height: total }}>
                    {segments.map((segment, index) => {
                      const style = { bottom: bottom, height: segment.height, '--bar-color': session.current ? 'transparent' : segment.isRecord ? RECORD_COLOR : STACK_COLORS[Math.min(segment.colorIndex, STACK_COLORS.length - 1)] } as CSSProperties
                      bottom += segment.height
                      return <span key={index} className={`ios-bar-segment${segment.isRecord ? ' is-record' : ''}`} style={style} />
                    })}
                  </span>}
                  {(() => {
                    let base = 0
                    return segments.map((segment, index) => {
                      const top = base + segment.height
                      base = top
                      const fits = segment.height >= segment.sets.length * 14 + 8
                      if (fits) return <span key={index} className={`ios-bar-label${segment.isRecord ? ' is-record' : ''}`} style={{ top: CHART_HEIGHT - top + (axis === 'weight' ? 6 : 8) }}>
                        {segment.sets.map((set, i) => <span key={i}><SetText set={set} unit={unit} /></span>)}
                      </span>
                      if (index !== segments.length - 1 || segment.height <= 0) return null
                      const heaviest = segment.sets.reduce((a, b) => isWorse(a, b) ? b : a)
                      return <span key={index} className={`ios-bar-label is-above${axis === 'weight' ? '' : ' is-blue'}`} style={{ bottom: top + 4 }}><span><SetText set={heaviest} unit={unit} /></span></span>
                    })
                  })()}
                </>}
            </span>
            <span className="ios-bar-date">{session.current ? 'Current' : session.date ? shortDate(session.date) : ''}</span>
          </button>
        })}
      </div>
    </div>
    {caption && <div className="ios-chart-caption" aria-live="polite">
      <p><strong>{caption.title}</strong><span>{caption.detail}</span></p>
      <p className="ios-chart-caption-body">{caption.body}</p>
    </div>}
  </section>
}
