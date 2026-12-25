import { useWeightUnit } from './useWeightUnit'
import { AppIcon } from '../../components/icons/AppIcon'
import { useCallback, useEffect, useMemo, useRef, useState, type MouseEvent as ReactMouseEvent, type ReactNode } from 'react'
import { useConvex, useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { appHref } from '../../app-paths'
import { useDeviceSetting } from '../../app/device-settings'
import { RecentSearches } from '../../components/RecentSearches'
import { useSearchHistory } from '../../components/search-history'
import { askCoach } from '../coach/ask-coach'
import { isCoachQuestion } from '../coach/coach-question'
import { BodyMap } from '../../components/BodyMap'
import { Empty, Loading, Page } from '../../app/DetailPage'
import { ExerciseIconTile, exerciseNameColor } from '../../components/ExerciseIcon'
import { goBack, navigate, registerNavigationGuard } from '../../navigation'

import { TYPE_LABELS, TYPE_ORDER, hasWork, metricsKind, snapshotExercises, setSummary, type ServerSession, type CatalogExercise, type DraftExercise } from '../sessions/workout-session'
import { matchesExercise, readExerciseFilterMode, saveExerciseFilterMode, useExerciseCatalog } from '../exercises/ExerciseCatalog'
import { ExerciseCardView } from '../exercises/ExerciseCardView'
import { LinkedWorkout } from './LinkedWorkout'
import { partnerOnlyExercises, useWorkoutLink } from './linked-workout'
import { useSessionDraft } from '../sessions/useSessionDraft'
import { ExerciseSheetHost } from './ExerciseLogSheet'
import { SessionSummaryView } from './SessionSummaryView'
import { isScriptedDemo } from '../demo/demo'

const api = anyApi
const BREAK_SECONDS = 180

function timeLabel(value: number) {
  return new Date(value).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
}

function toDateInput(value: number) {
  const date = new Date(value)
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`
}

function toTimeInput(value: number) {
  const date = new Date(value)
  return `${String(date.getHours()).padStart(2, '0')}:${String(date.getMinutes()).padStart(2, '0')}`
}

/** Moves `source` to the given HH:MM on its own day. */
function withTime(source: number, time: string) {
  const [hours, minutes] = time.split(':').map(Number)
  const date = new Date(source)
  if (!Number.isFinite(hours) || !Number.isFinite(minutes)) return source
  date.setHours(hours, minutes, 0, 0)
  return date.getTime()
}

/** Moves `source` to the given YYYY-MM-DD, keeping its time of day. */
function withDay(source: number, day: string) {
  const [year, month, date] = day.split('-').map(Number)
  if (!year || !month || !date) return source
  const next = new Date(source)
  next.setFullYear(year, month - 1, date)
  return next.getTime()
}

function elapsedLabel(start: number, now: number) {
  const total = Math.max(0, Math.floor((now - start) / 60000))
  const hours = Math.floor(total / 60)
  const minutes = total % 60
  const minutesText = `${minutes} ${minutes === 1 ? 'min' : 'mins'}`
  return hours > 0 ? `${hours} ${hours === 1 ? 'hour' : 'hours'} ${minutesText}` : minutesText
}

function breakLabel(seconds: number) {
  const abs = Math.abs(Math.trunc(seconds))
  return `${seconds < 0 ? '+' : ''}${Math.floor(abs / 60)}:${String(abs % 60).padStart(2, '0')}`
}

function useNow(intervalMs: number) {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const id = window.setInterval(() => setNow(Date.now()), intervalMs)
    return () => window.clearInterval(id)
  }, [intervalMs])
  return now
}

function errorText(error: unknown) {
  const message = error instanceof Error ? error.message : String(error)
  // Convex wraps server errors as "[CONVEX M(...)] ... Uncaught Error: <message>".
  return message.match(/Uncaught Error: ([^\n]+)/)?.[1] ?? message
}

/** Body map items for the sets logged in this draft, weighted by each exercise's muscle activation. */
function useSessionMuscles(exercises: DraftExercise[], catalog: CatalogExercise[] | undefined) {
  return useMemo(() => {
    const byId = new Map(catalog?.map((exercise) => [exercise.id, exercise]))
    const muscles = new Map<string, { id: string; name: string; sets: number; activationWeightedSets: number; exercises: { name: string; sets: number }[] }>()
    for (const exercise of exercises) {
      const sets = exercise.sets.filter((set) => hasWork(set.metrics)).length
      if (!sets) continue
      for (const activation of byId.get(exercise.exerciseId)?.muscleActivations ?? []) {
        const weighted = sets * activation.activationPercent / 100
        if (weighted <= 0) continue
        const current = muscles.get(activation.muscleGroupId) ?? { id: activation.muscleGroupId, name: activation.muscleName, sets: 0, activationWeightedSets: 0, exercises: [] }
        current.sets += weighted
        current.activationWeightedSets += weighted
        current.exercises.push({ name: exercise.name, sets })
        muscles.set(activation.muscleGroupId, current)
      }
    }
    return [...muscles.values()]
  }, [exercises, catalog])
}

/** "6 @ 135 lb" with the "@" and unit set lighter, as in the iOS rows. */
export function SetSummaryText({ text }: { text: string }) {
  return <>{text.split(/(\s?@\s?|\s(?:lb|kg|sec|min|reps?|mi|km)\b)/).map((part, i) => i % 2 ? <span key={i} className="session-sets-unit">{part.trim() === '@' ? ' @ ' : part.trim()}</span> : part)}</>
}

function SessionExerciseList({ exercises, onOpen }: { exercises: DraftExercise[]; onOpen: (key: string) => void }) {
  const unit = useWeightUnit()
  if (exercises.length === 0) return <div className="detail-card session-empty-exercises"><strong>No exercises yet</strong><span>Add exercises below to build this workout.</span></div>
  return <div className="session-exercises">{exercises.map((exercise) => {
    const logged = exercise.sets.filter((set) => hasWork(set.metrics))
    return <button className="session-exercise session-exercise-button" key={exercise.key} onClick={() => onOpen(exercise.key)} aria-label={`${exercise.name}, ${logged.length} ${logged.length === 1 ? 'set' : 'sets'}`}>
      <ExerciseIconTile plain exercise={{ name: exercise.name, icon: exercise.icon, exerciseType: exercise.exerciseType }} color={exerciseNameColor(exercise.name)} className="session-exercise-icon" />
      <span className="session-exercise-copy">
        <strong>{exercise.name}</strong>
        <span className="session-sets">{logged.length === 0 ? 'No sets logged yet' : logged.map((set, i) => <span key={set.key}>{i > 0 && ', '}<SetSummaryText text={setSummary(set.metrics, unit)} /></span>)}</span>
      </span>
      <span className="session-exercise-open" aria-hidden="true"><AppIcon name="sfArrowRight" size={17} /></span>
    </button>
  })}</div>
}

/** The "add exercises" catalog: one scrolling row per muscle group, most recently used first. */
function ExerciseCatalog({ catalog, added, onPick }: { catalog: ReturnType<typeof useExerciseCatalog>; added: Set<string>; onPick: (exercise: CatalogExercise) => void }) {
  const section = useRef<HTMLElement>(null)
  const [search, setSearch] = useState('')
  const [focused, setFocused] = useState(false)
  const history = useSearchHistory('exercises')
  const ai = useDeviceSetting('ai')
  const [type, setType] = useState('All')
  const [mode, setMode] = useState(readExerciseFilterMode)
  const [now] = useState(() => Date.now())
  const types = useMemo(() => ['All', ...[...new Set(catalog?.exercises.map((exercise) => exercise.exerciseType))].sort((a, b) => (TYPE_ORDER.indexOf(a) + 1 || 99) - (TYPE_ORDER.indexOf(b) + 1 || 99))], [catalog])
  const scopes = mode === 'types' ? types : ['All', ...(catalog?.groups.map(group => group.name) ?? [])]
  const query = search.trim().toLowerCase()
  const rows = (catalog?.groups ?? []).filter(group => mode !== 'muscles' || type === 'All' || group.name === type)
    .map((group) => ({ ...group, exercises: group.exercises.filter((exercise) => matchesExercise(exercise, query, group.name, TYPE_LABELS[exercise.exerciseType] ?? exercise.exerciseType) && (mode !== 'types' || type === 'All' || exercise.exerciseType === type)) }))
    .filter((group) => group.exercises.length > 0)

  // A request, or a search with no matches, can go to Coach instead.
  const offersCoach = ai && query !== '' && catalog !== undefined && (rows.length === 0 || isCoachQuestion(search))

  return <section ref={section} className="detail-section session-catalog" aria-labelledby="session-catalog-title">
    <h2 id="session-catalog-title" className="session-catalog-title">Add exercises</h2>
    <div className="session-catalog-dock">
      <div className="session-catalog-fade" aria-hidden="true"><span /><span /><span /><span /></div>
      <div className="session-chips session-catalog-filters" role="group" aria-label={mode === 'types' ? 'Exercise types' : 'Muscle groups'}>{scopes.map((value) => <button key={value} className={type === value ? 'is-selected' : ''} aria-pressed={type === value} onClick={() => setType(value)}>{mode === 'types' ? TYPE_LABELS[value] ?? value : value}</button>)}</div>
      <div className="session-catalog-bar">
        <button type="button" className="session-catalog-mode" aria-label={mode === 'types' ? 'Filter by muscle instead' : 'Filter by type instead'} title={mode === 'types' ? 'Showing types' : 'Showing muscles'} onClick={() => { const value = mode === 'types' ? 'muscles' : 'types'; setMode(value); saveExerciseFilterMode(value); setType('All') }}><AppIcon name="sfFilter" size={22} /></button>
        <div className="exercise-search session-catalog-search"><AppIcon name="sfSearch" size={20} /><input type="search" aria-label="Search exercises" placeholder="Search exercises" value={search}
          onBlur={() => setFocused(false)}
          onKeyDown={(event) => {
            if (event.key !== 'Enter' || event.nativeEvent.isComposing || !query) return
            history.record(search)
            if (offersCoach) askCoach(search.trim())
            else event.currentTarget.blur()
          }}
          onFocus={() => {
            setFocused(true)
            if (!window.matchMedia('(max-width: 767px)').matches) return
            const catalog = section.current
            if (catalog && catalog.getBoundingClientRect().top > window.innerHeight / 2) catalog.scrollIntoView({ block: 'start' })
          }}
          onChange={(event) => setSearch(event.target.value)} /></div>
        <a className="session-catalog-mode session-catalog-create" href={appHref('/exercises/new')} aria-label="Create exercise"><AppIcon name="sfFigureAdd" size={24} /></a>
      </div>
    </div>
    {focused && !search && <RecentSearches queries={history.queries} onPick={setSearch} onClear={history.clear} />}
    {offersCoach && <button type="button" className="app-glass-capsule session-ask-coach" onClick={() => { history.record(search); askCoach(search.trim()) }}><AppIcon name="sfSparkles" size={17} />Ask Coach</button>}
    {catalog === undefined ? <Loading /> : rows.length === 0 ? <p className="detail-empty-copy">No exercises match{search ? ` “${search}”` : ' this filter'}.</p> : rows.map((group) => <div className="session-catalog-row" key={group.name} role="group" aria-label={group.name}>
      <h3>{group.name}<AppIcon name="sfChevronRight" size={15} /></h3>
      <div className="session-catalog-shelf">{group.exercises.map((exercise) => {
        const isAdded = added.has(exercise.id)
        return <button key={exercise.id} className="exercise-catalog-card" onClick={() => { if (query) history.record(search); onPick(exercise) }} aria-label={isAdded ? `${exercise.name}, in this session` : `Add ${exercise.name}`}>
          <ExerciseCardView exercise={exercise} now={now} added={isAdded} />
        </button>
      })}</div>
    </div>)}
  </section>
}

function SignInPrompt({ title }: { title: string }) {
  return <Page title={title}><Empty title="Sign in to log workouts"><p>Track every set, weight and rep from your browser.</p><a className="detail-button" href={appHref(`${window.location.pathname}?signin=1`)}>Sign in</a></Empty></Page>
}

/** `/session`: the live workout. Edits autosave to the active session, like the iOS app. */
export function CurrentSessionPage({ isGuest = false }: { isGuest?: boolean }) {
  const unfinished = useQuery(api.home.unfinishedSession, isGuest ? 'skip' : {}) as { hasUnfinished: boolean; session?: { id: string } } | undefined
  const sessionId = unfinished?.session?.id
  const session = useQuery(api.sessions.getMineByIdWithSets, sessionId ? { sessionId } : 'skip') as ServerSession | null | undefined
  const catalog = useExerciseCatalog(isGuest, !isGuest)
  const createSession = useMutation(api.home.createSession)
  const commit = useMutation(api.sessions.commitWorkoutSnapshot)
  const deleteSession = useMutation(api.sessions.deleteSession)
  const updateStart = useMutation(api.sessions.updateActiveSessionStartTime)
  const setRestTimer = useMutation(api.sessions.setSessionRestTimer)
  const convex = useConvex()
  const draft = useSessionDraft(session?.status === 'active' ? session : undefined)
  const link = useWorkoutLink(session?.status === 'active' ? sessionId : undefined, draft.exercises)
  const otherExercises = useMemo(() => partnerOnlyExercises(draft.exercises ?? [], link), [draft.exercises, link])
  const [manageLink, setManageLink] = useState(false)
  const [summary, setSummary] = useState<{ sessionId: string; startedAt: number; endedAt: number; exercises: DraftExercise[] } | null>(null)
  const muscles = useSessionMuscles(summary?.exercises ?? draft.exercises ?? [], catalog?.exercises)
  const now = useNow(1000)
  const [saveState, setSaveState] = useState<'idle' | 'saving' | 'saved' | 'error'>('idle')
  const [error, setError] = useState('')
  const [starting, setStarting] = useState(false)
  const [confirmingEnd, setConfirmingEnd] = useState(false)
  const [finishing, setFinishing] = useState(false)
  const [confirmDiscard, setConfirmDiscard] = useState(false)
  const [editingStart, setEditingStart] = useState<string | null>(null)
  const skipLeaveSave = useRef(false)
  const savedRevision = useRef(0)
  const saving = useRef<Promise<void> | null>(null)
  const latest = useRef(draft)
  const loggedSetKeys = useRef<Set<string> | null>(null)
  const trackedSessionId = useRef<string | null>(null)
  const expiredBreakStartedAt = useRef<number | null>(null)
  useEffect(() => { latest.current = draft })

  useEffect(() => {
    const currentId = sessionId ?? null
    if (currentId !== trackedSessionId.current) {
      trackedSessionId.current = currentId
      loggedSetKeys.current = null
      expiredBreakStartedAt.current = null
    }
    if (session?.status === 'active' && loggedSetKeys.current === null) {
      loggedSetKeys.current = new Set(
        session.exercises.flatMap((exercise) =>
          exercise.sets
            .filter((set) => set.metrics && hasWork(set.metrics))
            .map((set) => set.clientSetId ?? set._id),
        ),
      )
    }
  }, [session, sessionId])

  const save = useCallback(async (endedAt?: number) => {
    const final = endedAt !== undefined
    while (saving.current) await saving.current
    const current = latest.current
    if (!sessionId || !current.exercises) return
    if (!final && current.revision === savedRevision.current) return
    const revision = current.revision
    const removals = [...current.removed]
    const exercises = current.exercises
    // Finishing drops empty sets; exercises left without any are removed, like the iOS end flow.
    const kept = final ? exercises.filter((exercise) => exercise.sets.some((set) => hasWork(set.metrics))) : exercises
    if (final) removals.push(...exercises.filter((exercise) => !kept.includes(exercise) && exercise.sessionExerciseId).map((exercise) => exercise.sessionExerciseId!))
    const run = (async () => {
      setSaveState('saving')
      try {
        await commit({
          sessionId,
          complete: final,
          ...(endedAt !== undefined ? { endedAt } : {}),
          pruneMissingExercises: false,
          removedSessionExerciseIds: removals,
          exercises: snapshotExercises(kept, final),
        })
        if (loggedSetKeys.current) {
          for (const exercise of kept) {
            const kind = metricsKind(exercise.exerciseType)
            for (const set of exercise.sets) {
              if (!hasWork(set.metrics) || loggedSetKeys.current.has(set.key)) continue
              loggedSetKeys.current.add(set.key)
              trackEvent(ANALYTICS_EVENTS.setLogged, { kind })
            }
          }
        }
        savedRevision.current = revision
        if (!final) {
          const server = await convex.query(api.sessions.getMineByIdWithSets, { sessionId }) as ServerSession | null
          if (server) latest.current.adoptServerIds(server, removals)
        }
        setSaveState('saved')
        setError('')
      } catch (saveError) {
        setSaveState('error')
        setError(errorText(saveError))
        throw saveError
      }
    })()
    saving.current = run.catch(() => undefined).finally(() => { saving.current = null })
    await run
    return kept
  }, [commit, convex, sessionId])

  useEffect(() => {
    const flush = async () => { if (!skipLeaveSave.current) await save() }
    const unregister = registerNavigationGuard(flush)
    return () => {
      unregister()
      // Browser Back can unmount without passing through in-app navigation.
      void flush().catch(() => undefined)
    }
  }, [save])

  // Autosave shortly after each change.
  useEffect(() => {
    if (!draft.exercises || draft.revision === savedRevision.current || finishing) return
    const id = window.setTimeout(() => { void save().catch(() => undefined) }, 700)
    return () => window.clearTimeout(id)
  }, [draft.exercises, draft.revision, finishing, save])

  // Flush pending edits if the tab closes mid-set.
  useEffect(() => {
    const onLeave = (event: BeforeUnloadEvent) => {
      if (!skipLeaveSave.current && latest.current.revision !== savedRevision.current) { event.preventDefault(); void save().catch(() => undefined) }
    }
    window.addEventListener('beforeunload', onLeave)
    return () => window.removeEventListener('beforeunload', onLeave)
  }, [save])

  const breakStartedAt = session?.status === 'active' ? session.activeTimerStartedAt : undefined
  const breakDuration = session?.status === 'active' ? (session.activeTimerDurationSeconds ?? BREAK_SECONDS) : BREAK_SECONDS
  const breakRemaining = breakStartedAt != null ? breakDuration - (now - breakStartedAt) / 1000 : null

  useEffect(() => {
    if (breakStartedAt == null || breakRemaining == null) return
    if (breakRemaining <= 0 && breakRemaining > -10 && expiredBreakStartedAt.current !== breakStartedAt) {
      expiredBreakStartedAt.current = breakStartedAt
      trackEvent(ANALYTICS_EVENTS.restTimerExpired, { duration_seconds: breakDuration })
    }
  }, [breakDuration, breakRemaining, breakStartedAt])

  if (summary) return <SessionSummaryView {...summary} muscles={muscles} catalog={catalog?.exercises} />
  if (isGuest) return <SignInPrompt title="Session" />
  if (unfinished === undefined || (sessionId && session === undefined)) return <Page title="Session"><Loading /></Page>

  if (!sessionId || !session || session.status !== 'active') {
    return <Page title="Session"><Empty title="No workout in progress"><p>Start a session to log sets as you train. It syncs with the SGym app on your phone.</p>
      <button className="detail-button" disabled={starting} onClick={async () => {
        setStarting(true); setError('')
        try {
          await createSession({ startedAt: Date.now() })
          trackEvent(ANALYTICS_EVENTS.workoutStarted, { source: 'session' })
        } catch (startError) { setError(errorText(startError)) } finally { setStarting(false) }
      }}><AppIcon name="playCircle" size={18} />{starting ? 'Starting…' : 'Start session'}</button>
      {error && <p className="detail-error" role="alert">{error}</p>}
    </Empty></Page>
  }

  const added = new Set(draft.exercises?.map((exercise) => exercise.exerciseId))
  const hasExercises = (draft.exercises?.length ?? session.exercises.length) > 0
  const endLabel = hasExercises ? 'End Session' : 'Cancel Session'
  const endAction = hasExercises ? finish : discard
  // "Recommended next": recently used exercises from the open exercise's muscle groups first, none already in the workout.
  const openExerciseId = draft.exercises?.find((exercise) => exercise.key === draft.openKey)?.exerciseId
  const recommended = (catalog?.groups ?? [])
    .map((group) => ({ group, related: group.exercises.some((exercise) => exercise.id === openExerciseId) }))
    .sort((a, b) => Number(b.related) - Number(a.related))
    .flatMap(({ group, related }) => group.exercises.map((exercise) => ({ ...exercise, reason: related ? `Also ${group.name.toLowerCase()}` : group.name, related })))
    .filter((exercise, index, all) => !added.has(exercise.id) && all.findIndex((item) => item.id === exercise.id) === index)
    .sort((a, b) => Number(b.related) - Number(a.related) || (b.lastUsed ?? 0) - (a.lastUsed ?? 0))
    .slice(0, 4)

  async function finish() {
    skipLeaveSave.current = true
    setFinishing(true); setError('')
    try {
      const endedAt = Date.now()
      const activeExercises = await save(endedAt) ?? []
      const setCount = activeExercises.reduce((total, exercise) => total + exercise.sets.filter((set) => hasWork(set.metrics)).length, 0)
      trackEvent(ANALYTICS_EVENTS.workoutFinished, {
        exercise_count: activeExercises.length,
        set_count: setCount,
        duration_seconds: Math.max(0, Math.round((endedAt - session!.startedAt) / 1000)),
      })
      if (setCount > 0) {
        setSummary({ sessionId: sessionId!, startedAt: session!.startedAt, endedAt, exercises: activeExercises })
      } else {
        void navigate(`/sessions/${encodeURIComponent(sessionId!)}`, { replace: true })
      }
    } catch (finishError) {
      skipLeaveSave.current = false
      setError(errorText(finishError)); setFinishing(false); setConfirmingEnd(false)
    }
  }

  async function discard() {
    skipLeaveSave.current = true
    setFinishing(true); setError('')
    try {
      await deleteSession({ sessionId })
      navigate('/dashboard', { replace: true })
    } catch (discardError) {
      skipLeaveSave.current = false
      setError(errorText(discardError)); setFinishing(false)
    }
  }

  function toggleBreak(restart = false) {
    const startingBreak = restart || breakRemaining == null
    const startedAt = Date.now()
    void setRestTimer({ sessionId: sessionId!, activeTimerStartedAt: startingBreak ? startedAt : null, ...(startingBreak ? { activeTimerDurationSeconds: breakDuration } : {}) })
      .then(() => {
        if (startingBreak) {
          trackEvent(ANALYTICS_EVENTS.restTimerStarted, {
            duration_seconds: breakDuration,
            expires_at_ms: startedAt + breakDuration * 1000,
          })
        }
      })
      .catch((timerError: unknown) => setError(errorText(timerError)))
  }

  return <Page title="Session" action={<div className="session-nav-actions"><SaveIndicator state={saveState} /><SessionFeaturesMenu onManageLink={isScriptedDemo ? undefined : () => setManageLink(true)} /></div>}>
    <div className="session-control-strip" onClick={(event) => { if (!(event.target as Element).closest('.session-end-control')) setConfirmingEnd(false) }}>
      <button className="session-control" onClick={() => toggleBreak()} aria-label={breakRemaining == null ? `Start ${breakDuration / 60} minute break` : 'Reset break timer'}>
        {breakRemaining == null
          ? <><AppIcon name="sfPlayCircleFill" size={24} className="session-break-icon" /><span>{breakDuration % 60 === 0 ? `${breakDuration / 60} min` : `${breakDuration} sec`} break</span></>
          : <><strong className={`session-break-time ${breakRemaining < 0 ? 'is-overdue' : ''}`}>{breakLabel(breakRemaining)}</strong><span>Reset</span></>}
      </button>
      {editingStart == null
        ? <button className="session-control session-elapsed" onClick={() => setEditingStart(toTimeInput(session.startedAt))} aria-label={`Change session start time. Started ${timeLabel(session.startedAt)}`}>
          <small>Started {timeLabel(session.startedAt)}</small><strong>{elapsedLabel(session.startedAt, now)}</strong>
        </button>
        : <form className="session-control session-elapsed is-editing" onSubmit={async (event) => {
          event.preventDefault()
          const startedAt = withTime(session.startedAt, editingStart)
          try { await updateStart({ sessionId, startedAt: startedAt > Date.now() ? startedAt - 86400000 : startedAt }); setEditingStart(null) } catch (startError) { setError(errorText(startError)) }
        }}>
          <small>Start time</small>
          <input type="time" aria-label="Start time" value={editingStart} onChange={(event) => setEditingStart(event.target.value)} autoFocus />
          <span className="session-inline-actions"><button type="button" onClick={() => setEditingStart(null)}>Cancel</button><button type="submit">Save</button></span>
        </form>}
      <button className={`session-control session-end-control ${confirmingEnd ? 'is-confirming' : ''}`} disabled={finishing} onClick={() => confirmingEnd ? void endAction() : setConfirmingEnd(true)} aria-label={confirmingEnd ? (hasExercises ? 'Confirm ending session' : 'Confirm cancelling session') : endLabel}>
        {hasExercises || confirmingEnd
          ? <AppIcon name={confirmingEnd ? 'sfCheckmark' : 'sfStopCircleFill'} size={confirmingEnd ? 22 : 24} className="session-end-icon" />
          : <span className="session-cancel-icon"><AppIcon name="sfXmark" size={11} /></span>}
        <span>{finishing ? 'Saving…' : confirmingEnd ? 'Confirm' : endLabel}</span>
      </button>
    </div>
    {error && <p className="detail-error session-save-error" role="alert">{error}</p>}
    <div className={`detail-card session-body-map is-live${muscles.length === 0 ? ' is-empty' : ''}`}>
      <span className="session-map-pill"><AppIcon name="symCalendar" size={17} />This session</span>
      <BodyMap items={muscles} period="this session" caption={<>This session <b>•</b> {muscles.length} muscles</>} />
    </div>
    {/* iOS shows no title on the live workout; keep it for screen readers. */}
    <h1 className="session-title is-untitled">{session.title?.trim() || 'New Session'}</h1>
    {draft.exercises === null ? <Loading /> : <SessionExerciseList exercises={draft.exercises} onOpen={draft.setOpenKey} />}
    <ExerciseCatalog catalog={catalog} added={added} onPick={draft.addExercise} />
    <div className="session-actions">
      {confirmDiscard
        ? <div className="session-delete-confirm"><span>Discard this workout?</span><button className="detail-button is-secondary is-danger" disabled={finishing} onClick={() => void discard()}>Discard</button><button className="detail-button is-secondary" onClick={() => setConfirmDiscard(false)}>Cancel</button></div>
        : <button className="session-delete" onClick={() => setConfirmDiscard(true)}><AppIcon name="close" size={15} />Discard workout</button>}
    </div>
    {!isScriptedDemo && <LinkedWorkout
      open={manageLink}
      onClose={() => setManageLink(false)}
      sessionId={sessionId}
      beforeLink={async () => { await save() }}
      link={link}
      otherExercises={otherExercises}
      onOpenExercise={key => { setManageLink(false); draft.setOpenKey(key) }}
    />}
    <ExerciseSheetHost draft={draft} sessionId={sessionId} link={link} otherExercises={otherExercises} fullScreen rest={{ remaining: breakRemaining, duration: breakDuration, onToggle: () => toggleBreak(true) }} recommendations={{ exercises: recommended, onPick: draft.addExercise }} />
  </Page>
}

/** The grid button at the top right, as on iOS: the workout tools that exist on the web. */
function SessionFeaturesMenu({ onManageLink }: { onManageLink?: () => void }) {
  const close = (event: ReactMouseEvent<HTMLDetailsElement>) => { if ((event.target as Element).closest('[role=menuitem]')) event.currentTarget.open = false }
  return <details className="session-features" onClick={close}>
    <summary className="session-glass-circle" aria-label="Workout tools"><AppIcon name="sfGrid" size={22} /></summary>
    <div className="session-features-menu" role="menu">
      {onManageLink && <button type="button" role="menuitem" onClick={onManageLink}><AppIcon name="people" size={18} />Workout together</button>}
      <a role="menuitem" href={appHref('/sessions')}><AppIcon name="clock" size={18} />Workout history</a>
      <a role="menuitem" href={appHref('/planned-workouts')}><AppIcon name="clipboard" size={18} />Workout plans</a>
      <a role="menuitem" href={appHref('/chat')}><AppIcon name="sfSparkles" size={18} />Coach</a>
    </div>
  </details>
}

function SaveIndicator({ state }: { state: 'idle' | 'saving' | 'saved' | 'error' }) {
  const label = state === 'saving' ? 'Saving…' : state === 'saved' ? 'Saved' : state === 'error' ? 'Not saved' : ''
  return <span className={`session-save-indicator is-${state}`} role="status" aria-live="polite">{label}</span>
}

/** `/sessions/:id/edit`: edits a completed workout in place. Nothing is written until Save, like iOS "Confirm Edit". */
export function EditSessionPage({ sessionId, isGuest = false }: { sessionId: string; isGuest?: boolean }) {
  const session = useQuery(api.sessions.getMineByIdWithSets, isGuest ? 'skip' : { sessionId }) as ServerSession | null | undefined
  const catalog = useExerciseCatalog(isGuest, !isGuest)
  const commit = useMutation(api.sessions.commitWorkoutSnapshot)
  const draft = useSessionDraft(session?.status === 'completed' ? session : undefined)
  const muscles = useSessionMuscles(draft.exercises ?? [], catalog?.exercises)
  const [times, setTimes] = useState<{ start: number; end: number } | null>(null)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const [today] = useState(() => toDateInput(Date.now()))
  const back = `/sessions/${encodeURIComponent(sessionId)}`

  if (session && session.status === 'completed' && times === null) {
    setTimes({ start: session.startedAt, end: session.endedAt ?? session.startedAt })
  }
  const dirty = draft.revision > 0 || (times != null && session != null && (times.start !== session.startedAt || times.end !== (session.endedAt ?? session.startedAt)))

  useEffect(() => {
    if (!dirty || saving) return
    const onLeave = (event: BeforeUnloadEvent) => event.preventDefault()
    window.addEventListener('beforeunload', onLeave)
    return () => window.removeEventListener('beforeunload', onLeave)
  }, [dirty, saving])

  if (isGuest) return <SignInPrompt title="Edit session" />
  if (session === undefined) return <Page title="Edit session" back={back}><Loading /></Page>
  if (session === null) return <Page title="Edit session" back={back}><Empty title="Session unavailable"><p>It may have been deleted, or it belongs to another account.</p><a href={appHref('/dashboard')}>Back to dashboard</a></Empty></Page>
  if (session.status === 'active') return <Page title="Edit session" back={back}><Empty title="This workout is still in progress"><a className="detail-button" href={appHref('/session')}>Continue session</a></Empty></Page>
  if (session.status !== 'completed' || !times || !draft.exercises) return <Page title="Edit session" back={back}><Empty title="This session can’t be edited" /></Page>

  const exercises = draft.exercises
  const added = new Set(exercises.map((exercise) => exercise.exerciseId))
  const title = session.title?.trim() || exercises.slice(0, 2).map((exercise) => exercise.name).join(', ') || 'Workout'

  async function save() {
    setSaving(true); setError('')
    try {
      await commit({
        sessionId,
        startedAt: times!.start,
        endedAt: times!.end,
        complete: false,
        pruneMissingExercises: true,
        removedSessionExerciseIds: draft.removed,
        exercises: snapshotExercises(exercises, false),
      })
      navigate(back, { replace: true })
    } catch (saveError) {
      setError(errorText(saveError)); setSaving(false)
    }
  }

  const setStart = (start: number) => setTimes((current) => current && { start, end: Math.max(current.end, start) })
  const setEnd = (end: number) => setTimes((current) => current && { ...current, end: Math.max(end, current.start) })

  const actions: ReactNode = <span className="session-nav-actions">
    <button className="session-nav-text" onClick={() => goBack(back)} disabled={saving}>Cancel</button>
    <button className="session-nav-text is-primary" onClick={() => void save()} disabled={saving}>{saving ? 'Saving…' : 'Save'}</button>
  </span>

  return <Page title="Edit session" back={back} action={actions}>
    <div className="session-control-strip is-editing">
      <label className="session-control session-time-editor is-date"><small>Date</small><input type="date" value={toDateInput(times.start)} max={today} onChange={(event) => {
        const start = withDay(times.start, event.target.value)
        setTimes({ start, end: start + (times.end - times.start) })
      }} /></label>
      <label className="session-control session-time-editor"><small>Start</small><input type="time" value={toTimeInput(times.start)} onChange={(event) => setStart(withTime(times.start, event.target.value))} /></label>
      <label className="session-control session-time-editor"><small>End</small><input type="time" value={toTimeInput(times.end)} onChange={(event) => {
        // An end time earlier than the start means the workout ran past midnight.
        const end = withTime(times.start, event.target.value)
        setEnd(end < times.start ? end + 86400000 : end)
      }} /></label>
    </div>
    {error && <p className="detail-error session-save-error" role="alert">{error}</p>}
    <h1 className="session-title">{title}</h1>
    <SessionExerciseList exercises={exercises} onOpen={draft.setOpenKey} />
    {muscles.length > 0 && <div className="detail-card session-body-map is-after-list"><BodyMap items={muscles} period="this session" caption={<>This session <b>•</b> {muscles.length} muscles</>} /></div>}
    <ExerciseCatalog catalog={catalog} added={added} onPick={draft.addExercise} />
    <ExerciseSheetHost draft={draft} sessionId={sessionId} />
  </Page>
}
