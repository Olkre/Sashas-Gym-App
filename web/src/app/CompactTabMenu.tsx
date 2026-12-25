import { GlassLayer, GlassLens, type GlassOptics } from '@/components/liquid-glass'
import homeGlyph from '../components/icons/glyphs/home.svg?raw'
import coachGlyph from '../components/icons/glyphs/coach.svg?raw'
import profileGlyph from '../components/icons/glyphs/profile.svg?raw'
import { isEmbeddedDemo } from '../features/demo/demo'
import { appHref } from '../app-paths'

/** Quieter than the kit's default glass: iOS's tab bar is a near-white capsule with a faint rim and a soft shadow. */
const TAB_BAR_OPTICS: GlassOptics = { saturation: 1.4, bevel: 0.15, rim: 0.25, inner: 0.15, light: 0.6, fresnel: 0.2, reflection: 0, caustic: 0, mirror: 0, dispersion: 0, cursorLight: false, shadow: 0.35, dark: { tint: 0.88, tintColor: '#1e1e1e' } }

/**
 * The tab icons as inline SVG rather than AppIcon's masked span: the glass lens paints what is
 * under it from a snapshot of the page, which draws an <svg> but not a CSS image mask (that came
 * out as a solid square of the icon's colour while the lens moved).
 */
const TAB_GLYPHS = { home: homeGlyph, coach: coachGlyph, profile: profileGlyph } as const

/**
 * The phone tab bar, like iOS 26's: a capsule of clear Liquid Glass over the page, with a
 * glass lens that slides to the selected tab (and can be dragged across the tabs).
 */
export function CompactTabMenu({ selected, coachHref }: {
  selected: 'home' | 'coach' | 'profile'
  /** Missing while AI features are off: there is no Coach tab. */
  coachHref?: string
}) {
  const tabs = [
    { id: 'home', label: 'Home', href: '/dashboard' },
    ...(coachHref ? [{ id: 'coach', label: 'Coach', href: coachHref } as const] : []),
    { id: 'profile', label: 'Profile', href: '/settings' },
  ] as const
  return <nav className="mobile-app-tabs" data-glass-host="" aria-label="Main navigation">
    {!isEmbeddedDemo && <GlassLayer tint={0.9} blur={10} swell={false} optics={TAB_BAR_OPTICS} />}
    <div className="mobile-app-tabs-list" role="tablist" aria-orientation="horizontal">
      {!isEmbeddedDemo && <GlassLens value={selected} />}
      {tabs.map(({ id, label, href }) => <a key={id} href={appHref(href)} role="tab" aria-label={label}
        aria-selected={id === selected} aria-current={id === selected ? 'location' : undefined}
        onClick={event => {
          if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
          const current = new URL(event.currentTarget.href)
          if (current.pathname === window.location.pathname && current.search === window.location.search) event.preventDefault()
        }}>
        {id === selected && <span aria-hidden data-glass-highlight="" className="mobile-app-tabs-highlight" />}
        <span aria-hidden className="mobile-app-tabs-glyph" dangerouslySetInnerHTML={{ __html: TAB_GLYPHS[id] }} />
      </a>)}
    </div>
  </nav>
}
