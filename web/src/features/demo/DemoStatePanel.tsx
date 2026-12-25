// The demo's state switcher (`/app/?states`): shows which state the sample
// account is in, what can happen next, and every state to jump to.
import { useEffect, useRef, useState } from 'react'
import { useConvex } from 'convex/react'
import { AppIcon } from '../../components/icons/AppIcon'
import { appHref } from '../../app-paths'
import { useAppearance } from '../../app/appearance'
import { DEMO_STATES, demoStateIds, isDemoStateId, type DemoEvent, type DemoStateId } from './demo-states'
import type { DemoConvexClient } from './DemoConvexClient'
import { demoState } from './demo'
import './demo-states.css'

const groups = [...new Set(demoStateIds.map(id => DEMO_STATES[id].group))]

/** A clean start: the page loads again with the account already in that state. */
function open(state: DemoStateId) {
  window.location.assign(`${appHref(DEMO_STATES[state].path)}?states=${state}`)
}

export function DemoStatePanel() {
  const client = useConvex() as unknown as DemoConvexClient
  const [dark, setDark] = useAppearance()
  const [current, setCurrent] = useState<DemoStateId>(demoState && isDemoStateId(demoState) ? demoState : 'active')
  const [expanded, setExpanded] = useState(false)
  const root = useRef<HTMLDivElement>(null)

  useEffect(() => client.onDemoState(state => { if (isDemoStateId(state)) setCurrent(state) }), [client])
  useEffect(() => {
    if (!expanded) return
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') setExpanded(false) }
    const onPress = (event: PointerEvent) => { if (!root.current?.contains(event.target as Node)) setExpanded(false) }
    window.addEventListener('keydown', onKey)
    window.addEventListener('pointerdown', onPress)
    return () => { window.removeEventListener('keydown', onKey); window.removeEventListener('pointerdown', onPress) }
  }, [expanded])

  const state = DEMO_STATES[current]
  const next: readonly DemoEvent[] = state.next
  return <div ref={root} className="demo-states" data-expanded={expanded || undefined}>
    <button type="button" className="demo-states-pill" aria-expanded={expanded} aria-controls="demo-states-panel" onClick={() => setExpanded(value => !value)}>
      <i aria-hidden="true" /><span>{state.label}</span><AppIcon name="sfChevronDown" size={11} />
    </button>
    {expanded && <section id="demo-states-panel" className="demo-states-panel" aria-label="Demo states">
      <header><h2>{state.label}</h2><p>{state.detail}</p></header>
      <h3>What happens next</h3>
      <div className="demo-states-next">
        {next.map(event => <button key={event.id} type="button" onClick={() => { if (event.live) void client.sendDemoEvent(event.id); else open(event.to) }}>
          <span>{event.label}</span><small>{event.to === current ? 'Stays here' : DEMO_STATES[event.to].label}<AppIcon name="sfArrowRight" size={12} /></small>
        </button>)}
      </div>
      {groups.map(group => <div key={group}>
        <h3>{group}</h3>
        <div className="demo-states-chips">
          {demoStateIds.filter(id => DEMO_STATES[id].group === group).map(id => <button key={id} type="button" title={DEMO_STATES[id].detail} aria-current={id === current || undefined} onClick={() => open(id)}>{DEMO_STATES[id].label}</button>)}
        </div>
      </div>)}
      <button type="button" className="demo-states-theme" onClick={() => setDark(!dark)}>{dark ? 'Light mode' : 'Dark mode'}</button>
    </section>}
  </div>
}
