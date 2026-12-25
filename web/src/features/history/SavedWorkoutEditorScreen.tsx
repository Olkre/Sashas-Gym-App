import { useState, type FormEvent } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Button } from '../../components/ui/button'
import { Input } from '../../components/ui/input'
import { Textarea } from '../../components/ui/textarea'
import { metricsKind, newKey, type CatalogExercise } from '../sessions/workout-session'
import type { PlannedExercise, PlannedSet, SavedWorkout } from '../sessions/planned-workout'

type NumberField = 'reps' | 'repsMax' | 'weightLb' | 'durationSeconds' | 'durationMinutes' | 'distanceMiles'
const selectStyle = 'h-9 min-w-0 w-full rounded-lg border border-input bg-background px-2 text-sm'
const labelStyle = 'grid gap-1 text-sm'

function exerciseType(exercise: PlannedExercise, catalog: CatalogExercise[]) {
  const type = catalog.find(item => item.id === exercise.exerciseId)?.exerciseType
  if (type) return type
  if (exercise.sets.some(set => set.durationSeconds != null)) return 'holds'
  if (exercise.sets.some(set => set.durationMinutes != null || set.distanceMiles != null)) return 'cardio'
  return 'strength'
}

function defaultTarget(type: string): PlannedSet {
  const targetId = newKey()
  if (type === 'holds') return { targetId, durationSeconds: 30 }
  if (type === 'cardio' || type === 'activity') return { targetId, durationMinutes: 10 }
  return { targetId, reps: 8, role: 'working' }
}

function TargetEditor({ target, type, index, update, remove }: {
  target: PlannedSet; type: string; index: number; update: (set: PlannedSet) => void; remove: () => void
}) {
  function number(field: NumberField, label: string, step = 'any', min = 0) {
    return <label className={labelStyle}>{label}
      <Input type="number" min={min} step={step} value={target[field] ?? ''} onChange={event => {
        const { value, valueAsNumber } = event.currentTarget
        update({ ...target, [field]: value === '' ? undefined : valueAsNumber })
      }} />
    </label>
  }

  const fields = type === 'holds' ? number('durationSeconds', 'Seconds', '1', 1)
    : type === 'activity' || type === 'cardio'
      ? <>{number('durationMinutes', 'Minutes')}{type === 'cardio' && number('distanceMiles', 'Distance (mi)')}</>
      : <>{number('reps', 'Reps', '1', 1)}{number('repsMax', 'Top of rep range', '1', target.reps ?? 1)}{number('weightLb', 'Load (lb)')}
          <label className={labelStyle}>Role<select className={selectStyle} value={target.role ?? 'working'} onChange={event => update({ ...target, role: event.target.value === 'warmup' ? 'warmup' : 'working' })}>
            <option value="working">Working</option><option value="warmup">Warm-up</option>
          </select></label>
        </>

  return <fieldset className="grid gap-3 rounded-lg border border-border p-3">
    <legend className="px-1 text-sm font-medium">Target {index + 1}</legend>
    <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">{fields}</div>
    <label className={labelStyle}>Set notes<Input value={target.notes ?? ''} maxLength={300} onChange={event => update({ ...target, notes: event.target.value })} /></label>
    <Button type="button" variant="ghost" size="sm" className="justify-self-start" onClick={remove}>Remove target</Button>
  </fieldset>
}

export function SavedWorkoutEditorScreen({ plan, onSave, onCancel }: { plan?: SavedWorkout; onSave: (id: string) => void; onCancel: () => void }) {
  const allExercises = useQuery(anyApi.exercises.listAllExercisesWithCategoriesAndActivations, {}) as CatalogExercise[] | undefined
  const catalog = (allExercises ?? []).filter(exercise => !exercise.isArchived)
  const save = useMutation(anyApi.plannedWorkouts.saveFromLibrary)
  const [original] = useState(plan)
  const [title, setTitle] = useState(plan?.title ?? '')
  const [comments, setComments] = useState(plan?.comments ?? '')
  const [exercises, setExercises] = useState<PlannedExercise[]>(() => plan?.exercises.map((exercise, index) => {
    const match = plan.tracks[index]
    return match ? { ...exercise, exerciseId: match.id, exerciseName: match.name } : exercise
  }) ?? [])
  const [newExerciseId, setNewExerciseId] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')

  function updateExercise(index: number, edited: PlannedExercise) {
    setExercises(previous => previous.map((exercise, position) => position === index ? edited : exercise))
  }

  function moveExercise(index: number, offset: number) {
    setExercises(previous => {
      const next = [...previous]
      const [row] = next.splice(index, 1)
      next.splice(index + offset, 0, row)
      return next
    })
  }

  function addExercise() {
    const picked = catalog.find(item => item.id === newExerciseId)
    if (!picked) return
    setExercises(previous => [...previous, {
      exerciseId: picked.id, exerciseName: picked.name, planExerciseId: newKey(), sets: [defaultTarget(picked.exerciseType)],
    }])
    setNewExerciseId('')
  }

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (saving) return
    setSaving(true)
    setError('')
    try {
      const id = await save({
        ...(original ? { plannedWorkoutId: original.id, expectedVersion: original.editVersion } : {}),
        title, comments,
        exercises: exercises.map(exercise => ({
          ...exercise,
          sets: exercise.sets.map(set => Object.fromEntries(Object.entries(set).filter(([, value]) => value !== undefined))),
        })),
      }) as string
      onSave(id)
    } catch (error) {
      setError(error instanceof Error ? error.message : 'Could not save workout.')
    } finally {
      setSaving(false)
    }
  }

  return <form onSubmit={submit}>
    <fieldset className="grid min-w-0 gap-4" disabled={saving}>
      <label className={labelStyle}>Workout title<Input required value={title} maxLength={120} onChange={event => setTitle(event.target.value)} /></label>
      <label className={labelStyle}>Workout notes<Textarea value={comments} maxLength={4000} onChange={event => setComments(event.target.value)} /></label>
      {exercises.map((exercise, index) => {
        const type = exerciseType(exercise, catalog)
        const picked = catalog.find(item => item.id === exercise.exerciseId)
        return <section key={exercise.planExerciseId} className="grid min-w-0 gap-3 rounded-xl border border-border p-4">
          <h2 className="text-base font-semibold">{exercise.exerciseName}</h2>
          <label className={labelStyle}>{picked ? 'Swap exercise' : 'Choose a catalog match'}
            <select className={selectStyle} value={picked?.id ?? ''} disabled={!allExercises} onChange={event => {
              const next = catalog.find(item => item.id === event.target.value)
              if (!next || next.id === exercise.exerciseId) return
              const keepsMetrics = metricsKind(type) === metricsKind(next.exerciseType)
              updateExercise(index, {
                planExerciseId: exercise.planExerciseId, exerciseId: next.id, exerciseName: next.name,
                sets: exercise.sets.map(set => keepsMetrics
                  ? { ...set, targetId: newKey(), weightLb: undefined, notes: undefined }
                  : defaultTarget(next.exerciseType)),
              })
            }}>
              {!picked && <option value="">{allExercises ? 'Unresolved in exercise library' : 'Loading exercises…'}</option>}
              {catalog.map(item => <option value={item.id} key={item.id}>{item.name}</option>)}
            </select>
          </label>
          <label className={labelStyle}>Exercise notes<Input value={exercise.notes ?? ''} maxLength={1000} onChange={event => updateExercise(index, { ...exercise, notes: event.target.value })} /></label>
          <div className="flex flex-wrap gap-2">
            <Button type="button" variant="outline" size="sm" disabled={index === 0} onClick={() => moveExercise(index, -1)}>Move up</Button>
            <Button type="button" variant="outline" size="sm" disabled={index === exercises.length - 1} onClick={() => moveExercise(index, 1)}>Move down</Button>
            <Button type="button" variant="ghost" size="sm" onClick={() => setExercises(previous => previous.filter((_, position) => position !== index))}>Remove exercise</Button>
          </div>
          {exercise.sets.map((target, targetIndex) => <TargetEditor key={target.targetId} type={type} target={target} index={targetIndex}
            update={updated => updateExercise(index, { ...exercise, sets: exercise.sets.map((set, position) => position === targetIndex ? updated : set) })}
            remove={() => updateExercise(index, { ...exercise, sets: exercise.sets.filter((_, position) => position !== targetIndex) })}
          />)}
          <Button type="button" variant="outline" size="sm" className="justify-self-start" disabled={exercise.sets.length >= 50} onClick={() => {
            const last = exercise.sets.at(-1)
            const added = last ? { ...last, targetId: newKey() } : defaultTarget(type)
            updateExercise(index, { ...exercise, sets: [...exercise.sets, added] })
          }}>Add target</Button>
        </section>
      })}
      <div className="flex items-end gap-2">
        <label className={labelStyle + ' flex-1'}>Exercise library<select className={selectStyle} value={newExerciseId} disabled={!allExercises} onChange={event => setNewExerciseId(event.target.value)}>
          <option value="">{allExercises ? 'Choose exercise' : 'Loading exercises…'}</option>
          {catalog.map(item => <option value={item.id} key={item.id}>{item.name}</option>)}
        </select></label>
        <Button type="button" variant="outline" disabled={!newExerciseId || exercises.length >= 50} onClick={addExercise}>Add exercise</Button>
      </div>
      {error && <p className="detail-error" role="alert">{error}</p>}
      <div className="flex flex-wrap gap-2">
        <Button type="submit" disabled={!title.trim() || !exercises.length || exercises.some(exercise => !exercise.sets.length)}>{saving ? 'Saving…' : 'Save workout'}</Button>
        <Button type="button" variant="outline" onClick={onCancel}>Cancel</Button>
      </div>
    </fieldset>
  </form>
}
