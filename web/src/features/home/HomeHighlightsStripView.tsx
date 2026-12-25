import { useState, type CSSProperties, type ReactNode } from 'react'
import { AppIcon } from '../../components/icons/AppIcon'
import { cn } from '../../lib/utils'
import { getWeekStart, type CalendarSummary } from './HomeWeekCalendarView'

export type WeightProgressData = {
  latestWeightLb: number | null
  changeFromStartLb: number | null
  entries?: Array<{ id: string; weightLb: number; recordedAt: number }>
}

/** iOS `.numericText()`: a changed number pushes in from below (up) or above (down). */
export function RollingNumber({ value, children }: { value: number; children?: ReactNode }) {
  const [shown, setShown] = useState({ value, direction: '' })
  if (shown.value !== value) setShown({ value, direction: value > shown.value ? 'is-up' : 'is-down' })
  return <span className="hm-roll"><span key={value} className={shown.direction}>{children ?? value}</span></span>
}

/** A tinted glass circle behind a small icon; the weekly chip rings itself with progress. */
export function GlassChip({ color, progress, children }: { color: string; progress?: number; children: ReactNode }) {
  const ring = progress != null
  const circumference = 2 * Math.PI * 11.75
  return <span className={cn('hm-chip', ring && 'has-ring')} style={{ '--chip': color } as CSSProperties} aria-hidden="true">
    {ring && <svg className="hm-chip-ring" viewBox="0 0 26 26">
      <circle className="track" cx="13" cy="13" r="11.75" />
      <circle className="fill" cx="13" cy="13" r="11.75" strokeDasharray={circumference} strokeDashoffset={circumference * (1 - Math.max(0, Math.min(1, progress)))} />
    </svg>}
    {children}
  </span>
}

function Metric({ label, value, unit, chip }: { label: string; value: number; unit: string; chip: ReactNode }) {
  return <div className="hm-metric" role="group" aria-label={`${label}, ${value}${unit}`}>
    <div className="hm-metric-head">{chip}<span className="hm-metric-label">{label}</span></div>
    <span className="hm-metric-value" aria-hidden="true"><RollingNumber value={value} />{unit}</span>
  </div>
}

/** iOS `HomeHighlightsStripView`: streak, lifts this month, and this week against a five-workout goal. */
export function HomeHighlightsStrip({ calendar, monthAnchor }: { calendar: CalendarSummary | undefined; monthAnchor?: number }) {
  const now = new Date()
  const anchor = monthAnchor == null ? now : new Date(monthAnchor)
  const weeklyGoal = 5
  const weekStart = getWeekStart(now)
  const weekEnd = weekStart + 7 * 86400000
  let monthCount = 0
  let weekCount = 0
  for (const item of calendar?.sessions ?? []) {
    const [year, month] = item.date.split('-').map(Number)
    if (year === anchor.getFullYear() && month === anchor.getMonth() + 1) monthCount += item.count
    const time = new Date(`${item.date}T00:00:00`).getTime()
    if (time >= weekStart && time < weekEnd) weekCount += item.count
  }
  const streak = calendar?.streak ?? 0
  const isCurrentMonth = anchor.getFullYear() === now.getFullYear() && anchor.getMonth() === now.getMonth()
  return <section className="hm-highlights" aria-label="Highlights">
    <Metric label="Streak" value={streak} unit={streak === 1 ? ' day' : ' days'} chip={<GlassChip color="#ff5a1f"><AppIcon name="flame" size={15} /></GlassChip>} />
    <Metric label={isCurrentMonth ? 'This month' : anchor.toLocaleDateString(undefined, { month: 'long' })} value={monthCount} unit={monthCount === 1 ? ' lift' : ' lifts'} chip={<GlassChip color="var(--hm-blue)"><AppIcon name="training" size={15} /></GlassChip>} />
    <Metric label="Weekly" value={weekCount} unit={`/${weeklyGoal}`} chip={<GlassChip color="#38bd61" progress={weekCount / weeklyGoal}><AppIcon name="finishFlag" size={13} /></GlassChip>} />
  </section>
}
