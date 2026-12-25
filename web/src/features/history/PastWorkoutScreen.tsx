import { AppIcon } from '../../components/icons/AppIcon'
import { useState } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { CalendarDays, ChevronRight, RotateCcw } from 'lucide-react'
import { appHref } from '../../app-paths'
import { Empty, Loading, Page } from '../../app/DetailPage'
import { BarbellIcon } from '../../components/AssistantActivityIcons'
import { ExerciseIconBadge } from '../../components/ExerciseIcon'
import { navigate } from '../../navigation'
import { SessionPhoto } from '../workout/SessionPhoto'
import { scheduleSessionDeletion } from './SessionDeletionSnackbar'

const api = anyApi
const exerciseHref = (id: string) => `/exercises/${encodeURIComponent(id)}`
const date = (value: string | number) => new Date(value).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })

type Metrics = { kind: string; weightLb?: number; reps?: number; durationSeconds?: number; durationMinutes?: number; distanceMiles?: number; effort?: number; quality?: number }
type SessionSet = { _id: string; order: number; metrics?: Metrics; notes?: string }
type SessionDetail = {
  _id: string
  status: string
  startedAt: number
  endedAt?: number
  title?: string
  notes?: string
  totalSets?: number
  totalVolumeLb?: number
  totalDurationMinutes?: number
  imageUrl: string | null
  isOwner: boolean
  exercises: { _id: string; exerciseId: string; exerciseName: string; exerciseType?: string; icon: string | null; sets: SessionSet[] }[]
}

function formatDuration(minutes: number) {
  const total = Math.max(0, Math.round(minutes))
  const hours = Math.floor(total / 60)
  const rest = total % 60
  if (hours && rest) return `${hours} hr ${rest} min`
  return hours ? `${hours} hr` : `${rest} min`
}

function relativeDay(timestamp: number) {
  const days = Math.round((new Date().setHours(0, 0, 0, 0) - new Date(timestamp).setHours(0, 0, 0, 0)) / 86400000)
  if (days <= 0) return 'Today'
  if (days === 1) return 'Yesterday'
  if (days < 7) return `${days} days ago`
  if (days < 30) return `${Math.round(days / 7)} wk ago`
  return date(timestamp)
}

function SetToken({ metrics }: { metrics?: Metrics }) {
  if (!metrics || metrics.kind === 'strength') {
    return <span className="session-set"><strong>{metrics?.reps ?? 0}</strong>@<strong>{metrics?.weightLb ?? 0}</strong>lb</span>
  }
  if (metrics.kind === 'holds') return <span className="session-set"><strong>{metrics.durationSeconds ?? 0}s</strong> hold</span>
  return <span className="session-set"><strong>{metrics.durationMinutes ?? 0} min</strong>{metrics.distanceMiles != null && <> · {metrics.distanceMiles} mi</>}</span>
}

export function PastWorkoutScreen({ sessionId, isGuest = false }: { sessionId: string; isGuest?: boolean }) {
  const session = useQuery(api.sessions.getByIdWithSets, isGuest ? 'skip' : { sessionId }) as SessionDetail | null | undefined
  const restart = useMutation(api.sessions.restartCompletedSession)
  const remove = useMutation(api.sessions.deleteSession)
  const [pending, setPending] = useState<'restart' | 'delete' | null>(null)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const [error, setError] = useState('')

  if (isGuest) return <Page title="Session"><Empty title="Sign in to view sessions"><p>See every set, weight and rep from your workouts.</p><a className="detail-button" href={appHref(`${window.location.pathname}?signin=1`)}>Sign in</a></Empty></Page>
  if (session === undefined) return <Page title="Session"><Loading /></Page>
  if (session === null) return <Page title="Session"><Empty title="Session unavailable"><p>It may have been deleted, or it belongs to a private profile.</p><a href={appHref('/dashboard')}>Back to dashboard</a></Empty></Page>

  const exercises = session.exercises.filter((exercise) => exercise.sets.length > 0 || session.status !== 'completed')
  const allSets = exercises.flatMap((exercise) => exercise.sets)
  const totalSets = session.totalSets ?? allSets.length
  const volume = session.totalVolumeLb ?? allSets.reduce((sum, set) => sum + (set.metrics?.kind === 'strength' ? (set.metrics.weightLb ?? 0) * (set.metrics.reps ?? 0) : 0), 0)
  const minutes = session.totalDurationMinutes ?? (session.endedAt ? (session.endedAt - session.startedAt) / 60000 : null)
  const time = (value: number) => new Date(value).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
  const title = session.title?.trim() || exercises.slice(0, 2).map((exercise) => exercise.exerciseName).join(', ') || 'Workout'
  const canManage = session.isOwner && session.status === 'completed'
  const isLive = session.isOwner && session.status === 'active'

  async function run(action: 'restart' | 'delete') {
    if (action === 'delete') {
      scheduleSessionDeletion(session!._id, title, async (id) => {
        await remove({ sessionId: id })
      })
      navigate('/sessions', { replace: true })
      return
    }
    setPending(action)
    setError('')
    try {
      await restart({ sessionId: session!._id })
      navigate('/session', { replace: true })
    } catch (actionError) {
      setError(actionError instanceof Error ? actionError.message : 'Something went wrong.')
      setPending(null)
    }
  }

  const overview = [
    { icon: <CalendarDays size={17} />, value: new Date(session.startedAt).toLocaleDateString(undefined, { weekday: 'long', month: 'long', day: 'numeric' }), detail: relativeDay(session.startedAt) },
    { icon: <AppIcon name="timer" size={17} />, value: minutes == null ? 'In progress' : formatDuration(minutes), detail: session.endedAt ? `${time(session.startedAt)} to ${time(session.endedAt)}` : `Started ${time(session.startedAt)}` },
    { icon: <BarbellIcon size={17} />, value: `${exercises.length} ${exercises.length === 1 ? 'exercise' : 'exercises'} · ${totalSets} ${totalSets === 1 ? 'set' : 'sets'}`, detail: volume > 0 ? `${Math.round(volume).toLocaleString()} lb total volume` : 'No weighted volume' },
  ]

  const action = canManage
    ? <a className="detail-nav-action" href={appHref(`/sessions/${encodeURIComponent(session._id)}/edit`)} aria-label="Edit session"><AppIcon name="edit" size={19} /></a>
    : undefined

  return <Page title="Session" back="/sessions" action={action}>
    <h1 className="session-title">{title}</h1>
    {isLive && <a className="detail-button session-continue" href={appHref('/session')}>Continue session</a>}
    <div className="detail-card session-overview">{overview.map((row) => <div className="session-overview-row" key={row.value}>
      <span className="session-overview-icon" aria-hidden="true">{row.icon}</span>
      <span><strong>{row.value}</strong><small>{row.detail}</small></span>
    </div>)}</div>
    {session.imageUrl && <img className="session-photo" src={session.imageUrl} alt="Session photo" />}
    {session.isOwner && <SessionPhoto sessionId={session._id} hasPhoto={Boolean(session.imageUrl)} />}
    {session.notes?.trim() && <p className="detail-card session-notes">{session.notes}</p>}
    <section className="detail-section">
      <h2>Exercises</h2>
      <div className="detail-card session-exercises">{exercises.length === 0
        ? <p className="detail-empty-copy">No sets were recorded in this session.</p>
        : exercises.map((exercise) => <a className="session-exercise" href={appHref(exerciseHref(exercise.exerciseId))} key={exercise._id}>
          <ExerciseIconBadge exercise={{ name: exercise.exerciseName, icon: exercise.icon, exerciseType: exercise.exerciseType }} />
          <span className="session-exercise-copy">
            <strong>{exercise.exerciseName}</strong>
            <span className="session-sets">{exercise.sets.length === 0 ? <span>No sets yet</span> : exercise.sets.map((set, index) => <span key={set._id}><SetToken metrics={set.metrics} />{index < exercise.sets.length - 1 && ', '}</span>)}</span>
          </span>
          <ChevronRight size={16} className="session-exercise-chevron" aria-hidden="true" />
        </a>)}</div>
    </section>
    {canManage && <div className="session-actions">
      <button className="detail-button session-restart" onClick={() => void run('restart')} disabled={pending != null}><RotateCcw size={17} />{pending === 'restart' ? 'Restarting…' : 'Restart session'}</button>
      {confirmDelete
        ? <div className="session-delete-confirm"><span>Delete permanently?</span><button className="detail-button is-secondary is-danger" onClick={() => void run('delete')} disabled={pending != null}>{pending === 'delete' ? 'Deleting…' : 'Delete'}</button><button className="detail-button is-secondary" onClick={() => setConfirmDelete(false)} disabled={pending != null}>Cancel</button></div>
        : <button className="session-delete" onClick={() => setConfirmDelete(true)}><AppIcon name="trash" size={15} />Delete session</button>}
      {error && <p className="session-error" role="alert">{error}</p>}
    </div>}
  </Page>
}
