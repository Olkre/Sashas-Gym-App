import { AppIcon } from '../../components/icons/AppIcon'
import { Fragment, useEffect, useMemo, useRef, useState, type ComponentProps } from 'react'
import { usePaginatedQuery, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Pencil, Tag, User } from 'lucide-react'
import { appHref } from '../../app-paths'
import { Empty, Loading, Page } from '../../app/DetailPage'
import { BodyMap } from '../../components/BodyMap'
import { ExerciseIconTile } from '../../components/ExerciseIcon'
import { HistoryChart, type ChartSession } from '../workout/HistoryChart'
import { relativeDate } from '../workout/relative-date'
import { useWeightUnit } from '../workout/useWeightUnit'
import { displayWeight, weightText, type WeightUnit } from '../workout/weight-unit'
import { LiftPercentile } from './LiftPercentile'
import { percentileLift } from './percentile-lift'

const api = anyApi
const profileHref = (id: string) => `/users/${encodeURIComponent(id)}`
const date = (value: string | number) => new Date(value).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })
const typeLabel = (type: string) => type === 'smith' ? 'Smith machine' : type ? type[0].toUpperCase() + type.slice(1) : 'Exercise'

type Muscle = NonNullable<ComponentProps<typeof BodyMap>['items']>[number]
type CatalogExercise = { icon?: string | null; id: string; name: string; exerciseType: string; isArchived: boolean; categories: string[]; muscleActivations: { muscleGroupId: string; muscleName: string; activationPercent: number }[] }
type Performer = { userId: string; userName: string; userImageUrl: string | null; rank: number; label: string; kind?: string; weightLb?: number; reps?: number; score?: number; performedAt: number; isSelf: boolean }
type Overview = { exercise: { id: string; name: string; description: string | null; icon: string | null; exerciseType: string; exerciseTypeDisplay: string; authorId: string | null; authorName: string | null }; activations: { muscleGroupId: string; muscleName: string; activationPercent: number }[]; topPerformers: Performer[]; totalPerformers: number; myRecords: { label: string; performedAt: number; sessionId: string }[] }
type Metrics = { kind: string; weightLb?: number; reps?: number; durationSeconds?: number; durationMinutes?: number; distanceMiles?: number; effort?: number; quality?: number }
type HistorySet = { id: string; weight: number; reps: number; metrics?: Metrics; comments: string | null }
type Progress = { highest_weight: { weight: number; reps: number; metrics?: Metrics } | null; stats: { total_sessions: number; total_sets: number }; rep_history: { session_id: string; date: string; sets: HistorySet[] }[]; has_more_history: boolean }

function Avatar({ name, src, large = false }: { name: string; src?: string | null; large?: boolean }) {
  const [failed, setFailed] = useState(false)
  return <span className={`detail-avatar ${large ? 'is-large' : ''}`}>{src && !failed ? <img src={src} alt="" onError={() => setFailed(true)} /> : name.trim().split(/\s+/).slice(0, 2).map(p => p[0]).join('').toUpperCase() || 'M'}</span>
}

const relativeDay = (timestamp: number) => relativeDate(new Date(timestamp))
/** iOS's tight, unbreakable gaps: "6 @ 135lb" stays on one line. */
const GAP = '\u00A0'
const HAIR = '\u2060\u200A\u2060'

function HistorySetSummary({ sets, kind, unit }: { sets: HistorySet[]; kind?: string; unit: WeightUnit }) {
  return (
    <span className="history-entry-summary">
      {sets.map((set, i) => {
        const m = set.metrics
        const setKind = m?.kind ?? (['holds', 'activity', 'cardio'].includes(kind ?? '') ? kind : 'strength')
        const isStrength = setKind === 'strength'
        const reps = m?.reps ?? set.reps
        const weight = weightText(displayWeight(m?.weightLb ?? set.weight, unit))
        return (
          <Fragment key={set.id ?? i}>
            {i > 0 && <span className="dim">, </span>}<span className="history-entry-set">
            {isStrength ? (
              <>
                <strong>{reps}</strong>
                <span className="dim">{GAP}@{GAP}</span>
                <strong>{weight}</strong>
                <span className="dim">{HAIR}{unit}</span>
              </>
            ) : setKind === 'holds' ? (
              <>
                <strong>{m?.durationSeconds ?? reps}s</strong>
                <span className="dim"> hold</span>
              </>
            ) : (
              <>
                <strong>{m?.durationMinutes ?? Math.round(reps / 60)}</strong>
                <span className="dim"> min</span>
                {m?.distanceMiles != null && (
                  <>
                    <span className="dim"> · </span>
                    <strong>{m.distanceMiles}</strong>
                    <span className="dim"> mi</span>
                  </>
                )}
              </>
            )}
          </span></Fragment>
        )
      })}
    </span>
  )
}

function TimedHistoryChart({
  repHistory,
  axis,
}: {
  repHistory: Progress['rep_history']
  axis: 'Time' | 'Intensity'
}) {
  const [selectedSessionId, setSelectedSessionId] = useState<string | null>(null)
  const scrollRef = useRef<HTMLDivElement>(null)

  const chronological = useMemo(() => [...repHistory].reverse(), [repHistory])

  const sessions = useMemo(() => {
    return chronological.map((s) => {
      let value: number
      let displayValue: string
      let bestSet = s.sets[0] ?? { id: '0', reps: 0, weight: 0, comments: null }

      if (axis === 'Time') {
        let maxSeconds = 0
        for (const set of s.sets) {
          const sec = set.metrics?.durationSeconds ?? (set.metrics?.durationMinutes ? set.metrics.durationMinutes * 60 : set.reps)
          if (sec >= maxSeconds) {
            maxSeconds = sec
            bestSet = set
          }
        }
        value = maxSeconds
        displayValue = maxSeconds >= 60 ? `${Math.round(maxSeconds / 60)}m` : `${maxSeconds}s`
      } else {
        let maxEffort = 0
        for (const set of s.sets) {
          const eff = set.metrics?.effort ?? set.metrics?.quality ?? (set.metrics?.weightLb ?? set.weight)
          if (eff >= maxEffort) {
            maxEffort = eff
            bestSet = set
          }
        }
        value = maxEffort
        displayValue = `${value}`
      }

      return {
        id: s.session_id,
        date: s.date,
        sets: s.sets,
        value,
        displayValue,
        bestSet,
        isRecord: false,
      }
    })
  }, [chronological, axis])

  const sessionsWithRecord = useMemo(() => {
    let maxValue = 0
    let recordId: string | null = null
    for (const s of sessions) {
      if (s.value > maxValue) {
        maxValue = s.value
        recordId = s.id
      }
    }
    return sessions.map((s) => ({
      ...s,
      isRecord: recordId === s.id && s.value > 0,
    }))
  }, [sessions])

  const maxValue = useMemo(() => {
    return Math.max(1, ...sessionsWithRecord.map((s) => s.value))
  }, [sessionsWithRecord])

  const activeSession = useMemo(() => {
    if (selectedSessionId) {
      return sessionsWithRecord.find((s) => s.id === selectedSessionId) ?? sessionsWithRecord[sessionsWithRecord.length - 1]
    }
    return sessionsWithRecord[sessionsWithRecord.length - 1]
  }, [selectedSessionId, sessionsWithRecord])

  useEffect(() => {
    if (scrollRef.current) {
      scrollRef.current.scrollLeft = scrollRef.current.scrollWidth
    }
  }, [sessionsWithRecord.length])

  if (repHistory.length === 0) {
    return (
      <div className="chart-container-card">
        <div className="progress-empty-state">
          <div className="progress-empty-badge">
            <AppIcon name="trend" size={28} />
          </div>
          <h3>Your progress starts here</h3>
          <p>Previous set data will show up here after you log this exercise.</p>
        </div>
      </div>
    )
  }

  return (
    <div className="chart-container-card">
      <div className="chart-scroll-area" ref={scrollRef}>
        {sessionsWithRecord.map((s) => {
          const heightPercent = Math.max(12, Math.round((s.value / maxValue) * 100))
          const isSelected = activeSession?.id === s.id
          return (
            <button
              key={s.id}
              type="button"
              className={`chart-bar-column ${isSelected ? 'is-selected' : ''}`}
              onClick={() => setSelectedSessionId(s.id === selectedSessionId ? null : s.id)}
              aria-label={`${date(s.date)}: ${s.displayValue}`}
            >
              <div
                className={`chart-bar-pill ${s.isRecord ? 'is-record' : ''}`}
                style={{ height: `${heightPercent}%` }}
              >
                {heightPercent >= 24 && <span className="chart-bar-label">{s.displayValue}</span>}
              </div>
              <span className="chart-bar-date">{new Date(s.date).toLocaleDateString(undefined, { month: 'numeric', day: 'numeric' })}</span>
            </button>
          )
        })}
      </div>

      {activeSession && (
        <div className="chart-caption">
          <div className="chart-caption-header">
            <span className="chart-caption-title">
              {new Date(activeSession.date).toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric' })}
            </span>
            <span className="chart-caption-detail">
              {relativeDay(new Date(activeSession.date).getTime())}
            </span>
          </div>
          <div className="chart-caption-body">
            <HistorySetSummary sets={activeSession.sets} kind={axis === 'Time' ? 'holds' : undefined} unit="lb" />
          </div>
        </div>
      )}
    </div>
  )
}

function ExercisePreviousEntriesList({
  repHistory,
  hasMore,
  isLoading,
  onLoadMore,
  kind,
  unit,
}: {
  repHistory: Progress['rep_history']
  hasMore: boolean
  isLoading: boolean
  onLoadMore: () => void
  kind: string
  unit: WeightUnit
}) {
  const [visibleCount, setVisibleCount] = useState(5)
  if (repHistory.length === 0) return null

  const visible = repHistory.slice(0, visibleCount)
  const canShowMore = repHistory.length > visibleCount || hasMore

  function handleShowMore() {
    if (visibleCount < repHistory.length) {
      setVisibleCount((c) => c + 10)
    }
    if (hasMore) {
      onLoadMore()
    }
  }

  return (
    <div className="history-entries-card">
      {visible.map((session) => (
        <a
          key={session.session_id}
          className="history-entry-row"
          href={appHref(`/sessions/${encodeURIComponent(session.session_id)}`)}
        >
          <span className="history-entry-date">
            {new Date(session.date).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}
          </span>
          <HistorySetSummary sets={session.sets} kind={kind} unit={unit} />
          <span className="history-entry-ago">
            {relativeDay(new Date(session.date).getTime())}
          </span>
        </a>
      ))}
      {canShowMore && (
        <button
          type="button"
          className="history-show-more"
          onClick={handleShowMore}
          disabled={isLoading}
        >
          {isLoading ? 'Loading history…' : 'Show more'}
        </button>
      )}
    </div>
  )
}

export function ExerciseDetailScreen({ exerciseId, isGuest = false }: { exerciseId: string; isGuest?: boolean }) {
  const overview = useQuery(api.sessions.getExerciseOverview, isGuest ? 'skip' : { exerciseId }) as Overview | null | undefined
  const summary = useQuery(api.sessions.getExerciseProgress, isGuest ? 'skip' : { exerciseId, includeHistory: false }) as Progress | null | undefined
  const history = usePaginatedQuery(api.sessions.getExerciseHistoryPage, isGuest ? 'skip' : { exerciseId }, { initialNumItems: 20 })
  useEffect(() => {
    if (!isGuest && history.results.length === 0 && history.status === 'CanLoadMore') history.loadMore(20)
  }, [isGuest, history])
  const progress = summary == null ? summary : {
    ...summary, rep_history: history.results as Progress['rep_history'], has_more_history: history.status !== 'Exhausted',
  }
  const catalog = useQuery(api.exercises.listAllExercisesWithCategoriesAndActivations, {}) as CatalogExercise[] | undefined
  const catalogExercise = catalog?.find(e => e.id === exerciseId && !e.isArchived)
  const exercise = isGuest ? catalogExercise : (overview?.exercise ?? catalogExercise)
  const loaded = isGuest ? catalog !== undefined : (overview !== undefined || catalog !== undefined)
  const lift = !isGuest && exercise ? percentileLift(exercise.name, exercise.exerciseType) : undefined
  const recentSets = lift ? (history.results as Progress['rep_history']).slice(0, 24).flatMap(entry => entry.sets
    .filter(set => !set.metrics || set.metrics.kind === 'strength')
    .map(set => ({ weightLb: set.metrics?.weightLb ?? set.weight, reps: set.metrics?.reps ?? set.reps }))) : []
  const unit = useWeightUnit()
  const [showsPercentile, setShowsPercentile] = useState(false)
  // Oldest first, like the chart in the workout sheet.
  const chartSessions: ChartSession[] = [...(history.results as Progress['rep_history'])].reverse().map(entry => ({
    id: entry.session_id, date: new Date(entry.date),
    sets: entry.sets.filter(set => !set.metrics || set.metrics.kind === 'strength')
      .map(set => ({ reps: set.metrics?.reps ?? set.reps, weight: displayWeight(set.metrics?.weightLb ?? set.weight, unit) }))
      .filter(set => set.reps > 0 || set.weight > 0),
  })).filter(session => session.sets.length > 0)
  const activations = (isGuest ? catalogExercise?.muscleActivations : overview?.activations) ?? []
  const timed = Boolean(exercise && ['holds', 'activity', 'cardio'].includes(exercise.exerciseType))
  const [axis, setAxis] = useState<'Time' | 'Intensity'>('Time')

  const bodyItems: Muscle[] = activations.map(a => ({ id: a.muscleGroupId, name: a.muscleName, sets: a.activationPercent, activationWeightedSets: a.activationPercent, exercises: [] }))
  const categoriesList = catalogExercise?.categories?.length
    ? catalogExercise.categories
    : (overview as unknown as { topCategory?: { name?: string } })?.topCategory?.name
      ? [(overview as unknown as { topCategory?: { name?: string } }).topCategory!.name!]
      : []

  return <Page title={exercise?.name ?? 'Exercise'} heading={exercise ? '.exercise-hero-title' : undefined} back="/exercises" action={isGuest ? undefined : <a className="detail-nav-action exercise-nav-edit" href={appHref(`/exercises/${encodeURIComponent(exerciseId)}/edit`)} aria-label="Edit exercise"><Pencil size={19} /></a>}>{!loaded ? <Loading /> : !exercise ? <Empty title="Exercise unavailable"><a href={appHref('/exercises')}>Browse exercises</a></Empty> : <>
    <section className="exercise-hero">
      <ExerciseIconTile plain exercise={exercise} color="var(--ios-blue)" className="exercise-hero-tile" />
      <h1 className="exercise-hero-title">{exercise.name}</h1>
    </section>

    {lift && <>
      <div className="exercise-chips">
        <button type="button" className={`ios-chip${showsPercentile ? ' is-open' : ''}`} aria-expanded={showsPercentile} onClick={() => setShowsPercentile(open => !open)}><AppIcon name="sfChartBar" size={17} />Strength percentile</button>
      </div>
      {showsPercentile && <div className="exercise-percentile"><LiftPercentile key={exerciseId} lift={lift} recentSets={recentSets} /></div>}
    </>}

    {isGuest ? (
      <div className="detail-card detail-empty">
        <h2>Track your progress</h2>
        <p>Sign in to see your history, records, and the exercise leaderboard.</p>
        <a className="detail-button" href={appHref(`${window.location.pathname}?signin=1`)}>Sign in</a>
      </div>
    ) : progress == null ? (
      <Loading />
    ) : (
      <section className="detail-section" aria-label="Workout history and progress">
        {!timed && chartSessions.length > 0 ? <HistoryChart sessions={chartSessions} unit={unit} /> : <>
        <div className="detail-section-header">
          <h2 className="detail-section-title">Previously</h2>
          {timed && progress.rep_history.length > 0 && (
            <div className="detail-segment" role="tablist" aria-label="Chart metric">
              {(['Time', 'Intensity'] as const).map((opt) => (
                <button
                  key={opt}
                  type="button"
                  role="tab"
                  aria-selected={axis === opt}
                  className={axis === opt ? 'is-selected' : ''}
                  onClick={() => setAxis(opt)}
                >
                  {opt}
                </button>
              ))}
            </div>
          )}
        </div>
        <TimedHistoryChart repHistory={progress.rep_history} axis={axis} />
        </>}
        <div className="history-entries-wrapper">
          <ExercisePreviousEntriesList
            repHistory={progress.rep_history}
            hasMore={progress.has_more_history}
            isLoading={history.isLoading}
            onLoadMore={() => history.loadMore(20)}
            kind={exercise.exerciseType}
            unit={unit}
          />
        </div>
      </section>
    )}

    <section className="detail-section" aria-label="Muscle activation">
      <div className="detail-section-header">
        <h2 className="detail-section-title">Muscle activation</h2>
      </div>
      <div className="detail-card exercise-muscles-card">
        {activations.length === 0 ? (
          <p className="detail-empty-copy">No muscle activation data yet.</p>
        ) : (
          <div className="exercise-muscles-grid">
            <div className="exercise-muscles-map">
              <BodyMap items={bodyItems} mode="activation" />
            </div>
            <div className="activation-list">
              {activations.map(a => (
                <div key={a.muscleGroupId} className="activation-item">
                  <div className="activation-labels">
                    <span className="activation-name">{a.muscleName}</span>
                    <strong className="activation-percent">{a.activationPercent}%</strong>
                  </div>
                  <div className="activation-bar-track">
                    <div
                      className="activation-bar-fill"
                      style={{ width: `${Math.min(100, Math.max(0, a.activationPercent))}%` }}
                    />
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}
      </div>
    </section>

    {!isGuest && overview && (
      <section className="detail-section" aria-label="Exercise leaderboard">
        <div className="detail-section-header">
          <h2 className="detail-section-title">Exercise leaderboard</h2>
          <span className="detail-section-subtitle">{overview.totalPerformers} athletes</span>
        </div>
        <div className="leaderboard-card">
          {overview.topPerformers.length === 0 ? (
            <p className="detail-empty-copy">No recorded performance data yet.</p>
          ) : (
            overview.topPerformers.map(p => {
              const rowContent = (
                <>
                  <div className="leaderboard-avatar-wrapper">
                    <Avatar name={p.userName} src={p.userImageUrl} />
                    <span className={`leaderboard-rank-badge ${p.rank <= 3 ? `rank-${p.rank}` : 'rank-default'}`}>
                      {p.rank}
                    </span>
                  </div>
                  <div className="leaderboard-performer-info">
                    <span className="leaderboard-name">{p.userName}</span>
                    {p.isSelf && <span className="performer-you-badge">You</span>}
                  </div>
                  <div className="leaderboard-performance-col">
                    <span className="leaderboard-performance-value">
                      {p.kind === 'strength' && p.reps != null && p.weightLb != null ? (
                        <>
                          <strong>{p.reps}</strong> <span className="dim">@</span> <strong>{p.weightLb}</strong> <span className="dim">lb</span>
                        </>
                      ) : (
                        <strong>{p.label}</strong>
                      )}
                    </span>
                    <span className="leaderboard-performance-date">{date(p.performedAt)}</span>
                  </div>
                </>
              )
              return p.isSelf ? (
                <div key={p.userId} className="leaderboard-row is-self">
                  {rowContent}
                </div>
              ) : (
                <a key={p.userId} className="leaderboard-row" href={appHref(profileHref(p.userId))}>
                  {rowContent}
                </a>
              )
            })
          )}
        </div>
      </section>
    )}

    <section className="detail-section" aria-label="Exercise details">
      <h2 className="detail-section-title-large">Exercise details</h2>
      <div className="exercise-details-card">
        <p className={`exercise-details-description ${!overview?.exercise.description ? 'is-empty' : ''}`}>
          {overview?.exercise.description?.trim() || 'No description available.'}
        </p>
        <div className="exercise-details-divider" />
        <div className="exercise-details-row">
          <span className="exercise-details-row-icon"><Tag size={19} /></span>
          <div className="exercise-details-row-copy">
            <span className="exercise-details-row-heading">Category</span>
            <span className="exercise-details-row-value">{categoriesList.join(', ') || 'Uncategorized'}</span>
          </div>
        </div>
        <div className="exercise-details-divider" />
        <div className="exercise-details-row">
          <span className="exercise-details-row-icon"><AppIcon name="dumbbell" size={19} /></span>
          <div className="exercise-details-row-copy">
            <span className="exercise-details-row-heading">Exercise type</span>
            <span className="exercise-details-row-value">{overview?.exercise.exerciseTypeDisplay ?? typeLabel(exercise.exerciseType)}</span>
          </div>
        </div>
        {overview?.exercise.authorId && (
          <>
            <div className="exercise-details-divider" />
            <div className="exercise-details-row">
              <span className="exercise-details-row-icon"><User size={19} /></span>
              <div className="exercise-details-row-copy">
                <span className="exercise-details-row-heading">Created by</span>
                <span className="exercise-details-row-value">
                  <a href={appHref(profileHref(overview.exercise.authorId))}>{overview.exercise.authorName}</a>
                </span>
              </div>
            </div>
          </>
        )}
      </div>
    </section>

    {!isGuest && (
      <a className="exercise-bottom-edit-btn" href={appHref(`/exercises/${encodeURIComponent(exerciseId)}/edit`)}>
        <Pencil size={18} />
        <span>Edit Exercise Properties</span>
      </a>
    )}
  </>}</Page>
}
