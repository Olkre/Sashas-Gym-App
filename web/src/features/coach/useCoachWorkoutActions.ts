import { useRef, useEffect, useState } from 'react'
import { useConvex, useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { useWorkoutPlanImport } from '../sessions/useWorkoutPlanImport'
import { navigate } from '../../navigation'

type Active = { hasUnfinished: boolean; session?: { id: string; startedAt: number; durationMinutes: number } }
export function useCoachWorkoutActions(isGuest: boolean) {
  const importPlan = useWorkoutPlanImport()
  const current = useQuery(anyApi.home.unfinishedSession, isGuest ? 'skip' : {}) as Active | undefined
  const create = useMutation(anyApi.home.createSession)
  const add = useMutation(anyApi.sessions.addExerciseToSession)
  const convex = useConvex()
  const [notice, setNotice] = useState('')
  const timer = useRef<number | undefined>(undefined)
  useEffect(() => () => window.clearTimeout(timer.current), [])
  function show(message: string) {
    window.clearTimeout(timer.current)
    setNotice(message)
    timer.current = window.setTimeout(() => setNotice(''), 5000)
  }
  async function find(name: string) {
    const matches = await convex.query(anyApi.sessions.searchExercises, { search: name, limit: 5 }) as { id: string; name: string }[]
    return matches.find(e => e.name.toLowerCase() === name.toLowerCase()) ?? matches[0]
  }
  async function addExercise(name: string) {
    try {
      const exercise = await find(name)
      if (!exercise) throw new Error(`Couldn’t find “${name}” in the exercise library.`)
      const existingSessionId = current?.session?.id
      const sessionId = existingSessionId ?? ((await create({ startedAt: Date.now() })) as { _id: string })._id
      if (!existingSessionId) trackEvent(ANALYTICS_EVENTS.workoutStarted, { source: 'coach' })
      await add({ sessionId, exerciseId: exercise.id })
      show(`Added ${exercise.name} to your current workout.`)
    } catch (e) { show(e instanceof Error ? e.message : 'Could not add this exercise.') }
  }
  async function selectExercise(item: { name: string }) {
    try {
      const exercise = await find(item.name)
      if (exercise) navigate(`/exercises/${encodeURIComponent(exercise.id)}`)
      else show('This exercise is unavailable.')
    } catch { show('Could not open this exercise.') }
  }
  return { notice, addExercise, selectExercise, importPlan, hasActiveWorkout: current?.hasUnfinished ?? false,
    openSession: (id?: string) => navigate(id ? `/sessions/${encodeURIComponent(id)}` : '/session'),
    sessionContext: current?.hasUnfinished && current.session ? `The user is in an active workout started at ${new Date(current.session.startedAt).toLocaleString()} (${current.session.durationMinutes} minutes elapsed).` : undefined,
  }
}
