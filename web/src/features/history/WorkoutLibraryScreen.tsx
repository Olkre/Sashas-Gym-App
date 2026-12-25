import { useMemo, useState } from 'react'
import { usePaginatedQuery, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { appHref } from '../../app-paths'
import { AppIcon } from '../../components/icons/AppIcon'
import { Button } from '../../components/ui/button'
import { PlansColorIcon } from '../../app/sidebar-icons'
import { TabEmpty, TabPage } from '../../app/TabPage'
import { muscleThumbnails } from '../coach/coach-muscle-thumbnail'
import { useExerciseCatalog } from '../exercises/ExerciseCatalog'
import { LibraryFooter, LibraryPage, LibraryRow } from './LibraryPage'
import { planMuscleIds } from './plan-muscles'
import { SavedWorkoutEditorScreen as SavedWorkoutEditor } from './SavedWorkoutEditorScreen'
import { navigate } from '../../navigation'

type Plan = {
  id: string; title: string; scheduledFor: string | null; createdAt: number; exerciseCount: number; targetCount?: number
  exerciseNames?: string[]; exercises?: { exerciseId: string | null; exerciseName: string; sets: unknown[] }[]
}

const plural = (count: number, word: string) => `${count} ${word}${count === 1 ? '' : 's'}`

function planDate(plan: Plan) {
  if (plan.scheduledFor) {
    const scheduled = new Date(`${plan.scheduledFor}T12:00:00`)
    if (!Number.isNaN(scheduled.getTime())) return `For ${scheduled.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' })}`
    return plan.scheduledFor
  }
  return `Saved ${new Date(plan.createdAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}`
}

function planExercises(plan: Plan) {
  const names = plan.exerciseNames ?? plan.exercises?.slice(0, 4).map(exercise => exercise.exerciseName) ?? []
  if (names.length === 0) return undefined
  const more = plan.exerciseCount - names.length
  return names.join(', ') + (more > 0 ? ` +${more}` : '')
}

export function WorkoutPlansPage({ isGuest = false }: { isGuest?: boolean }) {
  const plans = usePaginatedQuery(anyApi.plannedWorkouts.listMine, isGuest ? 'skip' : {}, { initialNumItems: 20 })
  const me = useQuery(anyApi.users.me, isGuest ? 'skip' : {}) as { gender?: string } | null | undefined
  const catalog = useExerciseCatalog(isGuest, !isGuest)
  const thumbnail = useMemo(() => muscleThumbnails(me?.gender === 'female' ? 'female' : 'male'), [me?.gender])
  const [creating, setCreating] = useState(false)

  if (isGuest) return <LibraryPage selected="plans">
    <TabEmpty icon={<PlansColorIcon />} title="Your saved workouts"><p>Sign in to save and use your workouts.</p><Button size="lg" className="rounded-full" render={<a href={appHref('/planned-workouts?signin=1')} />} nativeButton={false}>Sign in</Button></TabEmpty>
  </LibraryPage>

  if (creating) return <TabPage title="New workout">
    <SavedWorkoutEditor onCancel={() => setCreating(false)} onSave={id => {
      setCreating(false)
      void navigate('/planned-workouts/' + encodeURIComponent(id))
    }} />
  </TabPage>

  const list = plans.results as Plan[]
  return <LibraryPage selected="plans" actions={<button type="button" className="app-glass-circle" aria-label="New workout" onClick={() => setCreating(true)}><AppIcon name="sfPlus" size={20} /></button>}>
    <ul className="library-list">{list.map((plan) => {
      const map = catalog && plan.exercises ? thumbnail(planMuscleIds(plan.exercises, catalog.exercises)) : ''
      return <LibraryRow
        key={plan.id}
        plan
        href={`/planned-workouts/${encodeURIComponent(plan.id)}`}
        leading={map ? <img className="library-row-map" src={map} alt="" /> : <span className="library-row-map is-empty" aria-hidden="true">{catalog && <AppIcon name="clipboard" size={20} />}</span>}
        title={plan.title}
        subtitle={planExercises(plan)}
        caption={[planDate(plan), plural(plan.exerciseCount, 'exercise'), plan.targetCount ? plural(plan.targetCount, 'set') : null].filter(Boolean).join(' · ')}
      />
    })}</ul>
    <LibraryFooter status={plans.status} count={list.length} empty="No saved plans yet" loadMore={() => plans.loadMore(20)} />
    {plans.status === 'Exhausted' && list.length === 0 && <a className="app-glass-capsule justify-self-center" href={appHref('/chat')}><AppIcon name="sparkles" size={18} />Plan with Coach</a>}
  </LibraryPage>
}
