import { useWorkoutPlanImport } from '../features/sessions/useWorkoutPlanImport'
import { workoutPlanFromBlock } from '../features/sessions/planned-workout'
import { navigate } from '../navigation'
import { sharedCoachEnabled } from '../features/coach/shared-coach-mode'
import { useEffect } from 'react'
import { useAuthToken } from '@convex-dev/auth/react'
import { useQuery } from 'convex/react'
import { configureChatHost } from '@sgym/chat/host'
import { MessageSquareLock } from 'lucide-react'
import { anyApi as api } from 'convex/server'
import { isDemo } from '../features/demo/demo'

/** Matches CHAT_OWNER_USER_ID in wrangler.jsonc, which is the real check. */
const chatOwnerUserId = 'j9740q5764v59xmwn6637kt4hd81bpvg'

/** Owner gate stays on the legacy Worker; shared Coach uses caller auth. */
export function useChatAccess(isGuest: boolean) {
  const importPlan = useWorkoutPlanImport()
  const token = useAuthToken()
  const me = useQuery(api.users.me, isGuest || sharedCoachEnabled ? 'skip' : {}) as { _id?: string } | null | undefined
  useEffect(() => {
    configureChatHost({ headers: (): Record<string, string> => (token ? { Authorization: `Bearer ${token}` } : {}) })
  }, [token])
  useEffect(() => {
    configureChatHost({ addWorkoutToSession: !isGuest && (token || isDemo) ? async (workout) => {
      const plan = workoutPlanFromBlock({
        id: workout.id,
        title: workout.title || 'Planned workout',
        exercises: workout.exercises.map(exercise => ({
          exerciseName: exercise.name,
          notes: exercise.notes,
          sets: exercise.sets.map(set => ({
            reps: set.reps,
            weightLb: set.weightLb,
            ...(exercise.exerciseType === 'cardio' || exercise.exerciseType === 'activity'
              ? { durationMinutes: set.seconds == null ? undefined : set.seconds / 60 }
              : { durationSeconds: set.seconds }),
            distanceMiles: set.miles,
          })),
        })),
      })
      if (!plan) throw new Error('This workout could not be added. Check its exercises and sets.')
      await importPlan(plan)
      navigate('/session')
    } : undefined })
    return () => configureChatHost({ addWorkoutToSession: undefined })
  }, [isGuest, token, importPlan])
  // The demo account has its own Coach (DemoCoachChat), with a small allowance.
  if (isDemo) return true
  return !isGuest && Boolean(token) && (sharedCoachEnabled || me?._id === chatOwnerUserId)
}

export function ChatUnavailable() {
  return <div className="grid min-h-svh place-items-center bg-(--page) p-6 text-center">
    <div className="grid max-w-sm justify-items-center gap-2">
      <span className="grid size-10 place-items-center rounded-xl bg-muted text-muted-foreground"><MessageSquareLock className="size-5" /></span>
      <h1 className="text-base font-semibold">{sharedCoachEnabled ? 'Sign in to use Coach' : 'Coach chat is private for now'}</h1>
      {sharedCoachEnabled
        ? <a href="/app/?signin" className="text-sm underline">Sign in</a>
        : <p className="text-sm text-muted-foreground">Coach is currently limited to the owner account.</p>}
    </div>
  </div>
}
