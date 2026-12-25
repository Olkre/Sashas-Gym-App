import { displayWeight, weightText, type WeightUnit } from '../workout/weight-unit'

export type MetricsKind = 'strength' | 'cardio' | 'activity' | 'holds'
export type Metrics = { kind: MetricsKind; reps?: number; weightLb?: number; durationSeconds?: number; durationMinutes?: number; distanceMiles?: number; calories?: number; effort?: number; quality?: number }
export type ServerSet = { _id: string; order: number; clientSetId?: string; metrics?: Metrics; notes?: string }
export type ServerSession = {
  _id: string
  status: string
  startedAt: number
  endedAt?: number
  title?: string
  activeTimerStartedAt?: number
  activeTimerDurationSeconds?: number
  exercises: { _id: string; exerciseId: string; exerciseName: string; exerciseType?: string; icon: string | null; sets: ServerSet[] }[]
}
export type CatalogExercise = { icon?: string | null; id: string; name: string; exerciseType: string; isArchived: boolean; categories: string[]; muscleActivations: { muscleGroupId: string; muscleName: string; activationPercent: number }[] }

export type DraftSet = { key: string; setId?: string; metrics: Metrics; notes?: string; showsNote?: boolean }
export type DraftExercise = { key: string; exerciseId: string; sessionExerciseId?: string; name: string; exerciseType?: string; icon: string | null; sets: DraftSet[] }

export const TYPE_LABELS: Record<string, string> = {
  barbell: 'Barbell', dumbbell: 'Dumbbell', machine: 'Machine', cable: 'Cable', smith: 'Smith Machine',
  calisthenics: 'Calisthenics', holds: 'Holds', cardio: 'Cardio', activity: 'Activity', general: 'General',
}
export const TYPE_ORDER = Object.keys(TYPE_LABELS)

export function newKey() {
  return typeof crypto !== 'undefined' && 'randomUUID' in crypto ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(36).slice(2)}`
}

/** Mirrors `commitMetricsKind` in convex/sessions.ts. */
export function metricsKind(exerciseType?: string): MetricsKind {
  return exerciseType === 'cardio' || exerciseType === 'activity' || exerciseType === 'holds' ? exerciseType : 'strength'
}

export function emptyMetrics(kind: MetricsKind): Metrics {
  if (kind === 'cardio') return { kind, durationMinutes: 0, distanceMiles: 0 }
  if (kind === 'activity') return { kind, durationMinutes: 0, effort: 0 }
  if (kind === 'holds') return { kind, durationSeconds: 0, quality: 100 }
  return { kind, reps: 0, weightLb: 0 }
}

export function hasWork(metrics: Metrics) {
  if (metrics.kind === 'holds') return (metrics.durationSeconds ?? 0) > 0
  if (metrics.kind === 'activity') return (metrics.durationMinutes ?? 0) > 0 || (metrics.effort ?? 0) > 0
  if (metrics.kind === 'cardio') return (metrics.durationMinutes ?? 0) > 0 || (metrics.distanceMiles ?? 0) > 0 || (metrics.calories ?? 0) > 0 || (metrics.effort ?? 0) > 0
  return (metrics.reps ?? 0) > 0 || (metrics.weightLb ?? 0) > 0
}

/** Shapes a set the way `commitWorkoutSnapshot` validates it: right kind, nonnegative, whole reps/seconds. */
export function cleanMetrics(metrics: Metrics, kind: MetricsKind): Metrics {
  const n = (value: number | undefined) => Math.max(0, Number.isFinite(value) ? value ?? 0 : 0)
  const pct = (value: number | undefined) => Math.min(100, n(value))
  if (kind === 'holds') return { kind, durationSeconds: Math.round(n(metrics.durationSeconds)), quality: pct(metrics.quality ?? 100), ...(metrics.weightLb != null ? { weightLb: n(metrics.weightLb) } : {}) }
  if (kind === 'activity') return { kind, durationMinutes: n(metrics.durationMinutes), effort: pct(metrics.effort) }
  if (kind === 'cardio') return { kind, durationMinutes: n(metrics.durationMinutes), distanceMiles: n(metrics.distanceMiles), ...(metrics.calories != null ? { calories: n(metrics.calories) } : {}), ...(metrics.effort != null ? { effort: pct(metrics.effort) } : {}) }
  return { kind, reps: Math.round(n(metrics.reps)), weightLb: n(metrics.weightLb) }
}

export function draftFromServer(session: ServerSession): DraftExercise[] {
  return session.exercises.map((exercise) => {
    const kind = metricsKind(exercise.exerciseType)
    return {
      key: exercise._id,
      exerciseId: exercise.exerciseId,
      sessionExerciseId: exercise._id,
      name: exercise.exerciseName,
      exerciseType: exercise.exerciseType,
      icon: exercise.icon,
      sets: exercise.sets.map((set) => ({
        key: set.clientSetId ?? set._id,
        setId: set._id,
        metrics: set.metrics?.kind === kind ? set.metrics : emptyMetrics(kind),
        notes: set.notes,
      })),
    }
  })
}

export function snapshotExercises(exercises: DraftExercise[], dropEmpty: boolean) {
  return exercises.map((exercise) => {
    const kind = metricsKind(exercise.exerciseType)
    const sets = exercise.sets.filter((set) => !dropEmpty || hasWork(set.metrics))
    return {
      exerciseId: exercise.exerciseId,
      ...(exercise.sessionExerciseId ? { sessionExerciseId: exercise.sessionExerciseId } : {}),
      sets: sets.map((set) => ({
        clientSetId: set.key,
        ...(set.setId ? { setId: set.setId } : {}),
        metrics: cleanMetrics(set.metrics, kind),
        ...(set.notes !== undefined ? { notes: set.notes } : {}),
      })),
    }
  })
}

export function setSummary(metrics: Metrics, unit: WeightUnit = 'lb') {
  if (metrics.kind === 'holds') return `${metrics.durationSeconds ?? 0}s @ ${metrics.quality ?? 100}%${metrics.weightLb ? ` · ${weightText(displayWeight(metrics.weightLb, unit))} ${unit}` : ''}`
  if (metrics.kind === 'cardio') return `${metrics.durationMinutes ?? 0} min${metrics.distanceMiles ? ` · ${metrics.distanceMiles} mi` : ''}`
  if (metrics.kind === 'activity') return `${metrics.durationMinutes ?? 0} min`
  return `${metrics.reps ?? 0} @ ${weightText(displayWeight(metrics.weightLb ?? 0, unit))} ${unit}`
}


/** Three-way merge: remote additions and untouched values flow in without replacing local edits. */
export function mergeRemoteDraft(local: DraftExercise[], previous: ServerSession, next: ServerSession, removed: string[]): DraftExercise[] {
  const before = draftFromServer(previous)
  const incoming = draftFromServer(next)
  const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b)
  const rowId = (set: DraftSet) => set.setId ?? set.key
  const merged = local.flatMap(exercise => {
    const old = before.find(e => e.exerciseId === exercise.exerciseId)
    const remote = incoming.find(e => e.exerciseId === exercise.exerciseId)
    if (!remote) return old ? [] : [exercise]
    const sets = exercise.sets.flatMap(set => {
      const base = old?.sets.find(s => rowId(s) === rowId(set))
      const fresh = remote.sets.find(s => rowId(s) === rowId(set) || s.key === set.key)
      if (!fresh) return base ? [] : [set]
      return [{ ...set, setId: fresh.setId,
        metrics: !base ? set.metrics : set.metrics.kind !== fresh.metrics.kind ? fresh.metrics : {
          ...fresh.metrics,
          ...Object.fromEntries((Object.keys(set.metrics) as (keyof Metrics)[]).filter(key => !same(set.metrics[key], base.metrics[key])).map(key => [key, set.metrics[key]])),
        },
        notes: !base || set.notes !== base.notes ? set.notes : fresh.notes,
      }]
    })
    for (const fresh of remote.sets) {
      if (!sets.some(s => rowId(s) === rowId(fresh)) && !old?.sets.some(s => rowId(s) === rowId(fresh))) sets.push(fresh)
    }
    return [{ ...exercise, sessionExerciseId: remote.sessionExerciseId, name: remote.name, icon: remote.icon, exerciseType: remote.exerciseType, sets }]
  })
  for (const remote of incoming) {
    if (!merged.some(e => e.exerciseId === remote.exerciseId) && !before.some(e => e.exerciseId === remote.exerciseId) && !removed.includes(remote.sessionExerciseId!)) merged.push(remote)
  }
  return merged
}
