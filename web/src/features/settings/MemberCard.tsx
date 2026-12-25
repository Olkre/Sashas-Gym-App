import { useEffect, useRef, useState, type PointerEvent, type ReactNode } from 'react'
import { Medal, UserRound } from 'lucide-react'
import { appHref } from '../../app-paths'
import { AppIcon } from '../../components/icons/AppIcon'
import { revealStyle } from '../../app/TabPage'
import { BadgeMedallion } from './BadgeMedallion'
import type { BadgesResponse } from './badges'
import { cn } from '../../lib/utils'
import './member-card.css'

const reducedMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches

function Stat({ icon, value, label }: { icon: ReactNode; value: ReactNode; label: string; }) {
  return <div className="member-stat">{icon}<strong>{value}</strong><span>{label}</span></div>
}

/** iOS Profile's member card: a front with your stats, and earned badges on the back. */
export function MemberCard({ name, email, photo, badges, flipped, onFlip }: { name: string; email?: string; photo?: string; badges: BadgesResponse | undefined; flipped: boolean; onFlip: () => void }) {
  const card = useRef<HTMLDivElement>(null)
  // The face on show trails `flipped`: it changes while the card is edge-on.
  const [back, setBack] = useState(flipped)
  // The front builds up piece by piece once, not every time it comes back round.
  const [turned, setTurned] = useState(false)
  const down = useRef(false)

  useEffect(() => {
    if (back === flipped) return
    const element = card.current
    if (!element || reducedMotion()) {
      const frame = requestAnimationFrame(() => setBack(flipped))
      return () => cancelAnimationFrame(frame)
    }
    const turn = flipped ? 1 : -1
    const spring = getComputedStyle(element).getPropertyValue('--ios-flip').trim() || 'ease-out'
    let live = true
    const out = element.animate([{ transform: 'none' }, { transform: `rotateY(${90 * turn}deg)`, boxShadow: '0 8px 36px rgb(0 0 0 / .03)' }], { duration: 170, easing: 'ease-in', fill: 'forwards' })
    void out.finished.then(() => {
      if (!live) return
      setTurned(true)
      setBack(flipped)
      element.animate([{ transform: `rotateY(${-90 * turn}deg)`, boxShadow: '0 8px 36px rgb(0 0 0 / .03)' }, { transform: 'none' }], { duration: 500, easing: spring })
      out.cancel()
    }).catch(() => {})
    return () => { live = false; out.cancel() }
  }, [flipped, back])

  function tilt(event: PointerEvent<HTMLDivElement>) {
    const element = card.current
    if (!element || !down.current || reducedMotion()) return
    const box = event.currentTarget.getBoundingClientRect()
    const x = Math.max(-1, Math.min(1, (event.clientX - box.left) / box.width * 2 - 1))
    const y = Math.max(-1, Math.min(1, (event.clientY - box.top) / box.height * 2 - 1))
    element.style.transform = `rotateX(${-y * 8}deg) rotateY(${x * 8}deg) scale(.985)`
  }
  function release() {
    down.current = false
    if (card.current) card.current.style.transform = ''
  }

  const latest = (badges?.badges ?? []).filter(badge => badge.earned).sort((a, b) => (b.earnedAt ?? 0) - (a.earnedAt ?? 0)).slice(0, 4)
  return <div className="member-stage" onPointerDown={event => { if (event.button === 0) { down.current = true; tilt(event) } }} onPointerMove={tilt} onPointerUp={release} onPointerCancel={release} onPointerLeave={release}
    onClick={event => { if (!(event.target as Element).closest('a, button')) onFlip() }}>
    <div ref={card} className={cn('member-card', turned && 'is-turned')}>
      {back ? <div className="member-face is-back">
        <div className="member-back-head">
          <span><strong>Earned badges</strong><small>{badges ? `${badges.earnedCount}/${badges.totalCount}` : '–'}</small></span>
          <a className="app-glass-capsule member-all" href={appHref('/badges')}>All badges<AppIcon name="sfChevronRight" size={11} /></a>
        </div>
        {latest.length > 0
          ? <ul className="member-badges">{latest.map((badge, index) => <li key={badge.id} style={revealStyle(index)}><BadgeMedallion badge={badge} /><span>{badge.name}</span></li>)}</ul>
          : <p className="member-empty">Finish a workout to earn your first badge.</p>}
      </div> : <div className="member-face">
        <div className="member-person">
          <span className="member-photo app-reveal" style={revealStyle(0)}>{photo ? <img src={photo} alt="" draggable={false} /> : <UserRound size={30} />}</span>
          <span className="member-name app-reveal" style={revealStyle(1)}><h2>{name}</h2>{email && <span>{email}</span>}</span>
        </div>
        <div className="member-stats app-reveal" style={revealStyle(2)}>
          <Stat icon={<AppIcon name="dumbbell" size={20} className="is-green" />} value={badges?.stats.completedSessions.toLocaleString() ?? '–'} label="Workouts" />
          <Stat icon={<AppIcon name="flame" size={20} className="is-orange" />} value={badges?.stats.currentStreakDays ?? '–'} label="Day streak" />
          <Stat icon={<Medal size={19} strokeWidth={2.4} className="is-purple" />} value={badges ? `${badges.earnedCount}/${badges.totalCount}` : '–'} label="Badges" />
        </div>
      </div>}
    </div>
  </div>
}
