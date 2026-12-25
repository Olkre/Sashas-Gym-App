import { AppIcon } from '../components/icons/AppIcon'
import type { CSSProperties, ReactNode } from 'react'
import { ChevronRight } from 'lucide-react'
import { cn } from '../lib/utils'
import { appHref } from '../app-paths'
import { BackButton } from './DetailPage'

type TabPageProps = {
  title: string
  /** Replaces the visible title, like a segmented control in an iOS navigation bar. */
  center?: ReactNode
  description?: ReactNode
  actions?: ReactNode
  /** Where Back goes when there is no history to pop. Leave it out on tab roots. */
  back?: string
  /** Keeps Back on desktop too, for screens the sidebar doesn't link to. */
  pushed?: boolean
  /** `large` puts a big title under the bar on phones; `hidden` shows none there. */
  phoneTitle?: 'inline' | 'large' | 'hidden'
  className?: string
  children: ReactNode
}

/** An iOS screen: glass back button, centered title and glass actions on phones, a plain page title on desktop. */
export function TabPage({ title, center, description, actions, back, pushed = false, phoneTitle = 'inline', className, children }: TabPageProps) {
  return <div className={cn('dash tab-page', className)}>
    <main className="dash-main tab-page-main">
      <header className={cn('dash-header tab-page-header', `is-title-${phoneTitle}`, !back && !actions && 'is-bare')}>
        {back && <BackButton back={back} className={cn('app-glass-circle tab-page-back', !pushed && 'md:hidden')} />}
        <div className="tab-page-title">
          <h1 className={center ? 'sr-only' : undefined}>{title}</h1>
          {center}
          {description != null && <p>{description}</p>}
        </div>
        <div className="tab-page-actions">{actions}</div>
      </header>
      <div className="dash-content">{children}</div>
    </main>
  </div>
}

/** Position in BlurReveal's stagger; use it with the `app-reveal` class. */
export function revealStyle(index: number) {
  return { '--i': Math.min(index, 12) } as CSSProperties
}

/** A titled group of rows, like an inset grouped list on iOS. */
export function TabSection({ title, detail, children, className }: { title?: ReactNode; detail?: ReactNode; children: ReactNode; className?: string }) {
  return <section className={cn('tab-section', className)}>
    {title != null && <div className="tab-section-head">
      <h2>{title}</h2>
      {detail != null && <span>{detail}</span>}
    </div>}
    <ul className="tab-group">{children}</ul>
  </section>
}

function TabRowBody({ icon, title, subtitle, trailing, chevron = true }: { icon?: ReactNode; title: ReactNode; subtitle?: ReactNode; trailing?: ReactNode; chevron?: boolean }) {
  return <>
    {icon != null && <span className="tab-row-icon" aria-hidden="true">{icon}</span>}
    <span className="tab-row-text">
      <span className="tab-row-title">{title}</span>
      {subtitle != null && <span className="tab-row-subtitle">{subtitle}</span>}
    </span>
    {trailing != null && <span className="tab-row-value">{trailing}</span>}
    {chevron && <ChevronRight className="tab-row-chevron" size={17} strokeWidth={2.5} aria-hidden="true" />}
  </>
}

type TabRowProps = { id?: string; icon?: ReactNode; title: ReactNode; subtitle?: ReactNode; trailing?: ReactNode; danger?: boolean; accent?: boolean }

/** One row that opens a page: accent icon, title, an optional value, and a chevron. */
export function TabRow({ href, id, danger, accent, ...body }: TabRowProps & { href: string }) {
  return <li id={id} className="tab-row-item">
    <a href={appHref(href)} className={cn('tab-row', danger && 'is-danger', accent && 'is-accent')}><TabRowBody {...body} /></a>
  </li>
}

/** A row that acts in place (`onClick`), or just holds a control in `trailing`. */
export function TabActionRow({ id, onClick, disabled, danger, accent, chevron = false, children, ...body }: TabRowProps & { onClick?: () => void; disabled?: boolean; chevron?: boolean; children?: ReactNode }) {
  const className = cn('tab-row', danger && 'is-danger', accent && 'is-accent')
  return <li id={id} className="tab-row-item">
    {onClick
      ? <button type="button" className={className} disabled={disabled} onClick={onClick}><TabRowBody {...body} chevron={chevron} /></button>
      : <div className={cn(className, 'is-static')}><TabRowBody {...body} chevron={false} /></div>}
    {children}
  </li>
}

/** UISegmentedControl. */
export function Segmented<T extends string>({ label, options, value, onChange, disabled }: { label: string; options: readonly { value: T; label: string }[]; value: T; onChange: (value: T) => void; disabled?: boolean }) {
  const selected = options.findIndex(option => option.value === value)
  return <div className="app-segmented" role="radiogroup" aria-label={label} style={{ '--count': options.length, '--selected': selected } as CSSProperties}>
    {selected >= 0 && <span className="app-segmented-thumb" aria-hidden="true" />}
    {options.map(option => <button key={option.value} type="button" role="radio" aria-checked={option.value === value} disabled={disabled} onClick={() => onChange(option.value)}>{option.label}</button>)}
  </div>
}

export function TabPill({ children, className }: { children: ReactNode; className?: string }) {
  return <span className={cn('inline-flex h-6 shrink-0 items-center gap-1 rounded-full bg-muted px-2.5 text-xs font-medium tabular-nums text-muted-foreground', className)}>{children}</span>
}

export function TabSearch({ label, placeholder, value, onChange, autoFocus, onFocusChange, onSubmit }: { label: string; placeholder: string; value: string; onChange: (value: string) => void; autoFocus?: boolean; onFocusChange?: (focused: boolean) => void; onSubmit?: () => void }) {
  return <label className="tab-search">
    <AppIcon name="search" size={16} className="text-muted-foreground" />
    <input type="search" autoFocus={autoFocus} aria-label={label} placeholder={placeholder} value={value} onChange={(event) => onChange(event.target.value)}
      onFocus={() => onFocusChange?.(true)} onBlur={() => onFocusChange?.(false)} onKeyDown={(event) => { if (event.key === 'Enter' && !event.nativeEvent.isComposing) onSubmit?.() }} />
  </label>
}

/** Rounded filter chips, like the iOS muscle pills. */
export function TabChips<T extends string>({ label, options, value, onChange, format = (option) => option }: { label: string; options: readonly T[]; value: T; onChange: (value: T) => void; format?: (option: T) => ReactNode }) {
  return <div className="tab-chips" role="radiogroup" aria-label={label}>
    {options.map((option) => <button key={option} type="button" role="radio" aria-checked={value === option} className="tab-chip" onClick={() => onChange(option)}>{format(option)}</button>)}
  </div>
}

export function TabEmpty({ icon, title, children }: { icon: ReactNode; title: string; children?: ReactNode }) {
  return <div className="tab-empty">
    <span className="tab-empty-icon" aria-hidden="true">{icon}</span>
    <h2 className="text-base font-semibold tracking-tight">{title}</h2>
    {children && <div className="grid max-w-sm justify-items-center gap-3 text-sm text-muted-foreground">{children}</div>}
  </div>
}

export function TabLoading({ rows = 5 }: { rows?: number }) {
  return <div className="tab-group" role="status" aria-label="Loading content" aria-busy="true">
    {Array.from({ length: rows }, (_, i) => <div key={i} className="tab-loading-row">
      <span className="size-7 shrink-0 motion-safe:animate-pulse rounded-full bg-muted" />
      <span className="h-3.5 w-2/5 motion-safe:animate-pulse rounded bg-muted" />
    </div>)}
  </div>
}
