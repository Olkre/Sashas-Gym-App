import { useEffect, useState } from 'react'
import { useMutation } from 'convex/react'
import { anyApi } from 'convex/server'
import { Page, Loading } from '../../app/DetailPage'
import { AppAlert } from '../../components/AppAlert'
import { cn } from '../../lib/utils'
import { arrivedByPop } from '../../navigation'
import { BadgeMedallion } from './BadgeMedallion'
import { useBadges, type BadgeCategory, type BadgeStatus } from './badges'
import { plateSummary, platesPerSide, standardBar } from './strength-badge-art'

const SECTIONS: { category: BadgeCategory; label: string }[] = [
  { category: 'milestones', label: 'Milestones' },
  { category: 'strength', label: 'Strength' },
  { category: 'consistency', label: 'Consistency' },
  { category: 'volume', label: 'Volume' },
  { category: 'exploration', label: 'Exploration' },
]

function formatProgress(badge: BadgeStatus) {
  const { current, target } = badge.progress
  if (badge.id.startsWith('volume_') || badge.lift || badge.category === 'strength') {
    return `${Math.floor(current).toLocaleString()} / ${target.toLocaleString()} lb`
  }
  return `${Math.min(current, target).toLocaleString()} / ${target.toLocaleString()}`
}

function earnedLabel(badge: BadgeStatus) {
  if (badge.earnedAt == null) return 'Earned'
  return `Earned ${new Date(badge.earnedAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}`
}

const percent = (current: number, target: number) => `${Math.max(0, Math.min(1, current / Math.max(1, target))) * 100}%`

function BadgeTile({ badge, onOpen }: { badge: BadgeStatus; onOpen: () => void }) {
  return <button type="button" className={cn('badge-tile', !badge.earned && 'is-locked')} onClick={onOpen}>
    <BadgeMedallion badge={badge} />
    <strong>{badge.name}</strong>
    {badge.earned ? <small>Earned</small> : <>
      <span className="badges-bar" aria-hidden="true"><i style={{ width: percent(badge.progress.current, badge.progress.target) }} /></span>
      <small>{formatProgress(badge)}</small>
    </>}
  </button>
}

export function BadgesPage({ isGuest = false }: { isGuest?: boolean }) {
  const { data, timeZone } = useBadges(isGuest)
  const evaluate = useMutation(anyApi.badges.evaluateMine)
  const [instant] = useState(arrivedByPop)
  const [selected, setSelected] = useState<BadgeStatus | null>(null)
  const [open, setOpen] = useState(false)

  useEffect(() => {
    if (isGuest) return
    void evaluate({ timeZone }).catch(() => {
      // Opening the page still shows live progress from listMine.
    })
  }, [evaluate, isGuest, timeZone])

  if (isGuest) return <Page title="Badges" back="/settings"><p className="text-sm text-muted-foreground">Sign in to track badges and achievements.</p></Page>
  if (data === undefined) return <Page title="Badges" back="/settings"><Loading /></Page>

  const plates = selected?.lift && selected.progress.target > standardBar('lb') ? plateSummary(platesPerSide(selected.progress.target)) : null
  return <Page title="Badges" back="/settings">
    <div className={instant ? 'is-instant' : undefined}>
      <section className="badges-summary">
        <h2>{data.earnedCount} of {data.totalCount} badges earned</h2>
        <div className="badges-bar" aria-hidden="true"><i style={{ width: percent(data.earnedCount, data.totalCount) }} /></div>
      </section>
      {SECTIONS.map(section => {
        const badges = data.badges.filter(badge => badge.category === section.category)
        return badges.length > 0 && <section key={section.category} className="badges-section">
          <h2>{section.label}</h2>
          <ul className="badges-grid">{badges.map((badge) => <li key={badge.id}>
            <BadgeTile badge={badge} onOpen={() => { setSelected(badge); setOpen(true) }} />
          </li>)}</ul>
        </section>
      })}
    </div>
    <AppAlert open={open} onClose={() => setOpen(false)} title={selected?.name} message={selected && <>
      <p>{selected.description}</p>
      {plates && <p>{plates}</p>}
      <p>{selected.earned ? `${earnedLabel(selected)} · ${formatProgress(selected)}` : formatProgress(selected)}</p>
    </>}>
      <div className="app-alert-actions"><button type="button" onClick={() => setOpen(false)}>Close</button></div>
    </AppAlert>
  </Page>
}
