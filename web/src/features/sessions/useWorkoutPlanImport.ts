import { useConvex, useMutation } from 'convex/react'
import { anyApi } from 'convex/server'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { importWorkoutPlan, type WorkoutPlan } from './planned-workout'
import type { CatalogExercise } from './workout-session'

/** Shared by chat-card approvals and the saved-plan detail page. */
export function useWorkoutPlanImport() {
  const convex = useConvex()
  const create = useMutation(anyApi.home.createSession)
  const add = useMutation(anyApi.sessions.addExerciseToSession)
  return async (plan: WorkoutPlan) => {
    const catalog = await convex.query(anyApi.exercises.listAllExercisesWithCategoriesAndActivations, {}) as CatalogExercise[]
    return importWorkoutPlan(plan, {
      catalog,
      getSession: async () => {
        const unfinished = await convex.query(anyApi.home.unfinishedSession, {}) as { hasUnfinished?: boolean } | undefined
        const created = (await create({ startedAt: Date.now() })) as { _id: string }
        if (!unfinished?.hasUnfinished) {
          trackEvent(ANALYTICS_EVENTS.workoutStarted, { source: 'plan' })
        }
        return created._id
      },
      addExercise: (sessionId, exerciseId) => add({ sessionId, exerciseId }),
      store: (key, value) => window.sessionStorage.setItem(key, value),
    })
  }
}
