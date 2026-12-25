import { AppIcon } from '../../components/icons/AppIcon'
import { useState, useEffect, useMemo, type ReactNode } from 'react'
import { useQuery, useConvex } from 'convex/react'
import { anyApi } from 'convex/server'
import { Page, Loading } from '../../app/DetailPage'
import { revealStyle } from '../../app/TabPage'
import { ExerciseIconBadge } from '../../components/ExerciseIcon'
import { arrivedByPop } from '../../navigation'
import {
  ArrowUpRight,
  ArrowDownRight,
  ArrowRight,
  Calendar,
  CalendarDays,
  CalendarRange,
  CheckCircle2,
  ChevronRight,
  Clock,
  Hourglass,
  Layers,
  Timer,
  TrendingUp,
} from 'lucide-react'
import { cn } from '../../lib/utils'
import './year-in-training.css'

type CalendarSession = {
  date: string
  count: number
  sessionIds: string[]
}

type CalendarSummary = {
  sessions: CalendarSession[]
  streak: number
  totalSessions: number
}

type SessionSummary = {
  id: string
  title: string | null
  startedAt: number
  endedAt?: number
  totalSets: number
  exercises: Array<{
    exerciseName: string
    exerciseType?: string
    icon: string | null
    setCount: number
  }>
  topCategoryNames?: string[]
}

type ExerciseProgress = {
  exercise: {
    id: string
    name: string
    type?: string
    icon?: string | null
  }
  totalSets: number
  workoutCount: number
  monthlyBests: Array<{ month: number; value: number }>
  changePercent: number | null
  isWeighted: boolean
  unit: string
}

function toDateKey(date: Date): string {
  const y = date.getFullYear()
  const m = String(date.getMonth() + 1).padStart(2, '0')
  const d = String(date.getDate()).padStart(2, '0')
  return `${y}-${m}-${d}`
}

function calculateLongestStreak(activeDayStrings: string[]): number {
  if (activeDayStrings.length === 0) return 0
  const sorted = [...new Set(activeDayStrings)].sort()
  let run = 1
  let best = 1
  for (let i = 1; i < sorted.length; i++) {
    const prev = new Date(sorted[i - 1] + 'T00:00:00').getTime()
    const curr = new Date(sorted[i] + 'T00:00:00').getTime()
    const diffDays = Math.round((curr - prev) / 86400000)
    // 1-day rest gap bridges the streak
    run = diffDays <= 2 ? run + diffDays : 1
    best = Math.max(best, run)
  }
  return best
}

function formatDuration(minutes: number): string {
  const rounded = Math.round(minutes)
  if (rounded >= 60) {
    const h = Math.floor(rounded / 60)
    const m = rounded % 60
    return m > 0 ? `${h}h ${m}m` : `${h}h`
  }
  return `${rounded}m`
}

function formatHour(hour: number): string {
  const period = hour >= 12 ? 'PM' : 'AM'
  const displayHour = hour % 12 || 12
  return `${displayHour}:00 ${period}`
}

export function YearInTrainingPage({ isGuest = false }: { isGuest?: boolean }) {
  const convex = useConvex()
  const [instant] = useState(arrivedByPop)
  const timeZone = useMemo(() => Intl.DateTimeFormat().resolvedOptions().timeZone, [])
  const now = useMemo(() => new Date(), [])
  const currentYear = now.getFullYear()

  // Weight unit preference
  const unit = (typeof window !== 'undefined' && localStorage.getItem('FastGym.weightUnit')) === 'kg' ? 'kg' : 'lb'
  const weightMult = unit === 'kg' ? 0.45359237 : 1

  // Year bounds
  const yearStart = useMemo(() => new Date(currentYear, 0, 1), [currentYear])
  const daysElapsed = useMemo(() => {
    return Math.max(1, Math.floor((now.getTime() - yearStart.getTime()) / 86400000) + 1)
  }, [now, yearStart])

  // Calendar summary from Convex
  const calendar = useQuery(anyApi.home.calendarSummary, { days: 365, timeZone }) as CalendarSummary | undefined

  // History state for completed sessions this year
  const [history, setHistory] = useState<SessionSummary[]>([])

  // Favorite exercises progress
  const [favorites, setFavorites] = useState<ExerciseProgress[]>([])
  const [selectedFavoriteId, setSelectedFavoriteId] = useState<string | null>(null)
  const [scrubIndex, setScrubIndex] = useState<number | null>(null)

  // Fetch full year history using pagination
  useEffect(() => {
    if (isGuest) return
    let cancelled = false
    async function loadYearHistory() {
      const startMs = yearStart.getTime()
      const all: SessionSummary[] = []
      let cursor: string | null = null

      try {
        for (let i = 0; i < 8; i++) {
          const res: { page: SessionSummary[]; isDone: boolean; continueCursor?: string } =
            await convex.query(anyApi.sessions.listMineSummaries, {
              paginationOpts: { numItems: 100, cursor },
            })
          if (cancelled) return
          const thisYearSessions = res.page.filter(s => s.startedAt >= startMs)
          all.push(...thisYearSessions)

          if (res.isDone || res.page.length === 0 || (res.page[res.page.length - 1]?.startedAt ?? 0) < startMs) {
            break
          }
          cursor = res.continueCursor ?? null
          if (!cursor) break
        }
        if (!cancelled) setHistory(all)
      } catch (err) {
        console.error('Failed to load year history', err)
      }
    }
    void loadYearHistory()
    return () => { cancelled = true }
  }, [convex, isGuest, yearStart])

  // Build favorite exercises and fetch their monthly progress
  useEffect(() => {
    if (history.length === 0) return
    let cancelled = false

    async function loadFavorites() {
      // Aggregate exercise set counts
      const counts = new Map<string, { sets: number; workouts: Set<string>; sample: SessionSummary['exercises'][0] }>()
      for (const s of history) {
        for (const ex of s.exercises) {
          const key = ex.exerciseName.trim().toLowerCase()
          if (!key || ex.setCount <= 0) continue
          const current = counts.get(key) ?? { sets: 0, workouts: new Set<string>(), sample: ex }
          current.sets += ex.setCount
          current.workouts.add(s.id)
          counts.set(key, current)
        }
      }

      const top5 = Array.from(counts.entries())
        .sort((a, b) => b[1].sets - a[1].sets)
        .slice(0, 5)

      if (top5.length === 0) return

      let catalog: Array<{ id?: string; _id?: string; name: string; exerciseType?: string; icon: string | null }> = []
      try {
        catalog = (await convex.query(
          anyApi.exercises.listAllExercisesWithCategoriesAndActivations,
          {}
        )) as Array<{ id?: string; _id?: string; name: string; exerciseType?: string; icon: string | null }>
      } catch (err) {
        console.error('Failed to load exercise catalog for favorites', err)
      }

      // Fetch progress for top 5
      const favResults: ExerciseProgress[] = []
      for (const [, item] of top5) {
        try {
          const catalogItem = catalog.find(e => e.name.toLowerCase() === item.sample.exerciseName.toLowerCase())
          const exerciseId = catalogItem?.id ?? catalogItem?._id
          if (!catalogItem || !exerciseId) continue

          const progressRes = (await convex.query(anyApi.sessions.getExerciseProgress, {
            exerciseId,
            includeHistory: true,
            historyLimit: 400,
          })) as {
            rep_history?: Array<{
              date: string
              sets: Array<{ reps: number; weight: number; metrics?: { durationSeconds?: number } }>
            }>
          } | null

          const repHistory = progressRes?.rep_history ?? []
          const hasWeightedSets = repHistory.some(row => row.sets.some(s => s.weight > 0))
          const isWeighted = hasWeightedSets ||
            catalogItem.exerciseType === 'strength' ||
            catalogItem.exerciseType === 'barbell' ||
            catalogItem.exerciseType === 'dumbbell'
          const monthlyMap = new Map<number, number>()

          for (const repRow of repHistory) {
            const rowDate = new Date(repRow.date)
            if (rowDate.getFullYear() !== currentYear) continue
            const month = rowDate.getMonth()

            for (const s of repRow.sets) {
              const weightInLbs = s.weight ?? 0
              const reps = s.reps ?? 0
              const bestVal = isWeighted
                ? (reps <= 1 ? weightInLbs : weightInLbs * (1 + reps / 30))
                : (s.metrics?.durationSeconds ?? reps)
              if (bestVal > 0) {
                monthlyMap.set(month, Math.max(monthlyMap.get(month) ?? 0, bestVal))
              }
            }
          }

          const monthlyBests = Array.from(monthlyMap.entries())
            .sort((a, b) => a[0] - b[0])
            .map(([month, val]) => ({ month, value: Math.round(isWeighted ? val * weightMult : val) }))

          // Change calculation: first month vs best of recent months
          let changePercent: number | null = null
          if (monthlyBests.length >= 2) {
            const startVal = monthlyBests[0].value
            const recentSlice = monthlyBests.slice(-2).map(m => m.value)
            const latestVal = Math.max(...recentSlice)
            if (startVal > 0) {
              changePercent = Math.round(((latestVal / startVal) - 1) * 100)
            }
          }

          favResults.push({
            exercise: {
              id: exerciseId,
              name: catalogItem.name,
              type: catalogItem.exerciseType,
              icon: catalogItem.icon,
            },
            totalSets: item.sets,
            workoutCount: item.workouts.size,
            monthlyBests,
            changePercent,
            isWeighted,
            unit: isWeighted ? unit : 'reps',
          })
        } catch (e) {
          console.error('Error fetching progress for exercise', e)
        }
      }

      if (!cancelled && favResults.length > 0) {
        setFavorites(favResults)
        const mostImprovedItem = favResults
          .filter(f => (f.changePercent ?? 0) > 0)
          .sort((a, b) => (b.changePercent ?? 0) - (a.changePercent ?? 0))[0]
        setSelectedFavoriteId(prev => prev ?? (mostImprovedItem ?? favResults[0]).exercise.id)
      }
    }

    void loadFavorites()
    return () => { cancelled = true }
  }, [history, convex, currentYear, weightMult, unit])

  // Computed calendar metrics
  const {
    activeDaysCount,
    totalWorkoutsThisYear,
    dayCountMap,
    longestStreak,
    currentStreak,
    fourWeekRecent,
    fourWeekPrevious,
    fourWeekTrendPercent,
    monthlyCounts,
    bestMonthIndex,
    weekdayCounts,
    bestWeekdayIndex,
  } = useMemo(() => {
    const map = new Map<string, number>()
    const activeKeys: string[] = []
    let totalWorkouts = 0

    for (const item of calendar?.sessions ?? []) {
      const d = new Date(item.date + 'T00:00:00')
      if (d.getFullYear() === currentYear && item.count > 0) {
        map.set(item.date, item.count)
        activeKeys.push(item.date)
        totalWorkouts += item.count
      }
    }

    // 4-week trend (last 28 days vs 28-55 days ago)
    const todayMs = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
    let recent = 0
    let previous = 0

    for (const [dateStr, count] of map.entries()) {
      const dMs = new Date(dateStr + 'T00:00:00').getTime()
      const diffDays = Math.floor((todayMs - dMs) / 86400000)
      if (diffDays >= 0 && diffDays <= 27) recent += count
      else if (diffDays >= 28 && diffDays <= 55) previous += count
    }

    const trend = previous > 0 ? Math.round(((recent - previous) / previous) * 100) : 0

    // Monthly counts (12 months)
    const months = Array(12).fill(0)
    for (const [dateStr, count] of map.entries()) {
      const d = new Date(dateStr + 'T00:00:00')
      months[d.getMonth()] += count
    }
    const bestMonth = months.reduce((maxI, curr, i, arr) => (curr > arr[maxI] ? i : maxI), 0)

    // Weekday counts (0=Sun, 1=Mon, ..., 6=Sat)
    const weekdays = Array(7).fill(0)
    for (const [dateStr, count] of map.entries()) {
      const d = new Date(dateStr + 'T00:00:00')
      weekdays[d.getDay()] += count
    }
    const bestWeekday = weekdays.reduce((maxI, curr, i, arr) => (curr > arr[maxI] ? i : maxI), 0)

    return {
      activeDayKeys: activeKeys,
      activeDaysCount: activeKeys.length,
      totalWorkoutsThisYear: totalWorkouts,
      dayCountMap: map,
      longestStreak: calculateLongestStreak(activeKeys),
      currentStreak: calendar?.streak ?? 0,
      fourWeekRecent: recent,
      fourWeekPrevious: previous,
      fourWeekTrendPercent: trend,
      monthlyCounts: months,
      bestMonthIndex: bestMonth,
      weekdayCounts: weekdays,
      bestWeekdayIndex: bestWeekday,
    }
  }, [calendar, currentYear, now])

  // Computed session volume metrics
  const sessionStats = useMemo(() => {
    const totalSets = history.reduce((sum, s) => sum + s.totalSets, 0)
    const avgSets = history.length > 0 ? Math.round((totalSets / history.length) * 10) / 10 : 0

    const validLengths = history
      .filter(s => s.endedAt && (s.endedAt - s.startedAt) >= 5 * 60000 && (s.endedAt - s.startedAt) <= 300 * 60000)
      .map(s => (s.endedAt! - s.startedAt) / 60000)

    const totalMinutes = validLengths.reduce((sum, m) => sum + m, 0)
    const avgMinutes = validLengths.length > 0 ? totalMinutes / validLengths.length : 0
    const hoursPerWeek = (totalMinutes / 60) / (daysElapsed / 7)

    // Usual start hour
    const startHours = Array(24).fill(0)
    for (const s of history) {
      const h = new Date(s.startedAt).getHours()
      startHours[h]++
    }
    const peakHour = startHours.reduce((maxH, count, h, arr) => (count > arr[maxH] ? h : maxH), 18)

    return {
      totalSets,
      avgSets,
      totalHours: Math.round(totalMinutes / 60),
      avgMinutes,
      hoursPerWeek: Math.round(hoursPerWeek * 10) / 10,
      peakHour,
    }
  }, [history, daysElapsed])

  // Computed muscle category focus
  const muscleCategories = useMemo(() => {
    const volumeMap = new Map<string, number>()
    for (const s of history) {
      for (const cat of s.topCategoryNames ?? []) {
        volumeMap.set(cat, (volumeMap.get(cat) ?? 0) + s.totalSets)
      }
    }
    const sorted = Array.from(volumeMap.entries()).sort((a, b) => b[1] - a[1])
    return sorted.map(([name, sets]) => ({ name, sets }))
  }, [history])

  const FAVORITE_TINTS = ['#f97316', '#3b82f6', '#a855f7', '#14b8a6', '#ec4899']

  // Distinct exercises done this year
  const distinctExercisesCount = useMemo(() => {
    const set = new Set<string>()
    for (const s of history) {
      for (const ex of s.exercises) {
        const name = ex.exerciseName.trim().toLowerCase()
        if (name) set.add(name)
      }
    }
    return set.size
  }, [history])

  // Most improved favorite
  const mostImprovedFavorite = useMemo(() => {
    const improved = favorites.filter(f => (f.changePercent ?? 0) > 0)
    if (improved.length === 0) return null
    return improved.reduce((best, cur) => ((cur.changePercent ?? 0) > (best.changePercent ?? 0) ? cur : best))
  }, [favorites])

  // Active highlighted favorite
  const activeFavorite = favorites.find(f => f.exercise.id === selectedFavoriteId) ?? mostImprovedFavorite ?? favorites[0]
  const activeIndex = favorites.findIndex(f => f.exercise.id === activeFavorite?.exercise.id)
  const activeTint = FAVORITE_TINTS[(activeIndex >= 0 ? activeIndex : 0) % FAVORITE_TINTS.length]
  const isMostImproved = Boolean(activeFavorite && mostImprovedFavorite && activeFavorite.exercise.id === mostImprovedFavorite.exercise.id)

  const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
  const weekdayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']

  if (calendar === undefined) {
    return (
      <Page title="Year in training" back="/settings">
        <Loading />
      </Page>
    )
  }

  return (
    <Page title="Year in training" back="/settings">
      <div className={cn('year', instant && 'is-instant')}>
        <p className="year-range">Jan 1 – {now.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}, {currentYear}</p>

        {/* 1. TOTALS */}
        <section className="year-section app-reveal" style={revealStyle(0)}>
          <Stat icon={<AppIcon name="dumbbell" size={17} />} tint="var(--app-accent)" label="Workouts" value={totalWorkoutsThisYear.toLocaleString()} large />
          <hr />
          <div className="year-stats is-three">
            <Stat icon={<AppIcon name="calendar" size={16} />} tint="#34c759" label="Active days" value={activeDaysCount} />
            <Stat icon={<AppIcon name="flame" size={16} />} tint="#ff8c1a" label="Best streak" value={Math.max(longestStreak, currentStreak)} unit={Math.max(longestStreak, currentStreak) === 1 ? 'day' : 'days'} />
            <Stat icon={<AppIcon name="bolt" size={16} />} tint="#ffb800" label="Current" value={currentStreak} unit={currentStreak === 1 ? 'day' : 'days'} />
          </div>
        </section>

        {/* 2. AVERAGES */}
        <section className="year-section app-reveal" style={revealStyle(1)}>
          <h2>Averages</h2>
          <div className="year-stats">
            <Stat icon={<CalendarDays size={15} />} tint="#007aff" label="Per week" value={(totalWorkoutsThisYear / (daysElapsed / 7)).toFixed(1)} unit="workouts" />
            <Stat icon={<CalendarRange size={15} />} tint="#5856d6" label="Per month" value={(totalWorkoutsThisYear / (daysElapsed / (365 / 12))).toFixed(1)} unit="workouts" />
          </div>
          {fourWeekPrevious > 0 && <>
            <hr />
            <p className={cn('year-trend', fourWeekTrendPercent > 0 ? 'is-up' : fourWeekTrendPercent < 0 && 'is-down')}>
              {fourWeekTrendPercent > 0 ? <ArrowUpRight size={17} strokeWidth={2.6} /> : fourWeekTrendPercent < 0 ? <ArrowDownRight size={17} strokeWidth={2.6} /> : <ArrowRight size={17} strokeWidth={2.6} />}
              <strong>{fourWeekTrendPercent === 0 ? 'Steady' : `${Math.abs(fourWeekTrendPercent)}% ${fourWeekTrendPercent > 0 ? 'more' : 'fewer'}`}</strong>
              <span>last 4 weeks · {fourWeekRecent} vs {fourWeekPrevious}</span>
            </p>
          </>}
        </section>

        {/* 5. FAVORITE EXERCISES & PROGRESS HIGHLIGHT */}
        {favorites.length > 0 && (
          <div className="contents">
            {/* Top 5 list */}
            <div className="grid gap-3 year-section app-reveal" style={revealStyle(2)}>
              <div className="flex items-baseline justify-between">
                <h2>Favorite exercises</h2>
                <span className="year-note">{distinctExercisesCount} done this year</span>
              </div>

              <div className="grid">
                {favorites.map((fav, index) => {
                  const isSelected = fav.exercise.id === activeFavorite?.exercise.id
                  const tint = FAVORITE_TINTS[index % FAVORITE_TINTS.length]
                  return (
                    <button
                      key={fav.exercise.id}
                      type="button"
                      onClick={() => {
                        setSelectedFavoriteId(fav.exercise.id)
                        setScrubIndex(null)
                      }}
                      className={cn(
                        'flex w-full items-center justify-between gap-4 rounded-2xl px-2 py-2 text-left transition-colors',
                        isSelected ? 'bg-[var(--app-fill)]' : 'active:bg-[var(--app-fill)]'
                      )}
                    >
                      <div className="flex items-center gap-3">
                        <ExerciseIconBadge className="is-small" color={tint} exercise={{ name: fav.exercise.name, icon: fav.exercise.icon, exerciseType: fav.exercise.type }} />
                        <div>
                          <p className="text-sm font-semibold text-foreground">
                            {fav.exercise.name}
                          </p>
                          <p className="text-xs text-muted-foreground">
                            {fav.totalSets} sets · {fav.workoutCount} workouts
                          </p>
                        </div>
                      </div>

                      <div className="flex items-center gap-3">
                        {fav.monthlyBests.length >= 2 && (
                          <div className="w-16 h-7 hidden sm:block">
                            <MiniSparkline data={fav.monthlyBests.map(m => m.value)} tint={tint} />
                          </div>
                        )}
                        {fav.changePercent != null ? (
                          <span
                            className={cn(
                              'year-number text-xs font-bold tabular-nums',
                              fav.changePercent > 0
                                ? 'text-emerald-500'
                                : fav.changePercent < 0
                                  ? 'text-rose-500'
                                  : 'text-muted-foreground'
                            )}
                          >
                            {fav.changePercent === 0
                              ? 'Steady'
                              : `${fav.changePercent > 0 ? '+' : ''}${fav.changePercent}%`}
                          </span>
                        ) : (
                          <span className="text-xs text-muted-foreground">
                            {fav.monthlyBests[fav.monthlyBests.length - 1]?.value ?? '—'} {fav.unit}
                          </span>
                        )}
                        <ChevronRight className="size-4 text-muted-foreground/60" />
                      </div>
                    </button>
                  )
                })}
              </div>

              <p className="text-xs text-muted-foreground pt-1">
                Tap an exercise to chart it. Lines show each month&apos;s best estimated 1RM (or reps for bodyweight); change compares your first month this year with recent months.
              </p>
            </div>

            {/* Big progress chart for selected favorite */}
            {activeFavorite && activeFavorite.monthlyBests.length > 0 && (
              <div className="year-section app-reveal" style={revealStyle(3)}>
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2" style={{ color: activeTint }}>
                    <TrendingUp className="size-5" />
                    <span className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                      {isMostImproved ? 'Most Improved' : 'Progress Chart'}
                    </span>
                  </div>
                  {activeFavorite.changePercent != null && (
                    <span
                      className={cn(
                        'rounded-full px-3 py-1 year-number text-xs font-bold',
                        activeFavorite.changePercent > 0
                          ? 'bg-emerald-500/10 text-emerald-500'
                          : activeFavorite.changePercent < 0
                            ? 'bg-rose-500/10 text-rose-500'
                            : 'bg-muted text-muted-foreground'
                      )}
                    >
                      {activeFavorite.changePercent === 0
                        ? 'Steady'
                        : `${activeFavorite.changePercent > 0 ? '+' : ''}${activeFavorite.changePercent}%`}
                    </span>
                  )}
                </div>

                <div className="mt-3 flex items-baseline justify-between">
                  <div>
                    <h3 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
                      {activeFavorite.exercise.name}
                    </h3>
                    <p className="text-xs text-muted-foreground">
                      Monthly best {activeFavorite.isWeighted ? 'estimated 1RM' : activeFavorite.unit}
                    </p>
                  </div>
                  <div className="text-right">
                    <span className="year-number text-3xl font-black tabular-nums text-foreground">
                      {scrubIndex != null
                        ? activeFavorite.monthlyBests[scrubIndex]?.value
                        : activeFavorite.monthlyBests[activeFavorite.monthlyBests.length - 1]?.value}
                    </span>
                    <span className="ml-1 text-xs font-semibold text-muted-foreground">
                      {activeFavorite.unit}
                    </span>
                    {scrubIndex != null && (
                      <p className="text-[11px] font-medium" style={{ color: activeTint }}>
                        {monthNames[activeFavorite.monthlyBests[scrubIndex]?.month]}
                      </p>
                    )}
                  </div>
                </div>

                {/* Interactive SVG Sparkline */}
                <div className="mt-6">
                  <InteractiveSparkline
                    data={activeFavorite.monthlyBests}
                    monthNames={monthNames}
                    tint={activeTint}
                    onScrub={setScrubIndex}
                  />
                </div>
              </div>
            )}
          </div>
        )}

        {/* 3. WORKOUT DAYS HEATMAP (GitHub-style calendar grid) */}
        <div className="grid gap-4 year-section app-reveal" style={revealStyle(4)}>
          <div className="flex items-baseline justify-between">
            <h2>
              Workout days
            </h2>
            <span className="text-xs text-muted-foreground tabular-nums">
              {activeDaysCount} of {daysElapsed} active
            </span>
          </div>

          <div className="overflow-x-auto pb-2">
            <ActivityHeatmap
              year={currentYear}
              dayMap={dayCountMap}
            />
          </div>

          <div className="flex items-center justify-between text-xs text-muted-foreground pt-1">
            <span>Every day of {currentYear}</span>
            <div className="flex items-center gap-1.5">
              <span>Less</span>
              <span className="size-3 rounded-xs bg-[var(--app-fill)]" />
              <span className="size-3 rounded-xs bg-emerald-500/35" />
              <span className="size-3 rounded-xs bg-emerald-500/70" />
              <span className="size-3 rounded-xs bg-emerald-500" />
              <span>More</span>
            </div>
          </div>
        </div>

        {/* 4. MONTHLY & WEEKDAY CHARTS */}
        <div className="year-charts">
          {/* Monthly workouts bar chart */}
          <div className="grid gap-4 year-section app-reveal" style={revealStyle(5)}>
            <div className="flex items-baseline justify-between">
              <h2>
                Monthly workouts
              </h2>
              {monthlyCounts[bestMonthIndex] > 0 && (
                <span className="text-xs font-semibold text-[var(--app-accent)]">
                  Best: {monthNames[bestMonthIndex]} · {monthlyCounts[bestMonthIndex]}
                </span>
              )}
            </div>

            <MonthlyBarChart
              counts={monthlyCounts}
              monthNames={monthNames}
              bestIndex={bestMonthIndex}
              currentMonth={now.getMonth()}
            />
          </div>

          {/* Favorite weekday bar chart */}
          <div className="grid gap-4 year-section app-reveal" style={revealStyle(6)}>
            <div className="flex items-baseline justify-between">
              <h2>
                Favorite day
              </h2>
              {totalWorkoutsThisYear > 0 && (
                <span className="text-xs font-semibold text-[var(--app-accent)]">
                  {weekdayNames[bestWeekdayIndex]}s · {Math.round((weekdayCounts[bestWeekdayIndex] / Math.max(totalWorkoutsThisYear, 1)) * 100)}%
                </span>
              )}
            </div>

            <WeekdayBarChart
              counts={weekdayCounts}
              bestIndex={bestWeekdayIndex}
            />
          </div>
        </div>

        {/* 6. SESSIONS STATS CARD */}
        <div className="grid gap-5 year-section app-reveal" style={revealStyle(7)}>
          <h2>
            Sessions and time
          </h2>

          <div className="year-stats is-grid">
            <Stat
              icon={<Layers size={15} />}
              tint="#30b0c7"
              label="Sets / workout"
              value={sessionStats.avgSets.toString()}
            />
            <Stat
              icon={<CheckCircle2 size={15} />}
              tint="#34c759"
              label="Total sets"
              value={sessionStats.totalSets.toLocaleString()}
            />
            <Stat
              icon={<Clock size={15} />}
              tint="#af52de"
              label="Usual start"
              value={formatHour(sessionStats.peakHour)}
            />
            {sessionStats.totalHours > 0 && (
              <>
                <Stat
              icon={<Hourglass size={15} />}
              tint="#ff9500"
                  label="Total time"
                  value={`${sessionStats.totalHours}h`}
                />
                <Stat
              icon={<Timer size={15} />}
              tint="#ff2d55"
                  label="Avg length"
                  value={formatDuration(sessionStats.avgMinutes)}
                />
                <Stat
              icon={<Calendar size={15} />}
              tint="#007aff"
                  label="Per week"
                  value={`${sessionStats.hoursPerWeek}h`}
                />
              </>
            )}
          </div>
        </div>

        {/* 7. MUSCLES FOCUS CARD */}
        {muscleCategories.length > 0 && (
          <div className="grid gap-4 year-section app-reveal" style={revealStyle(8)}>
            <h2>
                Muscle groups
              </h2>

            <div className="grid gap-2.5 pt-1">
              {muscleCategories.slice(0, 5).map((cat, idx) => (
                <div key={cat.name} className="flex items-center justify-between text-sm py-1">
                  <div className="flex items-center gap-2.5">
                    <span className="flex size-5 items-center justify-center rounded-full bg-muted text-[11px] font-bold text-muted-foreground">
                      {idx + 1}
                    </span>
                    <span className="font-semibold text-foreground">{cat.name}</span>
                  </div>
                  <span className="year-number text-xs font-semibold tabular-nums text-muted-foreground">
                    {cat.sets} sets
                  </span>
                </div>
              ))}
            </div>

            <p className="text-xs text-muted-foreground pt-2">
              Counts include all completed workout sets categorized by primary muscle activation.
            </p>
          </div>
        )}
      </div>
    </Page>
  )
}

function Stat({ icon, tint, label, value, unit, large = false }: { icon: ReactNode; tint: string; label: string; value: ReactNode; unit?: string; large?: boolean }) {
  return <div className={cn('year-stat', large && 'is-large')}>
    <span><i style={{ color: tint }} aria-hidden="true">{icon}</i>{label}</span>
    <strong>{value}{unit && <small>{unit}</small>}</strong>
  </div>
}

/** 53-week GitHub-style contribution heatmap */
function ActivityHeatmap({
  year,
  dayMap,
}: {
  year: number
  dayMap: Map<string, number>
}) {
  const weeks = useMemo(() => {
    const result: Array<Array<{ date: Date; key: string; count: number } | null>> = []
    const start = new Date(year, 0, 1)
    const end = new Date(year, 11, 31)

    let currentWeek: Array<{ date: Date; key: string; count: number } | null> = []
    const firstDay = start.getDay() // 0 = Sun
    for (let i = 0; i < firstDay; i++) {
      currentWeek.push(null)
    }

    const curr = new Date(start)
    while (curr <= end) {
      const key = toDateKey(curr)
      currentWeek.push({
        date: new Date(curr),
        key,
        count: dayMap.get(key) ?? 0,
      })

      if (currentWeek.length === 7) {
        result.push(currentWeek)
        currentWeek = []
      }
      curr.setDate(curr.getDate() + 1)
    }

    if (currentWeek.length > 0) {
      while (currentWeek.length < 7) {
        currentWeek.push(null)
      }
      result.push(currentWeek)
    }

    return result
  }, [year, dayMap])

  return (
    <div className="inline-flex gap-1 py-1">
      {weeks.map((week, wIdx) => (
        <div key={wIdx} className="grid grid-rows-7 gap-1">
          {week.map((day, dIdx) => {
            if (!day) return <span key={dIdx} className="size-3 rounded-xs opacity-0" />
            const c = day.count
            return (
              <span
                key={dIdx}
                title={`${day.key}: ${c} ${c === 1 ? 'workout' : 'workouts'}`}
                className={cn(
                  'size-3 rounded-xs transition-colors',
                  c === 0 && 'bg-[var(--app-fill)]',
                  c === 1 && 'bg-emerald-500/35',
                  c === 2 && 'bg-emerald-500/70',
                  c >= 3 && 'bg-emerald-500'
                )}
              />
            )
          })}
        </div>
      ))}
    </div>
  )
}

/** Monthly 12-bar vertical chart */
function MonthlyBarChart({
  counts,
  monthNames,
  bestIndex,
  currentMonth,
}: {
  counts: number[]
  monthNames: string[]
  bestIndex: number
  currentMonth: number
}) {
  const maxCount = Math.max(...counts, 1)

  return (
    <div className="flex h-36 items-end gap-1.5 pt-4">
      {counts.map((count, i) => {
        const heightPercent = Math.max(8, Math.round((count / maxCount) * 100))
        const isBest = i === bestIndex && count > 0
        const isFuture = i > currentMonth

        return (
          <div key={i} className="flex flex-1 flex-col items-center gap-1.5 h-full justify-end">
            <span className="year-number text-[10px] font-semibold text-muted-foreground tabular-nums">
              {count > 0 ? count : ''}
            </span>
            <div
              className={cn(
                'w-full rounded-t-md transition-all duration-300',
                isFuture
                  ? 'bg-[color-mix(in_srgb,var(--app-fill)_50%,transparent)]'
                  : isBest
                    ? 'bg-[var(--app-accent)]'
                    : count > 0
                      ? 'bg-[color-mix(in_srgb,var(--app-accent)_40%,transparent)]'
                      : 'bg-[var(--app-fill)]'
              )}
              style={{ height: `${heightPercent}%` }}
            />
            <span
              className={cn(
                'text-[10px] font-medium',
                isBest ? 'text-[var(--app-accent)] font-bold' : isFuture ? 'text-muted-foreground/40' : 'text-muted-foreground'
              )}
            >
              {monthNames[i][0]}
            </span>
          </div>
        )
      })}
    </div>
  )
}

/** Weekday 7-bar vertical chart */
function WeekdayBarChart({
  counts,
  bestIndex,
}: {
  counts: number[]
  bestIndex: number
}) {
  const days = ['S', 'M', 'T', 'W', 'T', 'F', 'S']
  const maxCount = Math.max(...counts, 1)

  return (
    <div className="flex h-36 items-end gap-2.5 pt-4">
      {counts.map((count, i) => {
        const heightPercent = Math.max(8, Math.round((count / maxCount) * 100))
        const isBest = i === bestIndex && count > 0

        return (
          <div key={i} className="flex flex-1 flex-col items-center gap-1.5 h-full justify-end">
            <span className="year-number text-[10px] font-semibold text-muted-foreground tabular-nums">
              {count > 0 ? count : ''}
            </span>
            <div
              className={cn(
                'w-full rounded-t-md transition-all duration-300',
                isBest ? 'bg-[var(--app-accent)]' : count > 0 ? 'bg-[color-mix(in_srgb,var(--app-accent)_40%,transparent)]' : 'bg-[var(--app-fill)]'
              )}
              style={{ height: `${heightPercent}%` }}
            />
            <span className={cn('text-[11px] font-medium', isBest ? 'text-[var(--app-accent)] font-bold' : 'text-muted-foreground')}>
              {days[i]}
            </span>
          </div>
        )
      })}
    </div>
  )
}

/** Interactive SVG sparkline curve with scrubbing */
function InteractiveSparkline({
  data,
  monthNames,
  tint = 'var(--primary)',
  onScrub,
}: {
  data: Array<{ month: number; value: number }>
  monthNames: string[]
  tint?: string
  onScrub: (index: number | null) => void
}) {
  if (data.length === 0) return null
  const width = 600
  const height = 120
  const padY = 16

  const values = data.map(d => d.value)
  const min = Math.min(...values)
  const max = Math.max(...values)
  const range = max > min ? max - min : Math.max(max, 1)

  const points = data.map((d, i) => {
    const x = data.length > 1 ? (i / (data.length - 1)) * (width - 40) + 20 : width / 2
    const y = data.length > 1
      ? height - padY - ((d.value - min) / range) * (height - 2 * padY)
      : height / 2
    return { x, y, month: d.month, value: d.value }
  })

  // Build SVG path
  const pathD = data.length > 1
    ? points.reduce((acc, pt, i) => (i === 0 ? `M ${pt.x} ${pt.y}` : `${acc} L ${pt.x} ${pt.y}`), '')
    : `M 20 ${points[0].y} L ${width - 20} ${points[0].y}`

  const areaD = data.length > 1
    ? `${pathD} L ${points[points.length - 1].x} ${height} L ${points[0].x} ${height} Z`
    : `${pathD} L ${width - 20} ${height} L 20 ${height} Z`

  const gradId = `sparkline-gradient-${tint.replace(/[^a-zA-Z0-9]/g, '')}`

  return (
    <div className="w-full">
      <svg
        viewBox={`0 0 ${width} ${height}`}
        className="w-full overflow-visible"
        onMouseLeave={() => onScrub(null)}
      >
        <defs>
          <linearGradient id={gradId} x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor={tint} stopOpacity="0.25" />
            <stop offset="100%" stopColor={tint} stopOpacity="0.0" />
          </linearGradient>
        </defs>

        {/* Gradient fill */}
        <path className="year-line-fill" d={areaD} fill={`url(#${gradId})`} />

        {/* Stroke line */}
        <path
          className="year-line"
          pathLength={1}
          d={pathD}
          fill="none"
          stroke={tint}
          strokeWidth="3"
          strokeLinecap="round"
          strokeLinejoin="round"
        />

        {/* Interactive points */}
        {points.map((pt, i) => (
          <g key={i} className="cursor-pointer group" onMouseEnter={() => onScrub(i)}>
            <circle
              cx={pt.x}
              cy={pt.y}
              r="4.5"
              fill="var(--background)"
              stroke={tint}
              strokeWidth="2"
              className="transition group-hover:scale-125"
            />
            <circle cx={pt.x} cy={pt.y} r="18" fill="transparent" />
          </g>
        ))}
      </svg>

      {/* Month labels under points */}
      <div className="flex justify-between px-2 pt-2 text-[11px] font-medium text-muted-foreground">
        {data.map((d, i) => (
          <span key={i} className="cursor-pointer hover:text-foreground" onClick={() => onScrub(i)}>
            {monthNames[d.month]}
          </span>
        ))}
      </div>
    </div>
  )
}

/** Mini sparkline for exercise list */
function MiniSparkline({ data, tint = 'var(--primary)' }: { data: number[]; tint?: string }) {
  if (data.length < 2) return null
  const width = 64
  const height = 24
  const min = Math.min(...data)
  const max = Math.max(...data)
  const range = max > min ? max - min : 1

  const points = data.map((v, i) => {
    const x = (i / (data.length - 1)) * (width - 4) + 2
    const y = height - 3 - ((v - min) / range) * (height - 6)
    return `${x},${y}`
  })

  return (
    <svg width={width} height={height} className="overflow-visible">
      <polyline
        className="year-line is-mini"
        pathLength={1}
        fill="none"
        stroke={tint}
        strokeWidth="2"
        strokeLinecap="round"
        strokeLinejoin="round"
        points={points.join(' ')}
      />
    </svg>
  )
}
