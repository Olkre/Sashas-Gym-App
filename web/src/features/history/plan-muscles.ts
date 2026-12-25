import { resolveMuscleMapIds } from '../../components/muscle-usage-types'
import type { CatalogExercise } from '../sessions/workout-session'

type PlanExercise = { exerciseId?: string | null; exerciseName: string; sets?: unknown[] }

/** iOS `PlanMuscleMapView`: the muscles a plan trains most, each exercise's activations times its planned sets. */
export function planMuscleIds(exercises: readonly PlanExercise[], catalog: readonly CatalogExercise[]) {
  const load = new Map<number, number>()
  for (const exercise of exercises) {
    const name = exercise.exerciseName.trim().toLowerCase()
    const entry = catalog.find(item => item.id === exercise.exerciseId) ?? catalog.find(item => item.name.trim().toLowerCase() === name)
    if (!entry) continue
    const sets = Math.max(1, exercise.sets?.length ?? 1)
    const parts = entry.muscleActivations.length > 0
      ? entry.muscleActivations.map(muscle => ({ name: muscle.muscleName, share: Math.max(0, Math.min(muscle.activationPercent, 100)) / 100 }))
      : entry.categories.map(category => ({ name: category, share: 1 }))
    for (const part of parts) for (const id of resolveMuscleMapIds(part.name)) load.set(id, (load.get(id) ?? 0) + part.share * sets)
  }
  const top = Math.max(0, ...load.values())
  // Muscles that only assist would light up the whole body.
  return [...load].filter(([, value]) => value >= top * .5 && value > 0).map(([id]) => id).sort((a, b) => a - b)
}
