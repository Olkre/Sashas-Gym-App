import { Component, useEffect, useRef, type ReactNode } from 'react'
import { UserRound } from 'lucide-react'
import { AppIcon } from '../components/icons/AppIcon'
import { appHref } from '../app-paths'
import { goBack } from '../navigation'
import { cn } from '../lib/utils'

export function BackButton({ back, className = 'detail-back' }: { back: string; className?: string }) {
  const label = back === '/settings' ? 'Profile' : null
  return <a className={cn(className, label && 'is-back-labeled')} href={appHref(back)} aria-label="Back" onClick={(event) => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button !== 0) return
    event.preventDefault()
    void goBack(back)
  }}><AppIcon name="sfChevronLeft" size={22} />{label && <span>{label}</span>}</a>
}

/** The page already shows its name as a heading, so the bar's copy appears only once that has scrolled away. */
function ScrollingTitle({ title, heading }: { title: string; heading: string }) {
  const label = useRef<HTMLSpanElement>(null)
  useEffect(() => {
    const span = label.current
    const target = span?.closest('.detail-page')?.querySelector(heading)
    if (!span || !target) return
    const bar = span.parentElement?.getBoundingClientRect().height ?? 0
    const observer = new IntersectionObserver(([entry]) => {
      span.classList.toggle('is-shown', !entry.isIntersecting && entry.boundingClientRect.top < bar)
    }, { rootMargin: `-${Math.round(bar)}px 0px 0px` })
    observer.observe(target)
    return () => observer.disconnect()
  }, [title, heading])
  return <span ref={label} className="detail-nav-title" aria-hidden="true">{title}</span>
}

export function Page({ title, children, back = '/dashboard', action, heading }: { title: string; children: ReactNode; back?: string; action?: ReactNode; /** Selector of the page's own large title. */ heading?: string }) {
  return <div className="detail-page"><header className="detail-nav"><BackButton back={back} />{heading ? <ScrollingTitle title={title} heading={heading} /> : <span>{title}</span>}{action ?? <i aria-hidden="true" />}</header><main className="detail-content">{children}</main></div>
}

export function Empty({ title, children }: { title: string; children?: ReactNode }) {
  return <div className="detail-empty"><UserRound size={28} /><h2>{title}</h2>{children}</div>
}

export function Loading() {
  return <div className="detail-loading" role="status"><span className="detail-loading-avatar" /><span /><span /><p>Loading…</p></div>
}

export class DetailPageBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false }
  static getDerivedStateFromError() { return { failed: true } }
  render() {
    return this.state.failed
      ? <Page title="Unavailable"><Empty title="Couldn’t load this page"><p>The link may be unavailable, or the connection was interrupted.</p><button className="detail-button" onClick={() => window.location.reload()}>Try again</button><a href={appHref('/dashboard')}>Back to dashboard</a></Empty></Page>
      : this.props.children
  }
}
