import { displayWeight, weightText, type WeightUnit } from '../workout/weight-unit'
import type { CatalogExercise, Metrics } from './workout-session'

export type PlannedSet = Omit<Metrics, 'kind'> & { notes?: string; targetId?: string; repsMax?: number; role?: 'warmup' | 'working' }
export type PlannedExercise = { exerciseName: string; sets: PlannedSet[]; notes?: string; exerciseId?: string; planExerciseId?: string }
export type WorkoutPlan = { id: string; title: string; exercises: PlannedExercise[] }
export type SavedWorkout = WorkoutPlan & {
  comments: string | null
  scheduledFor: string | null
  editVersion: number
  tracks: ({ id: string; name: string; exerciseType: string } | null)[]
  coverage: { muscleId: string; name: string; directSets: number }[]
  workingSets: number
  prescribedSets: number
  warmupSets: number
  timedTargets: number
  directSetThresholdPercent: number
}
export type ImportWorkoutPlan = (plan: WorkoutPlan) => Promise<string>
export type ExercisePlan = { id: string; title: string; exercise: PlannedExercise }
export const exercisePlanKey = (sessionId: string, exerciseId: string) => `sgym-session-plan-exercise:${sessionId}:${exerciseId}`

/** Cards can come from saved plans or inline tool output without a database ID. */
export function workoutPlanFromBlock(block: Record<string, unknown>): WorkoutPlan | null {
  if (!Array.isArray(block.exercises) || typeof block.title !== 'string') return null
  const exercises: PlannedExercise[] = []
  for (const value of block.exercises) {
    if (!value || typeof value !== 'object' || typeof value.exerciseName !== 'string' || !value.exerciseName.trim() || !Array.isArray(value.sets)) return null
    const sets: PlannedSet[] = []
    for (const row of value.sets) {
      if (!row || typeof row !== 'object') return null
      const set: PlannedSet = {}
      for (const field of ['reps', 'repsMax', 'weightLb', 'durationSeconds', 'durationMinutes', 'distanceMiles', 'calories', 'effort', 'quality'] as const) {
        const number = row[field]
        if (number != null) {
          if (typeof number !== 'number' || !Number.isFinite(number) || number < 0) return null
          set[field] = number
        }
      }
      if (typeof row.notes === 'string') set.notes = row.notes
      if (typeof row.targetId === 'string') set.targetId = row.targetId
      if (row.role === 'warmup' || row.role === 'working') set.role = row.role
      sets.push(set)
    }
    exercises.push({ exerciseName: value.exerciseName, sets,
      ...(typeof value.exerciseId === 'string' ? { exerciseId: value.exerciseId } : {}),
      ...(typeof value.planExerciseId === 'string' ? { planExerciseId: value.planExerciseId } : {}),
      ...(typeof value.notes === 'string' ? { notes: value.notes } : {}),
    })
  }
  const content = JSON.stringify({ title: block.title, exercises })
  let hash = 2166136261
  for (let i = 0; i < content.length; i++) hash = Math.imul(hash ^ content.charCodeAt(i), 16777619)
  return { id: typeof block.id === 'string' && block.id ? block.id : `inline-${hash >>> 0}`, title: block.title, exercises }
}

/** Resolve everything before writing, and never silently substitute an ambiguous exercise. */
export function resolvePlannedExercises(plan: WorkoutPlan, catalog: CatalogExercise[]) {
  const normalize = (name: string) => name.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim()
  const active = catalog.filter(exercise => !exercise.isArchived)
  return plan.exercises.map(exercise => {
    const exact = active.filter(item => normalize(item.name) === normalize(exercise.exerciseName))
    const candidates = exercise.exerciseId ? active.filter(item => item.id === exercise.exerciseId)
      : exact.length ? exact : active.filter(item => normalize(item.name.replace(/\([^)]*\)/g, '')) === normalize(exercise.exerciseName.replace(/\([^)]*\)/g, '')))
    if (candidates.length !== 1) throw new Error(`Couldn’t match “${exercise.exerciseName}” to one exercise in your library. No exercises were added.`)
    return { exercise, catalog: candidates[0] }
  })
}

/** Adds exercise rows only. Planned values remain suggestions, never completed sets. */
export async function importWorkoutPlan(plan: WorkoutPlan, dependencies: {
  catalog: CatalogExercise[]
  getSession: () => Promise<string>
  addExercise: (sessionId: string, exerciseId: string) => Promise<unknown>
  store: (key: string, value: string) => void
}) {
  if (!plan.exercises.length) throw new Error('Choose at least one exercise to add.')
  const matches = resolvePlannedExercises(plan, dependencies.catalog)
  const sessionId = await dependencies.getSession()
  const exercises = new Map<string, PlannedExercise>()
  for (const { exercise, catalog } of matches) {
    const previous = exercises.get(catalog.id)
    exercises.set(catalog.id, previous ? { ...previous, sets: [...previous.sets, ...exercise.sets] } : exercise)
  }
  for (const [exerciseId, exercise] of exercises) {
    await dependencies.addExercise(sessionId, exerciseId)
    dependencies.store(exercisePlanKey(sessionId, exerciseId), JSON.stringify({ id: plan.id, title: plan.title, exercise } satisfies ExercisePlan))
  }
  return sessionId
}

export function targetLabel(set: PlannedSet, unit: WeightUnit = 'lb') {
  if (set.durationSeconds != null) return `${set.durationSeconds} sec${set.weightLb ? ` · ${weightText(displayWeight(set.weightLb, unit))} ${unit}` : ''}`
  if (set.durationMinutes != null) return `${set.durationMinutes} min${set.distanceMiles == null ? '' : ` · ${set.distanceMiles} mi`}`
  if (set.distanceMiles != null) return `${set.distanceMiles} mi`
  const reps = set.repsMax != null && set.repsMax !== set.reps ? `${set.reps}–${set.repsMax}` : set.reps
  return `${reps} reps${set.weightLb == null ? '' : ` @ ${weightText(displayWeight(set.weightLb, unit))} ${unit}`}${set.role === 'warmup' ? ' · Warm-up' : ''}`
}
