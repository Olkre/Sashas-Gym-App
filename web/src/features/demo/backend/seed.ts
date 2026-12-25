// The demo account's starting data: the real exercise catalog (read from the
// server), a sample lifter, eight weeks of push/pull/legs training, body-weight
// entries, and the live "Push day" the marketing phone opens on.
import type { MemoryStore } from './runtime'
import { DEMO_EXERCISES } from '../demo'

export const DEMO_USER_ID = 'demouser'
export const DEMO_USER_NAME = 'Alex'

type CatalogExercise = {
  id: string
  name: string
  exerciseType: string
  description?: string | null
  icon?: string | null
  isArchived?: boolean
  categories?: string[]
  muscleActivations?: { muscleGroupId: string; muscleName: string; activationPercent: number }[]
}
type Category = { categoryId: string; name: string; description?: string; targetSets: number }

/** Muscles the catalog cannot place on its own, by the server's default categories. */
const DEFAULT_CATEGORY_BY_MUSCLE: Record<string, string> = {
  'lower chest': 'Chest', 'upper chest': 'Chest', chest: 'Chest',
  triceps: 'Triceps', biceps: 'Biceps', forearms: 'Forearms',
  'front delts': 'Shoulders', 'side delts': 'Shoulders', 'rear delts': 'Shoulders', traps: 'Back',
  lats: 'Back', 'lower back': 'Back', 'upper back': 'Back', abs: 'Core', obliques: 'Core',
  hamstrings: 'Upper Legs', quadriceps: 'Upper Legs', glutes: 'Upper Legs', adductors: 'Upper Legs', calves: 'Calves',
}

export function seedCatalog(store: MemoryStore, catalog: CatalogExercise[], categories: Category[]) {
  const now = Date.now()
  const categoryIdByName = new Map<string, string>()
  categories.forEach((category, order) => {
    store.insert('muscleGroupCategories', {
      name: category.name,
      description: category.description || undefined,
      order: order + 1,
      goalSetsPerWeek: category.targetSets,
      createdAt: now,
    }, category.categoryId)
    categoryIdByName.set(category.name.toLowerCase(), category.categoryId)
  })

  // An exercise's categories are those of the muscles it works, so a muscle's
  // category is the one every exercise that works it shares.
  const muscles = new Map<string, { name: string; shared: Set<string> | null }>()
  for (const exercise of catalog) {
    const names = new Set(exercise.categories ?? [])
    for (const activation of exercise.muscleActivations ?? []) {
      const entry = muscles.get(activation.muscleGroupId) ?? { name: activation.muscleName, shared: null }
      entry.shared = entry.shared ? new Set([...entry.shared].filter((name) => names.has(name))) : new Set(names)
      muscles.set(activation.muscleGroupId, entry)
    }
  }
  for (const [id, { name, shared }] of muscles) {
    const derived = shared?.size === 1 ? [...shared][0] : DEFAULT_CATEGORY_BY_MUSCLE[name.toLowerCase()]
    store.insert('muscleGroups', { name, categoryId: derived ? categoryIdByName.get(derived.toLowerCase()) : undefined, createdAt: now }, id)
  }

  for (const exercise of catalog) {
    store.insert('exercises', {
      name: exercise.name,
      description: exercise.description ?? undefined,
      exerciseType: exercise.exerciseType,
      icon: exercise.icon ?? undefined,
      isArchived: exercise.isArchived ?? false,
      createdAt: now,
      updatedAt: now,
    }, exercise.id)
    for (const activation of exercise.muscleActivations ?? []) {
      store.insert('exerciseMuscleActivations', {
        exerciseId: exercise.id,
        muscleGroupId: activation.muscleGroupId,
        activationPercent: activation.activationPercent,
        createdAt: now,
      })
    }
  }
}

type SetSpec = [reps: number, weightLb: number]
export type ExerciseSpec = { names: string[]; sets: SetSpec[] }

const repeat = (count: number, set: SetSpec): SetSpec[] => Array.from({ length: count }, () => set)

export const WORKOUTS: { title: string; exercises: ExerciseSpec[] }[] = [
  {
    title: 'Push day',
    exercises: [
      { names: ['Bench Press', 'Barbell Bench Press'], sets: [[8, 135], [6, 185], [5, 205], [4, 205]] },
      { names: ['Incline Dumbbell Press', 'Incline Dumbbell Bench Press'], sets: [[10, 50], [8, 60], [8, 60]] },
      { names: ['Overhead Press', 'Shoulder Press', 'Dumbbell Shoulder Press'], sets: [[8, 95], [6, 105], [6, 105]] },
      { names: ['Lateral Raise', 'Dumbbell Lateral Raise'], sets: repeat(3, [12, 20]) },
      { names: ['Triceps Pushdown', 'Tricep Pushdown', 'Cable Triceps Pushdown'], sets: repeat(3, [12, 50]) },
    ],
  },
  {
    title: 'Pull day',
    exercises: [
      { names: ['Lat Pulldown', 'Pull-Up', 'Pull Up'], sets: [[10, 120], [8, 140], [8, 140]] },
      { names: ['Barbell Row', 'Bent Over Row', 'Bent-Over Barbell Row'], sets: [[8, 135], [8, 155], [6, 155]] },
      { names: ['Seated Cable Row', 'Cable Row', 'Seated Row'], sets: repeat(3, [10, 120]) },
      { names: ['Dumbbell Curl', 'Bicep Curl', 'Biceps Curl', 'Dumbbell Bicep Curl'], sets: repeat(3, [10, 30]) },
      { names: ['Face Pull', 'Cable Face Pull'], sets: repeat(3, [15, 40]) },
    ],
  },
  {
    title: 'Leg day',
    exercises: [
      { names: ['Squat', 'Barbell Squat', 'Back Squat', 'Barbell Back Squat'], sets: [[8, 135], [6, 185], [5, 225], [5, 225]] },
      { names: ['Romanian Deadlift', 'Barbell Romanian Deadlift'], sets: repeat(3, [8, 165]) },
      { names: ['Leg Press'], sets: repeat(3, [10, 270]) },
      { names: ['Leg Curl', 'Seated Leg Curl', 'Lying Leg Curl'], sets: repeat(3, [12, 80]) },
      { names: ['Calf Raise', 'Standing Calf Raise', 'Seated Calf Raise'], sets: repeat(3, [15, 100]) },
    ],
  },
]

/** The live workout, as the marketing phone's walkthrough expects it. */
export const LIVE_WORKOUT: ExerciseSpec[] = DEMO_EXERCISES.map(({ names, sets }) => ({
  names,
  sets: sets.map((metrics): SetSpec => [Number(metrics.reps ?? 0), Number(metrics.weightLb ?? 0)]),
}))

const DAY = 86_400_000
const round5 = (value: number) => Math.max(5, Math.round(value / 5) * 5)

export function seedAccount(store: MemoryStore, catalog: CatalogExercise[]) {
  const now = Date.now()
  store.insert('users', { name: DEMO_USER_NAME, email: 'demo@sgym.fyi' }, DEMO_USER_ID)
  store.insert('profiles', {
    userId: DEMO_USER_ID, role: 'user', gender: 'male', isPrivate: true,
    canManageUsers: false, canViewAnalytics: false, canManageContent: false, createdAt: now, updatedAt: now,
  })

  const byName = new Map(catalog.filter((exercise) => !exercise.isArchived).map((exercise) => [exercise.name.toLowerCase(), exercise]))
  const key = (name: string) => name.toLowerCase().replace(/[^a-z]/g, '').replace(/s$/, '')
  const keyed = [...byName.values()].map((exercise) => [key(exercise.name), exercise] as const)
  // Exact names first, then any catalog name that contains one (e.g. "Dumbbell Lateral Raises").
  const find = (names: string[]) => names.map((name) => byName.get(name.toLowerCase())).find(Boolean)
    ?? names.map((name) => keyed.filter(([text]) => text.includes(key(name))).sort((a, b) => a[0].length - b[0].length)[0]?.[1]).find(Boolean)

  const addSession = (startedAt: number, title: string, exercises: ExerciseSpec[], scale: number, endedAt?: number, userId = DEMO_USER_ID) => {
    const sessionId = store.insert('gymSessions', { userId, status: endedAt ? 'completed' : 'active', startedAt, title, createdAt: startedAt, updatedAt: endedAt ?? now })
    let totalSets = 0
    let totalVolumeLb = 0
    let order = 0
    for (const spec of exercises) {
      const exercise = find(spec.names)
      if (!exercise) continue
      const sessionExerciseId = store.insert('sessionExercises', { sessionId, exerciseId: exercise.id, order: order++, createdAt: startedAt, updatedAt: startedAt })
      spec.sets.forEach(([reps, weight], setOrder) => {
        const weightLb = endedAt ? round5(weight * scale) : weight
        const at = startedAt + (order * 6 + setOrder * 2) * 60_000
        store.insert('exerciseSets', { sessionId, sessionExerciseId, order: setOrder, metrics: { kind: 'strength', reps, weightLb }, createdAt: at, updatedAt: at })
        totalSets += 1
        totalVolumeLb += reps * weightLb
      })
    }
    if (endedAt) store.patch(sessionId, { endedAt, totalSets, totalVolumeLb, totalDurationMinutes: Math.round((endedAt - startedAt) / 60_000) })
    return sessionId
  }

  // Three sessions a week for eight weeks, at 6 PM, a little stronger each week.
  const today = new Date()
  today.setHours(18, 0, 0, 0)
  const trainingDays = [1, 3, 5]
  let index = 0
  for (let daysAgo = 56; daysAgo >= 1; daysAgo -= 1) {
    const day = new Date(today.getTime() - daysAgo * DAY)
    if (!trainingDays.includes(day.getDay())) continue
    const workout = WORKOUTS[index % WORKOUTS.length]
    const startedAt = day.getTime() + (index % 4) * 7 * 60_000
    const scale = 0.88 + 0.12 * (1 - daysAgo / 56)
    addSession(startedAt, workout.title, workout.exercises, scale, startedAt + (58 + (index % 3) * 6) * 60_000)
    index += 1
  }

  const liveSessionId = addSession(now - 34 * 60_000, 'Push day', LIVE_WORKOUT, 1)

  // Body weight, a gentle cut over the same eight weeks.
  for (let week = 8; week >= 0; week -= 1) {
    const recordedAt = now - week * 7 * DAY - 2 * DAY
    store.insert('userWeightEntries', { userId: DEMO_USER_ID, weightLb: Math.round((178 + week * 0.6 + (week % 2) * 0.4) * 10) / 10, recordedAt, createdAt: recordedAt, updatedAt: recordedAt })
  }

  return { find, addSession, liveSessionId }
}

export type DemoAccount = ReturnType<typeof seedAccount>
