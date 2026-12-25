import { anyApi } from 'convex/server'
import type { ConvexReactClient } from 'convex/react'

type Metrics = {
  kind?: string
  reps?: number
  weightLb?: number
  durationMinutes?: number
  durationSeconds?: number
  distanceMiles?: number
  effort?: number
  quality?: number
}

type SetRow = {
  order?: number
  metrics?: Metrics
  restSeconds?: number
  notes?: string
}

type Exercise = {
  exerciseName?: string
  exerciseType?: string
  order?: number
  notes?: string
  sets?: SetRow[]
}

type Session = {
  _id: string
  title?: string
  notes?: string
  startedAt: number
  endedAt?: number
  totalSets?: number
  totalVolumeLb?: number
  exercises?: Exercise[]
}

const csvHeader = [
  'date', 'workout', 'workout_notes', 'duration_minutes', 'exercise', 'exercise_type',
  'set', 'reps', 'weight_lb', 'weight_kg', 'duration_seconds', 'distance_miles', 'effort',
  'rest_seconds', 'exercise_notes', 'set_notes'
]

function escapeCsv(field: string): string {
  if (field.includes(',') || field.includes('"') || field.includes('\n') || field.includes('\r')) {
    return `"${field.replace(/"/g, '""')}"`
  }
  return field
}

function positive(value: number | undefined | null, digits = 1): string {
  if (value == null || value <= 0) return ''
  return Number(value.toFixed(digits)).toString()
}

function generateCsv(sessions: Session[]): string {
  const lines = [csvHeader.join(',')]
  for (const session of sessions) {
    const d = new Date(session.startedAt)
    const dateStr = d.toISOString().slice(0, 19).replace('T', ' ')
    const durationMin = session.endedAt
      ? Math.max(0, Math.round((session.endedAt - session.startedAt) / 60000)).toString()
      : ''
    const exercises = [...(session.exercises ?? [])].sort((a, b) => (a.order ?? 0) - (b.order ?? 0))
    for (const exercise of exercises) {
      const sets = [...(exercise.sets ?? [])].sort((a, b) => (a.order ?? 0) - (b.order ?? 0))
      sets.forEach((set, idx) => {
        const m = set.metrics
        const seconds = m?.durationSeconds && m.durationSeconds > 0
          ? m.durationSeconds
          : m?.durationMinutes && m.durationMinutes > 0
            ? m.durationMinutes * 60
            : undefined
        const fields = [
          dateStr,
          session.title ?? '',
          session.notes ?? '',
          durationMin,
          exercise.exerciseName ?? '',
          exercise.exerciseType ?? '',
          (idx + 1).toString(),
          positive(m?.reps),
          positive(m?.weightLb),
          positive(m?.weightLb != null ? m.weightLb * 0.45359237 : undefined, 2),
          positive(seconds),
          positive(m?.distanceMiles, 2),
          positive(m?.effort),
          positive(set.restSeconds),
          exercise.notes ?? '',
          set.notes ?? '',
        ]
        lines.push(fields.map(escapeCsv).join(','))
      })
    }
  }
  return lines.join('\r\n') + '\r\n'
}

function generateJson(sessions: Session[]): string {
  const output = {
    app: 'SGym',
    version: 1,
    exportedAt: new Date().toISOString(),
    weightUnit: 'lb',
    workouts: sessions.map(session => ({
      id: session._id,
      title: session.title,
      notes: session.notes,
      startedAt: new Date(session.startedAt).toISOString(),
      endedAt: session.endedAt ? new Date(session.endedAt).toISOString() : undefined,
      exercises: [...(session.exercises ?? [])]
        .sort((a, b) => (a.order ?? 0) - (b.order ?? 0))
        .map(exercise => ({
          name: exercise.exerciseName ?? 'Unknown exercise',
          type: exercise.exerciseType,
          notes: exercise.notes,
          sets: [...(exercise.sets ?? [])]
            .sort((a, b) => (a.order ?? 0) - (b.order ?? 0))
            .map(set => ({
              ...set.metrics,
              restSeconds: set.restSeconds,
              notes: set.notes,
            })),
        })),
    })),
  }
  return JSON.stringify(output, null, 2)
}

function triggerDownload(content: string, filename: string, mimeType: string) {
  const blob = new Blob([content], { type: mimeType })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  document.body.appendChild(a)
  a.click()
  document.body.removeChild(a)
  setTimeout(() => URL.revokeObjectURL(url), 2000)
}

export async function exportWorkoutData(
  convex: ConvexReactClient,
  onProgress?: (count: number) => void
): Promise<{ count: number }> {
  const sessionIds: string[] = []
  let cursor: string | null = null

  do {
    const res: { page: { id: string }[]; isDone: boolean; continueCursor?: string } =
      await convex.query(anyApi.sessions.listMineSummaries, {
        paginationOpts: { numItems: 100, cursor },
      })
    for (const item of res.page) {
      sessionIds.push(item.id)
    }
    if (res.isDone || res.page.length === 0 || !res.continueCursor) break
    cursor = res.continueCursor
  } while (cursor)

  if (sessionIds.length === 0) {
    throw new Error('There are no completed workouts to export yet.')
  }

  const sessions: Session[] = []
  const batchSize = 6
  for (let i = 0; i < sessionIds.length; i += batchSize) {
    const batch = sessionIds.slice(i, i + batchSize)
    const fetched = await Promise.all(
      batch.map(sessionId =>
        convex.query(anyApi.sessions.getMineByIdWithSets, { sessionId }).catch(() => null)
      )
    )
    for (const s of fetched) {
      if (s) sessions.push(s as Session)
    }
    onProgress?.(sessions.length)
  }

  sessions.sort((a, b) => b.startedAt - a.startedAt)

  const dateStamp = new Date().toISOString().slice(0, 10)
  const csvData = generateCsv(sessions)
  const jsonData = generateJson(sessions)

  triggerDownload(jsonData, `sgym-workouts-${dateStamp}.json`, 'application/json')
  triggerDownload(csvData, `sgym-workouts-${dateStamp}.csv`, 'text/csv;charset=utf-8;')

  return { count: sessions.length }
}
