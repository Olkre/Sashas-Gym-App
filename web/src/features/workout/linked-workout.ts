import { useMemo } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { DEMO_EXERCISES, isScriptedDemo } from '../demo/demo'
import type { DraftExercise, Metrics } from '../sessions/workout-session'

export type Person = { userId: string; name: string; imageUrl: string | null }
type PartnerSet = { _id: string; metrics: Metrics; notes?: string }
export type PartnerExercise = { _id: string; exerciseId: string; exerciseName: string; exerciseType: string; sets: PartnerSet[] }
export type Partner = { person: Person; sessionStatus: string; isHost: boolean; exercises: PartnerExercise[] }
export type WorkoutLink = {
  me?: Person | null
  invitation: { id: string; person: Person } | null
  friendExercises: PartnerExercise[]
  friendSessionStatus: string | null
  /** Every partner (up to three). Older deployments only send the fields above. */
  partners?: Partner[]
  isHost?: boolean
  canInvite?: boolean
  maxParticipants?: number
}

export function partnersOf(link?: WorkoutLink): Partner[] {
  if (!link) return []
  if (link.partners) return link.partners
  if (!link.invitation) return []
  return [{ person: link.invitation.person, sessionStatus: link.friendSessionStatus ?? 'completed', isHost: false, exercises: link.friendExercises }]
}

export function firstName(person: Person) {
  return person.name.trim().split(/\s+/)[0] || person.name
}

function demoWorkoutLink(ownExercises: DraftExercise[]): WorkoutLink {
  const partner: Partner = {
    person: { userId: 'demo-max', name: 'Max', imageUrl: null },
    sessionStatus: 'active',
    isHost: false,
    exercises: DEMO_EXERCISES.slice(0, 2).map(({ names, sets }, index) => {
      const own = ownExercises.find(exercise => names.includes(exercise.name))
      const id = `demo-max-${index}`
      return {
        _id: id,
        exerciseId: own?.exerciseId ?? id,
        exerciseName: own?.name ?? names[0],
        exerciseType: own?.exerciseType ?? 'strength',
        sets: sets.map((metrics, setIndex) => ({
          _id: `${id}-${setIndex}`,
          metrics: { ...metrics, weightLb: Math.max(0, (metrics.weightLb ?? 0) - 10) },
        })),
      }
    }),
  }
  return { invitation: null, friendExercises: [], friendSessionStatus: null, partners: [partner] }
}

export function useWorkoutLink(sessionId: string | undefined, ownExercises: DraftExercise[] | null) {
  const real = useQuery(anyApi.sessionInvites.state, sessionId && !isScriptedDemo ? { sessionId } : 'skip') as WorkoutLink | undefined
  const demo = useMemo(() => isScriptedDemo ? demoWorkoutLink(ownExercises ?? []) : undefined, [ownExercises])
  return demo ?? real
}

export function partnerOnlyExercises(own: DraftExercise[], link?: WorkoutLink): DraftExercise[] {
  const exerciseIds = new Set(own.map(exercise => exercise.exerciseId))
  return partnersOf(link).filter(partner => partner.sessionStatus === 'active').flatMap(partner =>
    partner.exercises.flatMap(exercise => {
      if (exerciseIds.has(exercise.exerciseId)) return []
      exerciseIds.add(exercise.exerciseId)
      return [{ key: exercise._id, exerciseId: exercise.exerciseId, name: exercise.exerciseName, exerciseType: exercise.exerciseType, icon: null, sets: [] }]
    }))
}
