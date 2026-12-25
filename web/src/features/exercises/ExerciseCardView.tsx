import { Check } from 'lucide-react'
import { ExerciseIconTile, exerciseNameColor } from '../../components/ExerciseIcon'
import type { CatalogExercise } from '../sessions/workout-session'
import { lastUsedLabel } from './ExerciseCatalog'
import './exercise-card.css'

export function ExerciseCardView({ exercise, now, added = false }: {
  exercise: CatalogExercise & { lastUsed: number | null }
  now: number
  added?: boolean
}) {
  const recency = lastUsedLabel(exercise.lastUsed, now)
  return <>
    <span className="exercise-catalog-card-top">
      <ExerciseIconTile plain exercise={exercise} color={exerciseNameColor(exercise.name)} />
      {added ? <Check className="exercise-catalog-card-added" size={18} aria-hidden="true" /> : recency && <small>{recency}</small>}
    </span>
    <strong>{exercise.name}</strong>
  </>
}
