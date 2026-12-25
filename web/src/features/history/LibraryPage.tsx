import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react'
import { appHref } from '../../app-paths'
import { TabPage } from '../../app/TabPage'
import { AppIcon } from '../../components/icons/AppIcon'
import { cn } from '../../lib/utils'
import { arrivedByPop, navigate } from '../../navigation'
import './library.css'

type Segment = 'history' | 'plans'
const segments = [
  { id: 'history', label: 'History', href: '/sessions' },
  { id: 'plans', label: 'Plans', href: '/planned-workouts' },
] as const

/** Set while a tap on the switch changes the route, so the new screen's thumb slides over from the old side. */
let sliding = false

function LibrarySwitch({ selected }: { selected: Segment }) {
  const [slides] = useState(() => sliding)
  useEffect(() => { sliding = false }, [])
  return <nav className={cn('library-switch', selected === 'plans' && 'is-plans', slides && 'is-sliding')} aria-label="Workout library"
    style={{ '--slide-from': selected === 'plans' ? '0%' : '100%' } as CSSProperties}>
    <span className="library-switch-thumb" aria-hidden="true" />
    {segments.map(segment => <a key={segment.id} href={appHref(segment.href)} aria-current={segment.id === selected ? 'page' : undefined} onClick={event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button !== 0) return
      event.preventDefault()
      if (segment.id === selected) return
      sliding = true
      // One screen with two segments: Back leaves it instead of flipping the switch.
      void navigate(segment.href, { replace: true }).finally(() => { sliding = false })
    }}>{segment.label}</a>)}
  </nav>
}

/** iOS `WorkoutLibraryViewController`: past workouts and saved plans behind one switch. */
export function LibraryPage({ selected, actions, children }: { selected: Segment; actions?: ReactNode; children: ReactNode }) {
  const [instant] = useState(arrivedByPop)
  return <TabPage title={selected === 'history' ? 'History' : 'Plans'} center={<LibrarySwitch selected={selected} />} back="/dashboard" actions={actions} className={instant ? 'is-instant' : undefined}>
    {children}
  </TabPage>
}

export function LibraryRow({ href, leading, title, subtitle, caption, plan = false }: { href: string; leading: ReactNode; title: string; subtitle?: string; caption?: string; plan?: boolean }) {
  return <li>
    <a className={cn('library-row', plan && 'is-plan')} href={appHref(href)}>
      {leading}
      <span className="library-row-text">
        <span className="library-row-title">{title}</span>
        {subtitle && <span className="library-row-subtitle">{subtitle}</span>}
        {caption && <span className="library-row-caption">{caption}</span>}
      </span>
      <span className="library-row-arrow" aria-hidden="true"><AppIcon name="sfArrowRight" size={17} /></span>
    </a>
  </li>
}

/** The line under the list. More rows load as it comes into view, as on iOS. */
export function LibraryFooter({ status, empty, count, loadMore }: { status: 'LoadingFirstPage' | 'CanLoadMore' | 'LoadingMore' | 'Exhausted'; empty: string; count: number; loadMore: () => void }) {
  const more = useRef<HTMLButtonElement>(null)
  const load = useRef(loadMore)
  useEffect(() => { load.current = loadMore })
  useEffect(() => {
    if (status !== 'CanLoadMore' || !more.current) return
    const observer = new IntersectionObserver(entries => { if (entries.some(entry => entry.isIntersecting)) load.current() }, { rootMargin: '400px' })
    observer.observe(more.current)
    return () => observer.disconnect()
  }, [status, count])
  if (status === 'CanLoadMore') return <button ref={more} type="button" className="library-footer" onClick={loadMore}>Load more</button>
  return <p className="library-footer" role="status">{status === 'Exhausted' ? count === 0 ? empty : 'You’re all caught up' : 'Loading…'}</p>
}
