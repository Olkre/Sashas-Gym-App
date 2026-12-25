import { useState } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { appHref } from '../../app-paths'
import { Empty, Loading, Page } from '../../app/DetailPage'
import { Button } from '../../components/ui/button'
import { targetLabel, type SavedWorkout, type WorkoutPlan } from '../sessions/planned-workout'
import { StartPlannedWorkout } from './PlannedWorkoutControls'
import { SavedWorkoutEditorScreen } from './SavedWorkoutEditorScreen'

const api = anyApi

function WorkoutPrescriptions({ plan, tracks }: { plan: WorkoutPlan; tracks?: SavedWorkout['tracks'] }) {
  return <section className="detail-section">
    <h2 className="detail-section-title-large">Exercises</h2>
    <div className="grid gap-2">
      {plan.exercises.map((exercise, index) => {
        const match = tracks?.[index]
        const groups: { description: string; count: number }[] = []
        for (const set of exercise.sets) {
          const description = targetLabel(set) + (set.notes ? ` · ${set.notes}` : '')
          const previous = groups.at(-1)
          if (previous?.description === description) previous.count += 1
          else groups.push({ description, count: 1 })
        }
        return <div key={exercise.planExerciseId ?? index} className="rounded-xl border border-border p-4">
          <h3 className="font-semibold">{match?.name ?? exercise.exerciseName}</h3>
          {tracks && !match && <p className="detail-error text-sm">Unresolved in exercise library</p>}
          {exercise.notes && <p className="detail-muted whitespace-pre-wrap">{exercise.notes}</p>}
          <ul className="mt-1 text-sm">{groups.map((group, position) => <li key={position}>{group.count} × {group.description}</li>)}</ul>
        </div>
      })}
    </div>
  </section>
}

function SavedWorkoutDetail({ plan }: { plan: SavedWorkout }) {
  const [editing, setEditing] = useState(false)
  const resolved = plan.exercises.flatMap((exercise, index) => {
    const match = plan.tracks[index]
    return match ? [{ ...exercise, exerciseId: match.id, exerciseName: match.name }] : []
  })
  const unresolved = plan.exercises.length - resolved.length
  const counts = [
    plan.workingSets ? `${plan.workingSets} working ${plan.workingSets === 1 ? 'set' : 'sets'}` : null,
    plan.prescribedSets || !(plan.workingSets || plan.timedTargets || plan.warmupSets) ? `${plan.prescribedSets} prescribed ${plan.prescribedSets === 1 ? 'set' : 'sets'}` : null,
    plan.timedTargets ? `${plan.timedTargets} timed or distance ${plan.timedTargets === 1 ? 'target' : 'targets'}` : null,
    plan.warmupSets ? `${plan.warmupSets} warm-up ${plan.warmupSets === 1 ? 'set' : 'sets'}` : null,
  ].filter(Boolean).join(' · ')

  if (editing) return <Page title="Edit saved workout" back="/planned-workouts">
    <SavedWorkoutEditorScreen plan={plan} onCancel={() => setEditing(false)} onSave={() => setEditing(false)} />
  </Page>

  return <Page title="Saved workout" back="/planned-workouts" action={<Button variant="outline" size="sm" onClick={() => setEditing(true)}>Edit</Button>}>
    <h1 className="text-2xl font-semibold">{plan.title}</h1>
    <p className="detail-muted mt-1">{[counts, plan.scheduledFor].filter(Boolean).join(' · ')}</p>
    {plan.comments && <p className="mt-3 whitespace-pre-wrap">{plan.comments}</p>}
    {unresolved > 0 && <p className="mt-3" role="status">{unresolved} unresolved {unresolved === 1 ? 'exercise' : 'exercises'}. Open Edit to choose catalog matches.</p>}
    <StartPlannedWorkout key={plan.editVersion} plan={{ ...plan, exercises: resolved }} unresolvedCount={unresolved} />
    <WorkoutPrescriptions plan={plan} tracks={plan.tracks} />
    <section className="detail-section">
      <h2 className="detail-section-title-large">Planned direct sets by muscle</h2>
      {plan.coverage.length > 0 ? <>
        <p className="detail-muted mb-3">Strength targets count toward each muscle with at least {plan.directSetThresholdPercent}% activation. Warm-ups are excluded.</p>
        <dl className="grid gap-2 sm:grid-cols-2">{plan.coverage.map(muscle => <div key={muscle.muscleId} className="flex justify-between gap-2 rounded-lg border border-border px-3 py-2"><dt>{muscle.name}</dt><dd>{muscle.directSets}</dd></div>)}</dl>
      </> : <p className="detail-muted">No direct sets from matched exercises.</p>}
    </section>
  </Page>
}

export function PlannedWorkoutDetailScreen({ plannedWorkoutId, isGuest = false }: { plannedWorkoutId: string; isGuest?: boolean }) {
  const plan = useQuery(api.plannedWorkouts.getForLink, isGuest ? 'skip' : { plannedWorkoutId }) as SavedWorkout | (WorkoutPlan & { comments: string | null; scheduledFor?: string | null; editVersion?: undefined }) | null | undefined

  if (isGuest) return <Page title="Workout plan"><Empty title="Sign in to view this plan"><p>Workout plans are private to the account that saved them.</p><a className="detail-button" href={appHref(`${window.location.pathname}?signin=1`)}>Sign in</a></Empty></Page>
  if (plan === undefined) return <Page title="Workout plan"><Loading /></Page>
  if (plan === null) return <Page title="Workout plan"><Empty title="Plan unavailable"><p>This plan may have been removed, or it belongs to another account.</p><a href={appHref('/planned-workouts')}>All workout plans</a></Empty></Page>
  if (plan.editVersion === undefined) return <Page title="Saved workout" back="/planned-workouts">
    <h1 className="text-2xl font-semibold">{plan.title}</h1>
    {plan.scheduledFor && <p className="detail-muted mt-1">{plan.scheduledFor}</p>}
    {plan.comments && <p className="mt-3 whitespace-pre-wrap">{plan.comments}</p>}
    <StartPlannedWorkout plan={plan} unresolvedCount={0} />
    <WorkoutPrescriptions plan={plan} />
  </Page>

  return <SavedWorkoutDetail key={plan.id} plan={plan} />
}
