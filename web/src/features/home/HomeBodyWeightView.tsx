import { AppIcon } from '../../components/icons/AppIcon'
import { useId, useMemo, useState } from 'react'
import { useMutation } from 'convex/react'
import { anyApi } from 'convex/server'
import { Check, ChevronRight, Flame, Plus } from 'lucide-react'
import { BodyWeightSheet } from '../settings/BodyWeightSheet'
import { GlassChip, type WeightProgressData } from './HomeHighlightsStripView'

const api = anyApi
const DAY = 86400000
const BASELINE_DAYS = 4

type TrendDay = { date: number; weightLb: number; baselineLb: number }

function startOfDay(time: number) {
  const date = new Date(time)
  date.setHours(0, 0, 0, 0)
  return date.getTime()
}

function dayGap(from: number, to: number) {
  return Math.round((startOfDay(to) - startOfDay(from)) / DAY)
}

/** Port of iOS `BodyWeightTrend`: one value per day, a 7-day baseline, the weigh-in streak. */
function bodyWeightTrend(entries: Array<{ weightLb: number; recordedAt: number }>, now = Date.now()) {
  const byDay = new Map<number, number[]>()
  for (const entry of entries) {
    const key = startOfDay(entry.recordedAt)
    byDay.set(key, [...(byDay.get(key) ?? []), entry.weightLb])
  }
  const raw = [...byDay.entries()].map(([date, values]) => ({ date, weightLb: values.reduce((a, b) => a + b, 0) / values.length })).sort((a, b) => a.date - b.date)
  const days: TrendDay[] = []
  const counts: number[] = []
  let first = 0
  raw.forEach((day, index) => {
    while (dayGap(raw[first].date, day.date) > 6) first += 1
    const window = raw.slice(first, index + 1)
    days.push({ ...day, baselineLb: window.reduce((total, item) => total + item.weightLb, 0) / window.length })
    counts.push(window.length)
  })
  const today = startOfDay(now)
  const logged = new Set(raw.map((day) => day.date))
  const dayAt = (offset: number) => startOfDay(today - offset * DAY + DAY / 2)
  const loggedToday = logged.has(today)
  const lastWeek = [6, 5, 4, 3, 2, 1, 0].map((offset) => ({ date: dayAt(offset), done: logged.has(dayAt(offset)) }))
  let streak = 0
  for (let offset = loggedToday ? 0 : 1; logged.has(dayAt(offset)); offset += 1) streak += 1
  const latest = days.at(-1)
  const hasBaseline = (counts.at(-1) ?? 0) >= BASELINE_DAYS
  let weeklyChangeLb: number | null = null
  if (hasBaseline && latest) {
    let index = days.length - 1
    while (index >= 0 && dayGap(days[index].date, latest.date) < 7) index -= 1
    if (index >= 0 && dayGap(days[index].date, latest.date) <= 13 && counts[index] >= BASELINE_DAYS) weeklyChangeLb = latest.baselineLb - days[index].baselineLb
  }
  return {
    days, loggedToday, lastWeek, streak, hasBaseline, weeklyChangeLb,
    daysSinceLast: latest ? Math.max(0, dayGap(latest.date, today)) : null,
    changeSinceLastLb: days.length > 1 ? days[days.length - 1].weightLb - days[days.length - 2].weightLb : null,
    daysToBaseline: Math.max(0, BASELINE_DAYS - (counts.at(-1) ?? 0)),
  }
}

const lb = (value: number) => `${value.toFixed(1)} lb`
const signedLb = (value: number) => `${value > 0 ? '+' : value < 0 ? '−' : ''}${Math.abs(value).toFixed(1)} lb`

function Insight({ trend }: { trend: ReturnType<typeof bodyWeightTrend> }) {
  const latest = trend.days.at(-1)
  if (!latest) return <>Weigh in a few mornings a week. A 7-day baseline will smooth out the daily swings.</>
  if ((trend.daysSinceLast ?? 0) >= 4) return <>Step on the scale to pick your trend back up.</>
  if (trend.hasBaseline) {
    return <>Baseline {lb(latest.baselineLb)} · {trend.weeklyChangeLb == null ? '7-day average' : <b>{signedLb(trend.weeklyChangeLb)} this week</b>}</>
  }
  const nudge = trend.daysToBaseline > 0 ? `${trend.daysToBaseline} more this week for a baseline` : 'Keep going for a baseline'
  return <>{trend.changeSinceLastLb == null ? nudge : `${signedLb(trend.changeSinceLastLb)} since last weigh-in · ${nudge}`}</>
}

/** Catmull-Rom through the points, as cubic Béziers (BodyWeightSparkline.smoothPath). */
function smoothPath(points: Array<[number, number]>) {
  if (points.length === 0) return ''
  let path = `M${points[0][0].toFixed(1)},${points[0][1].toFixed(1)}`
  for (let index = 0; index < points.length - 1; index += 1) {
    const p0 = points[Math.max(0, index - 1)], p1 = points[index], p2 = points[index + 1], p3 = points[Math.min(points.length - 1, index + 2)]
    const c1 = [p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6]
    const c2 = [p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6]
    path += ` C${c1[0].toFixed(1)},${c1[1].toFixed(1)} ${c2[0].toFixed(1)},${c2[1].toFixed(1)} ${p2[0].toFixed(1)},${p2[1].toFixed(1)}`
  }
  return path
}

function Sparkline({ days, showsBaseline }: { days: TrendDay[]; showsBaseline: boolean }) {
  const width = 240, height = 40, inset = 6
  const id = useId().replace(/:/g, '')
  if (days.length < 2) {
    // A dashed placeholder wave, with a stub for a single weigh-in.
    return <svg className="hm-spark" viewBox={`0 0 ${width} ${height}`} preserveAspectRatio="none" aria-hidden="true">
      {days.length === 1 && <line className="stub" x1="4" x2="20" y1="20" y2="20" />}
      <path className="placeholder" d={`M${days.length ? 34 : 4},24 C70,30 110,28 150,20 S210,10 236,14`} />
    </svg>
  }
  const values = days.flatMap((day) => [day.weightLb, day.baselineLb])
  const low = Math.min(...values), high = Math.max(...values)
  const span = Math.max(high - low, 0.5)
  const first = days[0].date, duration = Math.max(days[days.length - 1].date - first, 1)
  const at = (date: number, value: number): [number, number] => [inset + (width - inset * 2) * (date - first) / duration, height - inset - (height - inset * 2) * (value - low) / span]
  const points = days.map((day) => at(day.date, showsBaseline ? day.baselineLb : day.weightLb))
  const line = smoothPath(points)
  const end = points[points.length - 1]
  return <svg className="hm-spark" viewBox={`0 0 ${width} ${height}`} preserveAspectRatio="none" aria-hidden="true">
    <defs>
      <linearGradient id={`${id}-fill`} x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor="var(--hm-accent)" stopOpacity=".22" /><stop offset="1" stopColor="var(--hm-accent)" stopOpacity="0" /></linearGradient>
      {/* The line draws in from the left (BodyWeightSparkline.playDrawIn). */}
      <clipPath id={`${id}-reveal`}><rect className="reveal" x="-4" y="-4" width={width + 8} height={height + 8} /></clipPath>
    </defs>
    <g clipPath={`url(#${id}-reveal)`}>
      <path className="area" fill={`url(#${id}-fill)`} d={`${line} L${end[0]},${height} L${points[0][0]},${height} Z`} />
      {showsBaseline && days.map((day) => { const [x, y] = at(day.date, day.weightLb); return <circle key={day.date} className="dot" cx={x} cy={y} r="1.6" /> })}
      <path className="line" d={line} vectorEffect="non-scaling-stroke" />
    </g>
    <circle className="halo" cx={end[0]} cy={end[1]} r="4" />
    <circle className="end" cx={end[0]} cy={end[1]} r="3" />
  </svg>
}

/** iOS `HomeBodyWeightView`: latest weigh-in, a smoothed sparkline, the week's
 * weigh-in dots and a glass "Log today" button. The card opens the tracker. */
export function HomeBodyWeightView({ progress, isGuest = false }: { progress: WeightProgressData | undefined; isGuest?: boolean }) {
  const addWeightEntry = useMutation(api.home.addWeightEntry)
  const [weight, setWeight] = useState('')
  const [logging, setLogging] = useState(false)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const [trackerOpen, setTrackerOpen] = useState(false)
  const trend = useMemo(() => bodyWeightTrend(progress?.entries ?? []), [progress?.entries])
  const latest = trend.days.at(-1)?.weightLb ?? progress?.latestWeightLb ?? null
  const loaded = progress !== undefined

  async function saveWeight() {
    const value = Number(weight.replace(',', '.'))
    if (!Number.isFinite(value) || value <= 0) { setError('Enter a valid weight.'); return }
    setSaving(true); setError('')
    try {
      await addWeightEntry({ weightLb: value, recordedAt: Date.now() })
      setWeight(''); setLogging(false)
    } catch (saveError) {
      setError(saveError instanceof Error ? saveError.message : 'Could not save weight.')
    } finally { setSaving(false) }
  }

  const when = trend.daysSinceLast == null ? null : trend.daysSinceLast === 0 ? 'Today' : trend.daysSinceLast === 1 ? 'Yesterday' : `${trend.daysSinceLast} days ago`
  return <section className="hm-card hm-weight" aria-label="Body weight">
    <button type="button" className="hm-weight-head hm-press" onClick={() => setTrackerOpen(true)} aria-label="Open body weight tracker">
      <GlassChip color="var(--hm-accent)"><AppIcon name="weight" size={13} /></GlassChip>
      <span className="hm-weight-title">Body weight</span>
      {when && <span className="hm-weight-when">{when}</span>}
      {trend.streak >= 2 && <span className="hm-weight-streak"><Flame size={11} fill="currentColor" strokeWidth={0} />{trend.streak}</span>}
      <ChevronRight className="hm-weight-chevron" size={16} strokeWidth={2.6} />
    </button>
    <div className="hm-weight-figures">
      <span className="hm-weight-value">{latest == null ? '—' : latest.toFixed(1)}{latest != null && <span className="hm-unit"> lb</span>}</span>
      <Sparkline key={trend.days.length > 1 ? 'trend' : 'empty'} days={trend.days.slice(-30)} showsBaseline={trend.hasBaseline} />
    </div>
    <p className="hm-weight-insight">{loaded ? <Insight trend={trend} /> : 'Loading…'}</p>
    {logging
      ? <form className="hm-weight-form" onSubmit={(event) => { event.preventDefault(); void saveWeight() }}>
        <input autoFocus name="weight" autoComplete="off" type="number" inputMode="decimal" min="1" step="0.1" value={weight} onChange={(event) => setWeight(event.target.value)} placeholder={latest == null ? 'Weight in lb' : latest.toFixed(1)} aria-label="Body weight in pounds" onKeyDown={(event) => { if (event.key === 'Escape') setLogging(false) }} />
        <button type="submit" className="hm-glass-btn is-tinted" disabled={saving || !weight}>{saving ? 'Saving…' : 'Save'}</button>
      </form>
      : <div className="hm-weight-footer">
        <div className="hm-weight-days" aria-label={`Weigh-ins this week: ${trend.lastWeek.filter((day) => day.done).length} of 7`}>
          {trend.lastWeek.map((day, index) => <span key={day.date} aria-hidden="true" className={`hm-weight-day${day.done ? ' is-done' : index === 6 ? ' is-today' : ''}`}>{new Date(day.date).toLocaleDateString(undefined, { weekday: 'narrow' })}</span>)}
        </div>
        {loaded && !isGuest && <button type="button" className="hm-glass-btn is-tinted" disabled={trend.loggedToday} onClick={() => setLogging(true)}>
          {trend.loggedToday ? <><Check size={12} strokeWidth={3} />Logged</> : <><Plus size={12} strokeWidth={3} />Log today</>}
        </button>}
      </div>}
    {error && <p className="hm-weight-error" role="alert">{error}</p>}
    <BodyWeightSheet open={trackerOpen} onClose={() => setTrackerOpen(false)} />
  </section>
}
