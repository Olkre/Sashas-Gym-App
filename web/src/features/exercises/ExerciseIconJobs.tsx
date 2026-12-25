import { useEffect, useState } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Sparkles } from 'lucide-react'

type Job = { id: string; exerciseId: string; name: string; status: string; createdAt: number; error: string | null }
const EXPECTED_DURATION_MS = 120_000

export function ExerciseIconJobs({ isGuest }: { isGuest: boolean }) {
  const jobs = useQuery(anyApi.exerciseIcons.list, isGuest ? 'skip' : {}) as Job[] | undefined
  const acknowledge = useMutation(anyApi.exerciseIcons.acknowledge)
  const [error, setError] = useState('')
  const [now, setNow] = useState(0)
  const active = jobs?.filter(job => ['queued', 'generating'].includes(job.status)) ?? []
  const terminal = jobs?.filter(job => !['queued', 'generating'].includes(job.status)) ?? []

  useEffect(() => {
    if (!active.length) return
    const interval = window.setInterval(() => setNow(Date.now()), 1000)
    return () => window.clearInterval(interval)
  }, [active.length])

  if (!active.length && !terminal.length) return null

  return <div className="training-notices" aria-label="Exercise icon updates">
    {active.map(job => {
      const elapsed = Math.max(0, now - job.createdAt)
      const progress = Math.min(92, Math.max(4, elapsed / EXPECTED_DURATION_MS * 92))
      const estimate = elapsed < EXPECTED_DURATION_MS
        ? 'Usually takes about 1–2 minutes.'
        : 'Taking longer than usual. The image service can take up to 7 minutes.'
      return <div className="training-notice training-notice-progress" key={job.id}>
        <div className="training-notice-icon" aria-hidden="true"><Sparkles size={18} /></div>
        <div className="training-notice-body">
          <strong>{job.name} icon</strong>
          <p role="status">{job.status === 'queued' ? 'Getting things ready…' : 'Creating your exercise artwork…'}</p>
          <div className="training-notice-progress-row">
            <div className="training-notice-progress-track" role="progressbar" aria-label={`Estimated progress for ${job.name} icon`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(progress)} aria-valuetext={estimate}>
              <span style={{ transform: `scaleX(${progress / 100})` }} />
            </div>
            <small>{estimate}</small>
          </div>
        </div>
      </div>
    })}
    {terminal.map(job => <div className="training-notice" key={job.id}>
      <span role="status">{job.status === 'succeeded' ? `${job.name} icon is ready.` : job.error || `${job.name} icon was not changed.`}</span>
      <button type="button" aria-label={`Dismiss ${job.name} icon update`} onClick={() => void acknowledge({ jobId: job.id }).catch(() => setError('Could not dismiss this update.'))}>×</button>
    </div>)}
    {error && <p role="alert">{error}</p>}
  </div>
}

export function GenerateExerciseIcon({ exerciseId }: { exerciseId: string }) {
  const jobs = useQuery(anyApi.exerciseIcons.list, {}) as Job[] | undefined
  const start = useMutation(anyApi.exerciseIcons.start)
  const [starting, setStarting] = useState(false)
  const [error, setError] = useState('')
  const active = jobs?.some(job => job.exerciseId === exerciseId && ['queued', 'generating'].includes(job.status)) ?? false

  async function generate() {
    setStarting(true)
    setError('')
    try {
      await start({ exerciseId })
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not generate an icon.')
    } finally {
      setStarting(false)
    }
  }

  return <div className="exercise-icon-generator">
    <span className="exercise-icon-generator-mark" aria-hidden="true"><Sparkles size={20} /></span>
    <div className="exercise-icon-generator-copy">
      <h2>Custom exercise icon</h2>
      <p>Make artwork that matches the SGym exercise library. It usually takes about 1–2 minutes, and you can leave this screen while it works.</p>
    </div>
    <button type="button" className="detail-button" disabled={starting || active} onClick={() => void generate()}>
      <Sparkles size={16} aria-hidden="true" />
      {starting || active ? 'Generating…' : 'Generate icon'}
    </button>
    {error && <p role="alert" className="detail-error exercise-icon-generator-error">{error}</p>}
  </div>
}
