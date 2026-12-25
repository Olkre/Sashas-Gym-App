import { useWeightUnit } from './useWeightUnit'
import { displayWeight, weightText, type WeightUnit } from './weight-unit'
import { AppIcon } from '../../components/icons/AppIcon'
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { usePaginatedQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ExerciseIconTile, exerciseNameColor } from '../../components/ExerciseIcon'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { ProgressChart, type ProgressPoint } from '../../components/mcp-ui'
import { PlannedSetSuggestions } from '../history/PlannedWorkoutControls'
import { useSessionDraft } from '../sessions/useSessionDraft'
import { emptyMetrics, hasWork, metricsKind, newKey, type DraftExercise, type DraftSet, type Metrics } from '../sessions/workout-session'
import { ExercisePager } from './ExercisePager'
import { PartnerExerciseSets, PartnerSidePicker } from './LinkedWorkout'
import { firstName, partnersOf, type Partner, type WorkoutLink } from './linked-workout'
import { demoHistory, isScriptedDemo } from '../demo/demo'
import { SetRowReordering } from './SetRowReordering'
import { HistoryChart, type ChartSession } from './HistoryChart'
import { LiftPercentile } from '../exercises/LiftPercentile'
import { percentileLift } from '../exercises/percentile-lift'
import type { CatalogExercise } from '../sessions/workout-session'
import { setRecord, SetRowView, strengthMarks, type HistoryEntry, type HistoryState } from './SetRowView'

/** Hidden for now (2026-12-15). Flip to true to bring the "Check form" chip back. */
const SHOW_CHECK_FORM_CHIP = false

const api = anyApi
const CHART_SESSIONS = 12

/** Earlier workouts with this exercise, newest first, without the session being edited. */
function useExerciseHistory(exerciseId: string, excludeSessionId?: string, linkedUserId?: string, enabled = true): HistoryState {
  const args = !enabled || isScriptedDemo ? 'skip' : {
    exerciseId,
    ...(linkedUserId && excludeSessionId ? { linkedUserId, linkedSessionId: excludeSessionId } : {}),
  }
  const history = usePaginatedQuery(api.sessions.getExerciseHistoryPage, args, { initialNumItems: 30 })
  const pagesLoaded = useRef(1)
  const results = history.results as HistoryEntry[]
  const entries = useMemo(() => results.filter((entry) => entry.session_id !== excludeSessionId).slice(0, CHART_SESSIONS), [results, excludeSessionId])
  useEffect(() => {
    if (history.status === 'CanLoadMore' && entries.length < CHART_SESSIONS && pagesLoaded.current < 6) {
      pagesLoaded.current += 1
      history.loadMore(30)
    }
  }, [entries.length, history])
  const demo = useMemo(() => isScriptedDemo ? demoHistory(exerciseId) : null, [exerciseId])
  return demo ? { entries: demo, status: 'Exhausted' } : { entries, status: history.status }
}

/** Earlier workouts for this exercise, drawn with the coach chat's working-weight chart. */
function PreviousWorkoutsChart({ exercise, history }: { exercise: DraftExercise; history: HistoryState }) {
  const unit = useWeightUnit()
  const { entries, status } = history
  const kind = metricsKind(exercise.exerciseType)
  const label = (date: string) => new Date(date).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
  const oldestFirst = [...entries].reverse()
  const loading = status === 'LoadingFirstPage' || (entries.length === 0 && status !== 'Exhausted')
  const heading = <h3 className="session-history-title">Previously</h3>
  if (loading) return <>{heading}<div className="session-history is-loading" role="status">Loading previous workouts…</div></>

  if (kind === 'strength') {
    // Fast Gym's chart: earlier workouts oldest first, then this one as "Current".
    const strengthSets = (sets: { metrics?: Metrics }[]) => sets.flatMap((set) => set.metrics?.kind === 'strength' && ((set.metrics.reps ?? 0) > 0 || (set.metrics.weightLb ?? 0) > 0)
      ? [{ reps: set.metrics.reps ?? 0, weight: displayWeight(set.metrics.weightLb ?? 0, unit) }] : [])
    const sessions: ChartSession[] = oldestFirst.map((entry, index) => ({ id: `h${index}-${entry.date}`, date: new Date(entry.date), sets: strengthSets(entry.sets) }))
      .filter((session) => session.sets.length > 0)
    const current = strengthSets(exercise.sets.filter((set) => hasWork(set.metrics)))
    if (current.length > 0) sessions.push({ id: 'current', date: null, sets: current, current: true })
    if (sessions.length === 0) return <>{heading}<p className="session-history-empty">No previous workouts with this exercise yet.</p></>
    return <HistoryChart sessions={sessions} unit={unit} />
  }
  if (entries.length === 0) return <>{heading}<p className="session-history-empty">No previous workouts with this exercise yet.</p></>

  const timeUnit = kind === 'holds' ? 'sec' : 'min'
  const value = (metrics?: Metrics) => kind === 'holds' ? metrics?.durationSeconds ?? 0 : metrics?.durationMinutes ?? 0
  const points: ProgressPoint[] = oldestFirst.map((entry) => ({ label: label(entry.date), value: Math.max(0, ...entry.sets.map((set) => value(set.metrics))) }))
  return <>{heading}<div className="session-history"><ProgressChart title="Previously" metric={kind === 'holds' ? 'Longest hold' : 'Longest session'} unit={timeUnit} chartType="prs" points={points} /></div></>
}

export type RestTimer = { remaining: number | null; duration: number; onToggle: () => void }

function clock(seconds: number) {
  const abs = Math.abs(Math.trunc(seconds))
  return `${seconds < 0 ? '+' : ''}${Math.floor(abs / 60)}:${String(abs % 60).padStart(2, '0')}`
}

/** Fast Gym's history suggestions use a recurring warm-up when available. */
function nextSetSuggestion(exercise: DraftExercise, history: HistoryState, accepted: Record<number, string>) {
  const logged = exercise.sets.filter((set) => hasWork(set.metrics))
  if (logged.length !== exercise.sets.length) return undefined
  const recent = history.entries.slice(0, 6).flatMap(({ sets }) => {
    const strength = sets.flatMap(({ metrics }) => metrics?.kind === 'strength'
      ? [{ reps: Math.round(metrics.reps ?? 0), weightLb: metrics.weightLb ?? 0 }] : [])
    if (!strength.length) return []
    const peak = Math.max(...strength.map((set) => set.weightLb))
    const workingStart = strength.findIndex((set) => set.weightLb >= peak * .98)
    const warmups = strength.slice(0, workingStart)
    return [{ key: warmups.map((set) => Math.round(set.weightLb * 2)).join(','), sets: [...warmups.slice(0, 8), ...strength.slice(workingStart, workingStart + 6)] }]
  })
  if (!recent.length) return undefined
  const counts = new Map<string, number>()
  for (const session of recent) counts.set(session.key, (counts.get(session.key) ?? 0) + 1)
  const previous = recent.reduce((best, session) => counts.get(session.key)! > counts.get(best.key)! ? session : best).sets
  const matches = (set: DraftSet, target: typeof previous[number]) => Math.round(set.metrics.reps ?? 0) === target.reps && Math.abs((set.metrics.weightLb ?? 0) - target.weightLb) < .26
  let index = logged.findIndex((set, slot) => !previous[slot] || (set.key !== accepted[slot] && !matches(set, previous[slot])))
  if (index < 0) index = logged.length
  else {
    const last = logged.at(-1)!
    let matched = previous.length - 1
    while (matched >= 0 && !matches(last, previous[matched])) matched -= 1
    index = matched >= 0 ? matched + 1 : logged.length
  }
  const target = previous[index]
  return target && { ...target, index }
}

/** The suggested next set with a glowing outline: accept to log it, or dismiss. */
function SuggestedSetRow({ reps, weightLb, unit, onAccept, onDismiss }: { reps: number; weightLb: number; unit: WeightUnit; onAccept: () => void; onDismiss: () => void }) {
  const shownWeight = weightText(displayWeight(weightLb, unit))
  return <div className="session-suggested-set" role="group" aria-label={`Suggested next set: ${reps} reps at ${shownWeight} ${unit}`}>
    <AppIcon name="sfSparkle" size={22} className="session-suggested-icon" />
    <span className="session-set-summary is-suggested"><span className="ruler-chip">{reps}</span><span>@</span><span className="ruler-chip">{shownWeight}</span><span>{unit}</span></span>
    <span className="session-set-actions">
      <button type="button" className="session-icon-button is-strong" onClick={onAccept} aria-label="Log suggested set"><AppIcon name="sfCheckmark" size={22} /></button>
      <button type="button" className="session-icon-button is-strong" onClick={onDismiss} aria-label="Dismiss suggestion"><AppIcon name="sfXmark" size={19} /></button>
    </span>
  </div>
}

function PartnerExerciseContent({ exercise, partner, sessionId, active }: {
  exercise: DraftExercise
  partner: Partner
  sessionId?: string
  active: boolean
}) {
  const history = useExerciseHistory(exercise.exerciseId, sessionId, partner.person.userId, active)
  const shared = partner.exercises.find(item => item.exerciseId === exercise.exerciseId)
  const name = firstName(partner.person)
  return <div className="linked-exercise-side" hidden={!active}>
    {shared
      ? <PartnerExerciseSets key={shared._id} exercise={shared} history={history} name={name} sessionId={sessionId} />
      : <p className="session-sheet-note">{name} hasn’t added this exercise yet.</p>}
    {active && <PreviousWorkoutsChart exercise={{
      ...exercise,
      sets: shared?.sets.map(set => ({ key: set._id, metrics: set.metrics, notes: set.notes })) ?? [],
    }} history={history} />}
  </div>
}

/** The exercise sheet, laid out like iOS: icon, rest timer and close; the name; sets; then earlier workouts. */
export function ExerciseLogSheet({
  exercise,
  exercises = [],
  onSelectExercise,
  sessionId,
  onChange,
  onRemove,
  onClose,
  fullScreen = false,
  rest,
  recommendations,
  link,
  partnerOnly = false,
}: {
  exercise: DraftExercise
  exercises?: DraftExercise[]
  onSelectExercise?: (key: string) => void
  sessionId?: string
  onChange: (exercise: DraftExercise) => void
  onRemove: () => void
  onClose: () => void
  fullScreen?: boolean
  rest?: RestTimer
  recommendations?: Recommendations
  link?: WorkoutLink
  partnerOnly?: boolean
}) {
  const unit = useWeightUnit()
  const [panel, setPanel] = useState<'recommend' | 'form' | 'percentile' | null>(null)
  const togglePanel = (value: NonNullable<typeof panel>) => setPanel((open) => open === value ? null : value)
  const [suggestionsDismissed, setSuggestionsDismissed] = useState(false)
  const [acceptedSuggestions, setAcceptedSuggestions] = useState<Record<number, string>>({})
  const [confirmRemove, setConfirmRemove] = useState(false)
  const partners = partnersOf(link).filter(partner => partner.sessionStatus === 'active')
  const [side, setSide] = useState<string | null>(() =>
    partnerOnly ? partners.find(partner => partner.exercises.some(item => item.exerciseId === exercise.exerciseId))?.person.userId ?? null : null)
  const selected = partners.some(partner => partner.person.userId === side) ? side : null
  const kind = metricsKind(exercise.exerciseType)
  const history = useExerciseHistory(exercise.exerciseId, sessionId)
  const marks = useMemo(() => strengthMarks(history.entries), [history.entries])
  const [recordToast, setRecordToast] = useState<{ message: string; visible: boolean } | null>(null)
  const recordTimer = useRef<number | undefined>(undefined)
  const shownRecord = useRef<string | null>(null)
  const dismissRecord = () => {
    window.clearTimeout(recordTimer.current)
    shownRecord.current = null
    setRecordToast((toast) => toast && { ...toast, visible: false })
  }
  useEffect(() => () => window.clearTimeout(recordTimer.current), [])
  // Opens with every logged set collapsed, like iOS; an unfinished last set opens.
  const [expanded, setExpanded] = useState<string | null>(() => {
    const last = exercise.sets[exercise.sets.length - 1]
    return last && !hasWork(last.metrics) ? last.key : null
  })
  const [focus, setFocus] = useState<'reps' | 'weight' | undefined>()
  const lift = kind === 'strength' ? percentileLift(exercise.name, exercise.exerciseType ?? '') : undefined
  const checksForm = SHOW_CHECK_FORM_CHIP && kind === 'strength' && /squat|bench press|deadlift/i.test(exercise.name)
  const recommended = recommendations?.exercises.slice(0, 4) ?? []
  const suggestion = kind === 'strength' && !suggestionsDismissed ? nextSetSuggestion(exercise, history, acceptedSuggestions) : undefined
  const currentIndex = exercises.findIndex((item) => item.key === exercise.key)
  const prevExercise = currentIndex > 0 ? exercises[currentIndex - 1] : null
  const nextExercise = currentIndex >= 0 && currentIndex < exercises.length - 1 ? exercises[currentIndex + 1] : null

  const checkRecord = (next: DraftSet, previous?: DraftSet) => {
    const record = setRecord(next.metrics, marks, unit)
    if (!record) return
    const before = previous && setRecord(previous.metrics, marks, unit)
    const crossed = (record.weightRecord && !before?.weightRecord) || (record.repsRecord && (!before?.repsRecord || before.weight !== record.weight))
    if (!crossed && (shownRecord.current !== next.key || record.message === before?.message)) return
    shownRecord.current = next.key
    setRecordToast({ message: record.message, visible: true })
    window.clearTimeout(recordTimer.current)
    recordTimer.current = window.setTimeout(dismissRecord, 3500)
  }
  const updateSet = (key: string, change: (set: DraftSet) => DraftSet) => {
    const previous = exercise.sets.find((set) => set.key === key)
    if (!previous) return
    const next = change(previous)
    if (kind !== 'strength') {
      const duration = (metrics: Metrics) => metrics.durationSeconds ?? metrics.durationMinutes ?? 0
      if (!duration(previous.metrics) && duration(next.metrics) > 0) rest?.onToggle()
    }
    checkRecord(next, previous)
    onChange({ ...exercise, sets: exercise.sets.map((set) => set.key === key ? next : set) })
  }
  const moveSet = (from: string, to: string) => {
    const index = exercise.sets.findIndex(set => set.key === from)
    const target = exercise.sets.findIndex(set => set.key === to)
    if (index < 0 || target < 0 || index === target) return
    const sets = [...exercise.sets]
    const [moved] = sets.splice(index, 1)
    sets.splice(target, 0, moved)
    onChange({ ...exercise, sets })
  }
  const addSet = (template?: DraftSet, expand = true) => {
    const key = newKey()
    let metrics = emptyMetrics(kind)
    if (template) {
      metrics = { ...template.metrics }
    } else if (suggestion) {
      metrics = { kind: 'strength', reps: suggestion.reps, weightLb: suggestion.weightLb }
      trackEvent(ANALYTICS_EVENTS.setSuggestionAccepted, { source: 'history', kind })
      setAcceptedSuggestions(current => ({ ...current, [suggestion.index]: key }))
    } else if (kind === 'strength') {
      const source = exercise.sets.at(-1)?.metrics ?? history.entries[0]?.sets[0]?.metrics
      metrics = { kind, reps: Math.max(1, source?.reps ?? 8), weightLb: source?.weightLb ?? 0 }
    } else {
      const draft = exercise.sets.find(set => !hasWork(set.metrics))
      if (draft) {
        setExpanded(draft.key)
        return
      }
    }
    const newSet = { key, metrics, notes: template?.notes }
    checkRecord(newSet)
    onChange({ ...exercise, sets: [...exercise.sets, newSet] })
    if (kind === 'strength' || template) rest?.onToggle()
    if (!template) {
      setExpanded(expand ? key : null)
      setFocus(undefined)
    }
  }

  return <ExercisePager close={onClose} fullScreen={fullScreen}
    previous={prevExercise && onSelectExercise ? () => onSelectExercise(prevExercise.key) : undefined}
    next={nextExercise && onSelectExercise ? () => onSelectExercise(nextExercise.key) : undefined}>
      <header className="session-sheet-header">
        <ExerciseIconTile plain exercise={{ name: exercise.name, icon: exercise.icon, exerciseType: exercise.exerciseType }} color="#0088ff" className="session-sheet-icon" />
        <span className="session-sheet-spacer" />
        {rest && <button type="button" className={`session-sheet-rest${rest.remaining != null ? ' is-running' : ''}${rest.remaining != null && rest.remaining < 0 ? ' is-overdue' : ''}`} onClick={rest.onToggle} aria-label={rest.remaining == null ? 'Start rest timer' : 'Restart rest timer'}>
          <AppIcon name={rest.remaining == null ? 'sfPlayCircleFill' : 'sfTimer'} size={22} />
          <span>{clock(rest.remaining ?? rest.duration)}</span>
        </button>}
        <button className="session-sheet-close" onClick={onClose} aria-label="Close"><AppIcon name="sfXmark" size={19} /></button>
      </header>
      {/* Focus starts on the name, so no button shows a focus ring when the sheet opens. */}
      <h2 className="session-sheet-title" id="session-sheet-title" tabIndex={-1} data-autofocus>{exercise.name}</h2>
      {partners.length > 0 && <PartnerSidePicker {...{ link, exercise, partners, selected }} onSelect={setSide} />}
      {partners.map(partner => <PartnerExerciseContent key={partner.person.userId} exercise={exercise} partner={partner} sessionId={sessionId} active={selected === partner.person.userId} />)}
      {selected === null && (partnerOnly ? <p className="session-sheet-note">You haven’t added this exercise yet.</p> : <>
      <div className="session-record-toast" data-visible={recordToast?.visible === true} aria-hidden={!recordToast?.visible} role="status">
        {recordToast && <button type="button" tabIndex={recordToast.visible ? 0 : -1} onClick={dismissRecord}>
          <AppIcon name="trophy" size={28} />
          <span><strong>You beat your PR!</strong><small>{recordToast.message}</small></span>
        </button>}
      </div>
      {!isScriptedDemo && <PlannedSetSuggestions sessionId={sessionId} exercise={exercise} onChange={onChange} />}
      <SetRowReordering keys={exercise.sets.map(set => set.key)} onMove={moveSet} renderRow={(key, index, handle) => <SetRowView
          set={exercise.sets[index]}
          exerciseId={exercise.exerciseId}
          exerciseType={exercise.exerciseType}
          index={index}
          kind={kind}
          marks={marks}
          expanded={expanded === key}
          focus={expanded === key ? focus : undefined}
          onToggle={(open, field) => { setExpanded(open ? key : null); setFocus(field) }}
          onChange={(change) => updateSet(key, change)}
          onCopy={() => addSet(exercise.sets[index])}
          reorderHandle={handle}
          onMoveUp={index > 0 ? () => moveSet(key, exercise.sets[index - 1].key) : undefined}
          onMoveDown={index < exercise.sets.length - 1 ? () => moveSet(key, exercise.sets[index + 1].key) : undefined}
          onRemove={() => onChange({ ...exercise, sets: exercise.sets.filter((item) => item.key !== key) })}
        />} />
      {suggestion && <SuggestedSetRow {...suggestion} unit={unit}
        onDismiss={() => setSuggestionsDismissed(true)}
        onAccept={() => addSet(undefined, false)} />}
      <button className="session-add-set" onClick={() => addSet()}><span className="session-add-set-icon"><AppIcon name="sfPlus" size={18} /></span>Add set</button>
      {/* iOS chips under Add set. */}
      <div className="session-sheet-chips">
        {recommended.length > 0 && <button type="button" className={`ios-chip${panel === 'recommend' ? ' is-open' : ''}`} aria-expanded={panel === 'recommend'} onClick={() => togglePanel('recommend')}><AppIcon name="sfSparkles" size={15} />Recommended next</button>}
        {checksForm && <button type="button" className={`ios-chip${panel === 'form' ? ' is-open' : ''}`} aria-expanded={panel === 'form'} onClick={() => togglePanel('form')}><AppIcon name="sfCameraViewfinder" size={16} />Check form</button>}
        {lift && <button type="button" className={`ios-chip${panel === 'percentile' ? ' is-open' : ''}`} aria-expanded={panel === 'percentile'} onClick={() => togglePanel('percentile')}><AppIcon name="sfChartBar" size={15} />Strength percentile</button>}
      </div>
      {panel === 'recommend' && recommendations && <div className="session-recommend">
        <header><strong>Recommended next</strong><button type="button" className="session-glass-circle is-compact" onClick={() => setPanel(null)} aria-label="Dismiss recommendations"><AppIcon name="sfXmark" size={12} /></button></header>
        <div className="session-recommend-tiles">{recommended.map((item) => <button type="button" key={item.id} className="session-recommend-tile" onClick={() => recommendations.onPick(item)}>
          <ExerciseIconTile plain exercise={{ name: item.name, icon: item.icon ?? null, exerciseType: item.exerciseType }} color={exerciseNameColor(item.name)} className="session-recommend-icon" />
          <strong>{item.name}</strong>
          <small>{item.reason}</small>
        </button>)}</div>
      </div>}
      {panel === 'form' && <p className="session-sheet-note">Form check films your set with the iPhone camera and tracks the bar. Open {exercise.name} in the SGym iPhone app to use it.</p>}
      {panel === 'percentile' && lift && <div className="session-percentile"><LiftPercentile key={exercise.exerciseId} lift={lift} recentSets={history.entries.slice(0, 24).flatMap((entry) => entry.sets.flatMap((set) => set.metrics?.kind === 'strength' && (set.metrics.weightLb ?? 0) > 0 ? [{ weightLb: set.metrics.weightLb!, reps: set.metrics.reps ?? 0 }] : []))} /></div>}
      <PreviousWorkoutsChart exercise={exercise} history={history} />
      <div className="session-sheet-footer">
        {confirmRemove
          ? <div className="session-delete-confirm"><span>Remove {exercise.name}?</span><button className="detail-button is-secondary is-danger" onClick={onRemove}>Remove</button><button className="detail-button is-secondary" onClick={() => setConfirmRemove(false)}>Cancel</button></div>
          : <button className="session-delete" onClick={() => setConfirmRemove(true)}><AppIcon name="trash" size={15} />Remove exercise</button>}
      </div>
      </>)}
  </ExercisePager>
}

export type Recommendations = { exercises: (CatalogExercise & { reason: string })[]; onPick: (exercise: CatalogExercise) => void }

export function ExerciseSheetHost({ draft, sessionId, fullScreen = false, rest, recommendations, link, otherExercises }: {
  fullScreen?: boolean
  sessionId?: string
  draft: ReturnType<typeof useSessionDraft>
  rest?: RestTimer
  recommendations?: Recommendations
  link?: WorkoutLink
  otherExercises?: DraftExercise[]
}) {
  const own = draft.exercises?.find((exercise) => exercise.key === draft.openKey)
  const open = own ?? otherExercises?.find(exercise => exercise.key === draft.openKey)
  const { setOpenKey } = draft
  const close = useCallback(() => setOpenKey(null), [setOpenKey])
  if (!open) return null
  return <ExerciseLogSheet
    key={open.key}
    sessionId={sessionId}
    fullScreen={fullScreen}
    link={link}
    partnerOnly={!own}
    rest={rest}
    recommendations={recommendations}
    exercise={open}
    exercises={draft.exercises ?? []}
    onSelectExercise={setOpenKey}
    onChange={(next) => draft.update((current) => current.map((item) => item.key === next.key ? next : item))}
    onRemove={() => draft.removeExercise(open.key)}
    onClose={close}
  />
}
