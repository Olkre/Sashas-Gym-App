import { useCallback, useState } from 'react'
import { mergeRemoteDraft, draftFromServer, emptyMetrics, metricsKind, newKey, type ServerSession, type DraftExercise, type CatalogExercise } from './workout-session'

/** Shared draft state for both screens. Keys stay stable so the server can match retried saves. */
export function useSessionDraft(session: ServerSession | null | undefined) {
  const [exercises, setExercises] = useState<DraftExercise[] | null>(null)
  const [removed, setRemoved] = useState<string[]>([])
  const [revision, setRevision] = useState(0)
  const [openKey, setOpenKey] = useState<string | null>(null)
  const [lastSession, setLastSession] = useState<ServerSession | null>(null)
  const [seededFor, setSeededFor] = useState<string | null>(null)

  if (session && seededFor !== session._id) {
    setLastSession(session)
    setSeededFor(session._id)
    setExercises(draftFromServer(session))
    setRemoved([])
  } else if (session && lastSession && session !== lastSession) {
    setLastSession(session)
    setExercises(current => current && mergeRemoteDraft(current, lastSession, session, removed))
  }

  const update = useCallback((change: (current: DraftExercise[]) => DraftExercise[]) => {
    setExercises((current) => current && change(current))
    setRevision((value) => value + 1)
  }, [])

  const addExercise = useCallback((exercise: CatalogExercise) => {
    const existing = exercises?.find((item) => item.exerciseId === exercise.id)
    if (existing) { setOpenKey(existing.key); return }
    const key = newKey()
    const kind = metricsKind(exercise.exerciseType)
    const sets = kind === 'strength' ? [] : [{ key: newKey(), metrics: emptyMetrics(kind) }]
    update((current) => [...current, { key, exerciseId: exercise.id, name: exercise.name, exerciseType: exercise.exerciseType, icon: exercise.icon ?? null, sets }])
    setOpenKey(key)
  }, [exercises, update])

  const removeExercise = useCallback((key: string) => {
    const exercise = exercises?.find((item) => item.key === key)
    if (exercise?.sessionExerciseId) setRemoved((current) => [...current, exercise.sessionExerciseId!])
    update((current) => current.filter((item) => item.key !== key))
    setOpenKey(null)
  }, [exercises, update])

  /** Copies server ids onto draft rows after a save, so later saves and removals reference them. */
  const adoptServerIds = useCallback((server: ServerSession, sentRemovals: string[]) => {
    setRemoved((current) => current.filter((id) => !sentRemovals.includes(id)))
    setExercises((current) => current && current.map((exercise) => {
      const match = server.exercises.find((item) => item.exerciseId === exercise.exerciseId)
      if (!match) return exercise
      return {
        ...exercise,
        sessionExerciseId: match._id,
        icon: exercise.icon ?? match.icon,
        sets: exercise.sets.map((set) => set.setId ? set : { ...set, setId: match.sets.find((item) => item.clientSetId === set.key)?._id }),
      }
    }))
  }, [])

  return { exercises, removed, revision, openKey, setOpenKey, update, addExercise, removeExercise, adoptServerIds }
}
