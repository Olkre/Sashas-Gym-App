import { useMemo } from 'react'
import { useQuery } from 'convex/react'
import { anyApi as api } from 'convex/server'
import type { CatalogExercise } from '../sessions/workout-session'

type CatalogEntry = CatalogExercise & { lastUsed: number | null }
type CatalogGroup = { name: string; exercises: CatalogEntry[] }
type ServerCategory = {
  id: string | null
  name: string
  exercises: { id: string; name: string; icon?: string | null; exercise_type: string; last_used: string | null; activations: { muscle: { id: string; name: string }; activation_level: number }[] }[]
}

export function useExerciseCatalog(isGuest: boolean, enabled = true) {
  const categories = useQuery(api.sessions.getExercisesByCategory, !enabled || isGuest ? 'skip' : {}) as ServerCategory[] | undefined
  const publicExercises = useQuery(api.exercises.listAllExercisesWithCategoriesAndActivations, enabled && isGuest ? {} : 'skip') as CatalogExercise[] | undefined

  return useMemo(() => {
    if (isGuest) {
      if (!publicExercises) return undefined
      const groups = new Map<string, CatalogEntry[]>()
      for (const exercise of publicExercises) {
        if (exercise.isArchived) continue
        const name = exercise.categories[0] ?? 'Other'
        const entry = { ...exercise, lastUsed: null }
        const bucket = groups.get(name)
        if (bucket) bucket.push(entry)
        else groups.set(name, [entry])
      }
      const ordered = [...groups].map(([name, exercises]) => ({ name, exercises }))
      ordered.sort((a, b) => Number(a.name === 'Other') - Number(b.name === 'Other') || a.name.localeCompare(b.name))
      return { groups: ordered, exercises: ordered.flatMap(group => group.exercises) }
    }

    if (!categories) return undefined
    const groups: CatalogGroup[] = categories.filter(category => category.exercises.length > 0).map(category => ({
      name: category.id == null ? 'Other' : category.name,
      exercises: category.exercises.map(exercise => ({
        id: exercise.id,
        name: exercise.name,
        exerciseType: exercise.exercise_type,
        icon: exercise.icon ?? null,
        lastUsed: exercise.last_used ? Date.parse(exercise.last_used) : null,
        isArchived: false,
        categories: [category.name],
        muscleActivations: exercise.activations.map(activation => ({
          muscleGroupId: activation.muscle.id,
          muscleName: activation.muscle.name,
          activationPercent: activation.activation_level,
        })),
      })).sort((a, b) => (b.lastUsed ?? 0) - (a.lastUsed ?? 0) || a.name.localeCompare(b.name)),
    }))
    groups.sort((a, b) => Number(a.name === 'Other') - Number(b.name === 'Other') || (b.exercises[0].lastUsed ?? 0) - (a.exercises[0].lastUsed ?? 0))
    return { groups, exercises: groups.flatMap(group => group.exercises) }
  }, [categories, isGuest, publicExercises])
}

export function matchesExercise(exercise: CatalogExercise, query: string, group: string, equipment: string) {
  if (!query) return true
  const fields = [exercise.name, equipment, group, ...exercise.categories, ...exercise.muscleActivations.map(muscle => muscle.muscleName)]
  const text = fields.join(' ').toLowerCase()
  return query.split(/\s+/).every(word => text.includes(word))
}

export function lastUsedLabel(lastUsed: number | null, now: number) {
  if (lastUsed == null) return ''
  const days = Math.max(0, Math.round((new Date(now).setHours(0, 0, 0, 0) - new Date(lastUsed).setHours(0, 0, 0, 0)) / 86400000))
  if (days === 0) return 'Today'
  if (days < 14) return `${days}d`
  if (days < 60) return `${Math.floor(days / 7)}wk`
  if (days < 365) return `${Math.floor(days / 30)}mo`
  return `${Math.floor(days / 365)}y`
}

export type ExerciseFilterMode = 'types' | 'muscles'
const filterModeKey = 'sgym-exercise-filter-mode'
export function readExerciseFilterMode(): ExerciseFilterMode {
  return localStorage.getItem(filterModeKey) === 'muscles' ? 'muscles' : 'types'
}
export function saveExerciseFilterMode(mode: ExerciseFilterMode) {
  localStorage.setItem(filterModeKey, mode)
}
