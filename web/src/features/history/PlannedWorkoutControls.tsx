import { useWeightUnit } from '../workout/useWeightUnit'
import { useState } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { navigate } from '../../navigation'
import { exercisePlanKey, targetLabel, type ExercisePlan, type PlannedSet, type WorkoutPlan } from '../sessions/planned-workout'
import { useWorkoutPlanImport } from '../sessions/useWorkoutPlanImport'
import { emptyMetrics, metricsKind, newKey, type DraftExercise } from '../sessions/workout-session'

const planKey = (sessionId: string) => `sgym-session-plan:${sessionId}`

export function StartPlannedWorkout({ plan, unresolvedCount }: { plan: WorkoutPlan; unresolvedCount: number }) {
  const importPlan = useWorkoutPlanImport()
  const active = useQuery(anyApi.home.unfinishedSession, {}) as { hasUnfinished: boolean } | undefined
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [confirmed, setConfirmed] = useState(false)
  async function start() {
    if (busy) return
    if (unresolvedCount && !confirmed) { setConfirmed(true); return }
    setBusy(true); setError('')
    try {
      await importPlan(plan)
      navigate('/session')
    } catch (e) { setError(e instanceof Error ? e.message : 'Could not start this plan.'); setBusy(false) }
  }
  return <div className="training-plan-start">
    {confirmed && <p role="status">Continue with the matched exercises only?</p>}
    <div className="detail-action-row">
      <button className="detail-button" disabled={busy || active === undefined || plan.exercises.length === 0} onClick={() => void start()}>
        {busy ? 'Preparing workout…' : confirmed ? 'Continue' : active?.hasUnfinished ? 'Add to current workout' : 'Start workout'}
      </button>
      {confirmed && !busy && <button className="detail-button is-secondary" onClick={() => setConfirmed(false)}>Cancel</button>}
    </div>
    {error && <p role="alert" className="detail-error">{error}</p>}
  </div>
}

export function PlannedSetSuggestions({ sessionId, exercise, onChange }: { sessionId?: string; exercise: DraftExercise; onChange: (exercise: DraftExercise) => void }) {
  const unit = useWeightUnit()
  const planId = sessionId ? window.sessionStorage.getItem(planKey(sessionId)) : null
  const plan = useQuery(anyApi.plannedWorkouts.getForLink, planId ? { plannedWorkoutId: planId } : 'skip') as WorkoutPlan | null | undefined
  let imported: ExercisePlan | null = null
  try { if (sessionId) imported = JSON.parse(window.sessionStorage.getItem(exercisePlanKey(sessionId, exercise.exerciseId)) ?? 'null') as ExercisePlan | null } catch { /* Legacy saved-plan selection remains available. */ }
  const selectedPlan = imported ? { id: imported.id, title: imported.title, exercises: [imported.exercise] } : plan
  const resolutionKey = `sgym-plan-resolved:${sessionId}:${selectedPlan?.id ?? planId}:${exercise.exerciseId}`
  const [loadedKey, setLoadedKey] = useState(resolutionKey)
  const readResolved = () => {
    try { const saved: unknown = JSON.parse(window.sessionStorage.getItem(resolutionKey) ?? '[]'); return Array.isArray(saved) ? saved.filter((key): key is string => typeof key === 'string') : [] }
    catch { return [] }
  }
  const [resolved, setResolved] = useState<string[]>(readResolved)
  if (loadedKey !== resolutionKey) { setLoadedKey(resolutionKey); setResolved(readResolved()) }
  const target = imported?.exercise ?? selectedPlan?.exercises.find(e => e.exerciseId ? e.exerciseId === exercise.exerciseId : e.exerciseName.trim().toLowerCase() === exercise.name.trim().toLowerCase())
  if (!target) return null
  const rows = target.sets.map((set, index) => ({ set, key: `${selectedPlan!.id}:${exercise.exerciseId}:${set.targetId ?? index}` })).filter(row => !resolved.includes(row.key))
  function resolve(key: string, set?: PlannedSet) {
    if (set) {
      const kind = metricsKind(exercise.exerciseType)
      trackEvent(ANALYTICS_EVENTS.setSuggestionAccepted, { source: 'planned', kind, edited: false })
      const { notes, reps, weightLb, durationSeconds, durationMinutes, distanceMiles, calories, effort, quality } = set
      const values = Object.fromEntries(Object.entries({ reps, weightLb, durationSeconds, durationMinutes, distanceMiles, calories, effort, quality }).filter(([, value]) => value !== undefined))
      const metrics = { ...emptyMetrics(kind), ...values }
      const emptyIndex = exercise.sets.findIndex(row => Object.entries(row.metrics).every(([field, value]) => ['kind', 'quality'].includes(field) || !value))
      const sets = [...exercise.sets]
      if (emptyIndex >= 0) sets[emptyIndex] = { ...sets[emptyIndex], metrics, notes }
      else sets.push({ key: newKey(), metrics, notes })
      onChange({ ...exercise, sets })
    }
    const next = [...resolved, key]
    setResolved(next)
    window.sessionStorage.setItem(resolutionKey, JSON.stringify(next))
  }
  return <section className="training-planned-sets"><h3>{selectedPlan!.title} · suggested sets</h3>{rows.length === 0 ? <p className="detail-muted">All planned sets resolved.</p> : rows.map(({ key, set }) => <div className="training-settings-link" key={key}><span>{targetLabel(set, unit)}</span><span className="detail-action-row"><button className="detail-button is-secondary" onClick={() => resolve(key, set)}>Log set</button><button className="session-nav-text" onClick={() => resolve(key)}>Skip</button></span></div>)}</section>
}
