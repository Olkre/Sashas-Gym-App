import { useLayoutEffect, useRef, type ComponentProps } from 'react'
import { AppIcon } from '../../components/icons/AppIcon'
import { appHref } from '../../app-paths'
import { BodyMap } from '../../components/BodyMap'
import { navigate } from '../../navigation'
import { hasWork, type CatalogExercise, type DraftExercise } from '../sessions/workout-session'

type MuscleUsage = NonNullable<ComponentProps<typeof BodyMap>['items']>

export function SessionSummaryView({ sessionId, startedAt, endedAt, exercises, muscles, catalog }: {
  sessionId: string
  startedAt: number
  endedAt: number
  exercises: DraftExercise[]
  muscles: MuscleUsage
  catalog: CatalogExercise[] | undefined
}) {
  const heading = useRef<HTMLHeadingElement>(null)
  useLayoutEffect(() => {
    window.scrollTo(0, 0)
    heading.current?.focus({ preventScroll: true })
  }, [])

  const unit = localStorage.getItem('FastGym.weightUnit') === 'kg' ? 'kg' : 'lb'
  const categories = new Map<string, number>()
  const byId = new Map(catalog?.map(exercise => [exercise.id, exercise]))
  let volume = 0
  let setCount = 0
  for (const exercise of exercises) {
    const sets = exercise.sets.filter(set => hasWork(set.metrics))
    setCount += sets.length
    for (const { metrics } of sets) {
      if (metrics.kind === 'strength') volume += (metrics.reps ?? 0) * (metrics.weightLb ?? 0)
    }
    const category = byId.get(exercise.exerciseId)?.categories[0]
    if (category) categories.set(category, (categories.get(category) ?? 0) + sets.length)
  }
  const minutes = Math.floor(Math.max(0, endedAt - startedAt) / 60000)
  const displayVolume = unit === 'kg' ? volume * 0.45359237 : volume
  const volumeText = displayVolume >= 1000 ? `${(displayVolume / 1000).toLocaleString(undefined, { maximumFractionDigits: 1 })}k` : Math.round(displayVolume).toLocaleString()
  const tiles = [
    { label: 'Duration', value: minutes >= 60 ? `${Math.floor(minutes / 60)}h ${minutes % 60}m` : `${minutes}m`, icon: 'clock', color: '#3999ff' },
    { label: 'Exercises', value: exercises.length, icon: 'training', color: '#e47722' },
    { label: 'Sets', value: setCount, icon: 'layers', color: '#a369d8' },
    { label: 'Volume', value: `${volumeText} ${unit}`, icon: 'weight', color: '#30a05c' },
  ] as const

  return <div className="detail-page session-summary">
    <main className="detail-content session-summary-content">
      <div className="session-summary-toolbar"><button type="button" className="detail-button" onClick={() => void navigate('/dashboard', { replace: true })}>Done</button></div>
      <header className="session-summary-heading">
        <span className="session-summary-check"><AppIcon name="check" size={32} /></span>
        <h1 ref={heading} tabIndex={-1}>Nice work.</h1>
        <p>{exercises.slice(0, 2).map(exercise => exercise.name).join(' + ') || 'Workout complete'}</p>
      </header>
      {muscles.length > 0 && <section>
        <h2>Muscles trained</h2>
        <div className="detail-card session-summary-map"><BodyMap items={muscles} period="this session" /></div>
      </section>}
      <dl className="session-summary-grid">
        {tiles.map(({ label, value, icon, color }) => <div key={label} className="detail-card session-summary-tile">
          <AppIcon name={icon} size={19} style={{ color }} />
          <dt>{label}</dt><dd>{value}</dd>
        </div>)}
      </dl>
      {categories.size > 0 && <section className="detail-card session-summary-categories">
        <h2>Muscle categories</h2>
        <ul>{[...categories].sort(([a, aCount], [b, bCount]) => bCount - aCount || a.localeCompare(b)).map(([name, count]) =>
          <li key={name}><strong>{count}</strong> {name}</li>,
        )}</ul>
      </section>}
      <a className="detail-button is-secondary" href={appHref(`/sessions/${encodeURIComponent(sessionId)}`)} onClick={event => {
        if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button !== 0) return
        event.preventDefault()
        void navigate(event.currentTarget.href, { replace: true })
      }}>View workout</a>
    </main>
  </div>
}
