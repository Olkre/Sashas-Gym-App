import { useMemo, useRef, useState } from 'react'
import { ArrowLeft, ArrowRight, ChevronDown } from 'lucide-react'
import { AppIcon } from '../../components/icons/AppIcon'
import {
  RoundedDrawer,
  RoundedDrawerBody,
  RoundedDrawerClose,
  RoundedDrawerContent,
  RoundedDrawerTitle,
  RoundedDrawerTrigger,
} from 'rounded-drawer'
import { useQueries } from 'convex/react'
import { anyApi } from 'convex/server'
import { Button } from '../../components/ui/button'
import { Card } from '../../components/ui/card'
import { appHref } from '../../app-paths'
import { cn } from '../../lib/utils'

export type CalendarSummary = { sessions: Array<{ date: string; count: number; sessionIds?: string[] }>; streak: number; totalSessions: number }

export function getWeekStart(date = new Date()) {
  const start = new Date(date)
  start.setHours(0, 0, 0, 0)
  start.setDate(start.getDate() - start.getDay())
  return start.getTime()
}

export function HomeWeekCalendar({ summary, selectedWeekStart, onWeekChange, variant = 'dashboard', canOpenWorkouts = false }: { summary: CalendarSummary | undefined; selectedWeekStart: number; onWeekChange: (value: number) => void; variant?: 'dashboard' | 'profile'; canOpenWorkouts?: boolean }) {
  const [isExpanded, setIsExpanded] = useState(false)
  const start = new Date(selectedWeekStart)
  const dateKey = (date: Date) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`
  const today = new Date()
  const todayKey = dateKey(today)
  const sessionMap = new Map((summary?.sessions ?? []).map((item) => [item.date, item.count]))
  const workoutsByDate = new Map(canOpenWorkouts ? summary?.sessions.map(({ date, sessionIds }) => [date, sessionIds ?? []]) : [])
  const activeKeys = [...sessionMap.entries()].filter(([, count]) => count > 0).map(([key]) => key).sort()
  const restKeys = new Set<string>()
  for (let index = 0; index < activeKeys.length - 1; index += 1) {
    const first = new Date(`${activeKeys[index]}T00:00:00`)
    const second = new Date(`${activeKeys[index + 1]}T00:00:00`)
    if (Math.round((second.getTime() - first.getTime()) / 86400000) === 2) {
      first.setDate(first.getDate() + 1)
      restKeys.add(dateKey(first))
    }
  }
  const weekDates = (weekStart: Date) => Array.from({ length: 7 }, (_, index) => { const date = new Date(weekStart); date.setDate(weekStart.getDate() + index); return date })
  const monthStart = new Date(start.getFullYear(), start.getMonth(), 1)
  const firstMonthDay = new Date(monthStart)
  firstMonthDay.setDate(1 - firstMonthDay.getDay())
  const monthWeeks = Array.from({ length: 6 }, (_, row) => weekDates(new Date(firstMonthDay.getFullYear(), firstMonthDay.getMonth(), firstMonthDay.getDate() + row * 7)))
  const visibleWeeks = isExpanded ? monthWeeks : [weekDates(start)]
  const move = (direction: -1 | 1) => {
    // Anchor inside the destination month so a week straddling the first
    // cannot take paging back into the previous month.
    const next = isExpanded
      ? new Date(start.getFullYear(), start.getMonth() + direction, 15)
      : new Date(start.getFullYear(), start.getMonth(), start.getDate() + direction * 7)
    onWeekChange(getWeekStart(next))
  }
  const goToday = () => onWeekChange(getWeekStart())
  if (variant === 'profile') {
    const loading = summary === undefined
    const weekEnd = new Date(start)
    weekEnd.setDate(start.getDate() + 6)
    const shortDate = (date: Date) => date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
    const period = isExpanded ? start.toLocaleDateString(undefined, { month: 'long', year: 'numeric' })
      : `${shortDate(start)} – ${shortDate(weekEnd)}, ${weekEnd.getFullYear()}`
    const periodDays = visibleWeeks.flat().filter((date) => !isExpanded || date.getMonth() === start.getMonth())
    const counts = periodDays.map((date) => sessionMap.get(dateKey(date)) ?? 0)
    const workouts = counts.reduce((total, count) => total + count, 0)
    const activeDays = counts.filter((count) => count > 0).length
    return <Card className={cn('profile-calendar', isExpanded && 'is-expanded')}>
      <div className="profile-calendar-header">
        <div><h2>Training activity</h2><p aria-live="polite">{period}</p></div>
        <div className="profile-calendar-controls">
          {loading ? <span className="profile-placeholder profile-calendar-controls-placeholder" /> : <>
            <Button variant="ghost" className="profile-calendar-today" onClick={() => { setIsExpanded(false); goToday() }}>Today</Button>
            <div className="profile-calendar-arrows">
              <Button variant="ghost" size="icon" aria-label={isExpanded ? 'Previous month' : 'Previous week'} onClick={() => move(-1)}><ArrowLeft aria-hidden="true" /></Button>
              <Button variant="ghost" size="icon" aria-label={isExpanded ? 'Next month' : 'Next week'} onClick={() => move(1)}><ArrowRight aria-hidden="true" /></Button>
            </div>
          </>}
        </div>
      </div>
      <div className="profile-calendar-grid">
        <div className="profile-calendar-weekdays">{['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].map((day) => <span key={day}>{day}</span>)}</div>
        {visibleWeeks.map((week) => <div className="profile-calendar-week" key={dateKey(week[0])}>{week.map((date) => {
          const key = dateKey(date)
          if (loading) return <span key={key} className="profile-calendar-day profile-placeholder" />
          const count = sessionMap.get(key) ?? 0
          const isToday = key === todayKey
          return <div key={key} className={cn('profile-calendar-day', count > 0 && 'is-active', isToday && 'is-today', isExpanded && date.getMonth() !== start.getMonth() && 'is-outside')} aria-current={isToday ? 'date' : undefined} aria-label={`${date.toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' })}, ${count} workout${count === 1 ? '' : 's'}${isToday ? ', today' : ''}`}>
            <span className="profile-calendar-number">{date.getDate()}</span>
            <span className="profile-calendar-marker" aria-hidden="true">{count > 0 ? <AppIcon name="bolt" size={15} /> : <span />}</span>
          </div>
        })}</div>)}
      </div>
      <div className="profile-calendar-footer">
        {loading ? <>
          <span className="profile-placeholder h-3 w-24" />
          <span className="profile-placeholder h-4 w-24" />
        </> : <>
          <span className="profile-calendar-summary"><i aria-hidden="true" /><strong>{workouts} workout{workouts === 1 ? '' : 's'}</strong><span> · {activeDays} active day{activeDays === 1 ? '' : 's'}</span></span>
          <Button variant="ghost" aria-expanded={isExpanded} onClick={() => setIsExpanded((value) => !value)}>{isExpanded ? 'View week' : 'View month'}<ChevronDown className={cn(isExpanded && 'rotate-180')} aria-hidden="true" /></Button>
        </>}
      </div>
    </Card>
  }
  return <DashboardCalendar
    isExpanded={isExpanded}
    onToggleExpanded={() => setIsExpanded((value) => !value)}
    start={start}
    visibleWeeks={visibleWeeks}
    dateKey={dateKey}
    todayKey={todayKey}
    sessionMap={sessionMap}
    workoutsByDate={workoutsByDate}
    restKeys={restKeys}
    onMove={move}
  />
}

type DashboardCalendarProps = {
  isExpanded: boolean
  onToggleExpanded: () => void
  start: Date
  visibleWeeks: Date[][]
  dateKey: (date: Date) => string
  todayKey: string
  sessionMap: Map<string, number>
  workoutsByDate: Map<string, string[]>
  restKeys: Set<string>
  onMove: (direction: -1 | 1) => void
}

/** iOS `HomeWeekCalendarView`: a white card with the month title, plain arrow
 * buttons, weekday letters (today in red) and day circles. Workout days are
 * green glass with a bolt; today's workout is solid green. */
function DashboardCalendar({ isExpanded, onToggleExpanded, start, visibleWeeks, dateKey, todayKey, sessionMap, workoutsByDate, restKeys, onMove }: DashboardCalendarProps) {
  const [motion, setMotion] = useState<'' | 'is-next' | 'is-prev' | 'is-expand'>('')
  const swipe = useRef<{ x: number; y: number } | null>(null)
  const today = new Date()
  const lastDay = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 6)
  const spansMonths = !isExpanded && lastDay.getMonth() !== start.getMonth()
  const titleEnd = spansMonths ? lastDay : start
  const sameYear = start.getFullYear() === today.getFullYear() && titleEnd.getFullYear() === today.getFullYear()
  const month = titleEnd.toLocaleDateString(undefined, sameYear ? { month: 'long' } : { month: 'long', year: 'numeric' })
  const title = spansMonths ? `${start.toLocaleDateString(undefined, { month: 'short' })} - ${month}` : month
  const move = (direction: -1 | 1) => { setMotion(direction > 0 ? 'is-next' : 'is-prev'); onMove(direction) }
  const toggle = () => { setMotion('is-expand'); onToggleExpanded() }
  const renderDay = (date: Date) => {
    const key = dateKey(date)
    const count = sessionMap.get(key) ?? 0
    const workouts = workoutsByDate.get(key) ?? []
    const hasSession = count > 0
    const isToday = key === todayKey
    const isRest = !hasSession && restKeys.has(key)
    const outside = isExpanded && date.getMonth() !== start.getMonth()
    const label = `${date.toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric' })}${count > 1 ? `, ${count} workouts` : hasSession ? ', workout' : isRest ? ', rest day' : ''}${isToday ? ', today' : ''}`
    const content = <>
      <span className="hm-day-circle">
        {hasSession
          ? <span className="hm-day-bolts">
            {count > 1 && <AppIcon name="bolt" className="back" size={18} />}
            <AppIcon name="bolt" className={cn('front', count > 1 && 'is-double')} size={count > 1 ? 18 : 20} />
          </span>
          : isRest ? <AppIcon name="bed" size={17} /> : date.getDate()}
      </span>
      <span className="hm-day-date" aria-hidden="true">{date.getDate()}</span>
    </>
    const className = cn('hm-day', hasSession && 'is-workout', isToday && 'is-today', isRest && 'is-rest', outside && 'is-outside', workouts.length > 0 && 'is-link')
    return <div key={key} role="gridcell" aria-current={isToday ? 'date' : undefined} aria-label={workouts.length ? undefined : label}>
      {workouts.length === 1
        ? <a className={className} href={appHref(`/sessions/${encodeURIComponent(workouts[0])}`)} aria-label={label}>{content}</a>
        : workouts.length > 1
          ? <CalendarDayWorkouts className={className} label={label} sessionIds={workouts}>{content}</CalendarDayWorkouts>
          : <div className={className}>{content}</div>}
    </div>
  }

  return <section className={cn('hm-card is-large hm-calendar', isExpanded && 'is-month')} aria-label="Training calendar">
    <div className="hm-calendar-head">
      <h2 className="hm-calendar-title" aria-live="polite"><span key={title}>{title}</span></h2>
      <button type="button" className="hm-icon-btn" aria-label={isExpanded ? 'Previous month' : 'Previous week'} onClick={() => move(-1)}><AppIcon name="symChevronLeft" size={10.545} /></button>
      <button type="button" className="hm-icon-btn" aria-label={isExpanded ? 'Next month' : 'Next week'} onClick={() => move(1)}><AppIcon name="symChevronRight" size={10.545} /></button>
      <button type="button" className="hm-icon-btn" aria-label={isExpanded ? 'Show week' : 'Show month'} aria-expanded={isExpanded} onClick={toggle}><AppIcon name={isExpanded ? 'symEllipsisCalendar' : 'symCalendar'} size={12.092} /></button>
    </div>
    <div className="hm-calendar-grid" role="grid" aria-label={isExpanded ? 'Month calendar' : 'Week calendar'}
      onPointerDown={(event) => { if (event.pointerType === 'touch' && event.isPrimary) swipe.current = { x: event.clientX, y: event.clientY } }}
      onPointerCancel={() => { swipe.current = null }}
      onPointerUp={(event) => {
        const origin = swipe.current
        swipe.current = null
        if (!origin) return
        const dx = event.clientX - origin.x
        const dy = event.clientY - origin.y
        if (Math.abs(dx) >= 40 && Math.abs(dx) > Math.abs(dy) * 1.5) move(dx < 0 ? 1 : -1)
      }}>
      <div className="hm-weekdays" role="row">{['S', 'M', 'T', 'W', 'T', 'F', 'S'].map((day, index) => <span key={index} role="columnheader" className={cn(index === today.getDay() && 'is-today')}>{day}</span>)}</div>
      <div key={`${dateKey(start)}-${isExpanded}`} className={cn('hm-weeks', motion)} onAnimationEnd={() => setMotion('')}>
        {visibleWeeks.map((week) => <div className="hm-week" role="row" key={dateKey(week[0])}>{week.map(renderDay)}</div>)}
      </div>
    </div>
  </section>
}

function CalendarDayWorkouts({ className, label, sessionIds, children }: { className: string; label: string; sessionIds: string[]; children: React.ReactNode }) {
  const [open, setOpen] = useState(false)
  const requests = useMemo(() => open ? Object.fromEntries(sessionIds.map(sessionId => [sessionId, {
    query: anyApi.sessions.getMineByIdWithSets,
    args: { sessionId },
  }])) : {}, [open, sessionIds])
  const results = useQueries(requests)
  const loading = sessionIds.some(id => results[id] === undefined)
  const workouts = sessionIds.flatMap(id => {
    const workout = results[id] as { startedAt: number; title?: string; exercises?: { exerciseName: string }[] } | Error | null | undefined
    return workout && !(workout instanceof Error) ? [{ id, ...workout }] : []
  }).sort((a, b) => a.startedAt - b.startedAt)

  return <RoundedDrawer open={open} onOpenChange={setOpen}>
    <RoundedDrawerTrigger className={className} aria-label={label}>{children}</RoundedDrawerTrigger>
    <RoundedDrawerContent className="mx-auto flex w-full max-w-md flex-col gap-4 text-left">
      <div className="flex items-center justify-between gap-3">
        <RoundedDrawerTitle className="text-base font-semibold">{label}</RoundedDrawerTitle>
        <RoundedDrawerClose className="rounded-full bg-muted px-3 py-2 text-sm">Done</RoundedDrawerClose>
      </div>
      <RoundedDrawerBody className="flex-1 overflow-y-auto text-left">
        {loading ? <p role="status">Loading workouts…</p>
          : workouts.length === 0 ? <p role="status">No workouts available.</p>
          : <ul className="grid gap-2">{workouts.map(workout => <li key={workout.id}>
            <a className="flex items-center justify-between gap-3 rounded-xl bg-muted px-3 py-2" href={appHref(`/sessions/${encodeURIComponent(workout.id)}`)} onClick={() => setOpen(false)}>
              <span>{workout.title?.trim() || workout.exercises?.[0]?.exerciseName || 'Workout'}</span>
              <time className="shrink-0 text-sm text-muted-foreground">{new Date(workout.startedAt).toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })}</time>
            </a>
          </li>)}</ul>}
      </RoundedDrawerBody>
    </RoundedDrawerContent>
  </RoundedDrawer>
}
