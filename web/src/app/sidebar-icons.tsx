import { useId, type ReactNode } from 'react'

/*
 * Colored sidebar icons for the active page: soft, glossy glyphs in the
 * spirit of macOS app icons. Each one is a 24×24 SVG with a top-lit
 * gradient, a thin highlight and a small drop shadow, so they still read at
 * the sidebar's 18px.
 */

type Stops = [string, string]

function Glyph({ children, defs, className }: { children: (id: (name: string) => string) => ReactNode; defs: (id: (name: string) => string) => ReactNode; className?: string }) {
  const base = useId().replace(/:/g, '')
  const id = (name: string) => `${base}-${name}`
  return <svg viewBox="0 0 24 24" aria-hidden="true" className={`sidebar-color-icon ${className ?? ''}`}>
    <defs>
      <filter id={id('shadow')} x="-20%" y="-20%" width="140%" height="150%">
        <feDropShadow dx="0" dy="0.8" stdDeviation="0.7" floodColor="#000" floodOpacity="0.22" />
      </filter>
      <linearGradient id={id('gloss')} x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stopColor="#fff" stopOpacity="0.55" />
        <stop offset="0.5" stopColor="#fff" stopOpacity="0" />
      </linearGradient>
      {defs(id)}
    </defs>
    <g filter={`url(#${id('shadow')})`}>{children(id)}</g>
  </svg>
}

function vertical(id: string, [top, bottom]: Stops) {
  return <linearGradient id={id} x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor={top} /><stop offset="1" stopColor={bottom} /></linearGradient>
}

/** Dashboard actions and highlights share the sidebar's material and lighting. */
export function SparklesColorIcon({ className = 'size-4' }: { className?: string } = {}) {
  const star = 'M10 3c1.1 5 2 5.9 7 7-5 1.1-5.9 2-7 7-1.1-5-2-5.9-7-7 5-1.1 5.9-2 7-7Z'
  return <Glyph className={className} defs={(id) => <>
    {vertical(id('violet'), ['#c7a5ff', '#7544dc'])}
    {vertical(id('blue'), ['#8de7ff', '#3896ef'])}
    {vertical(id('pink'), ['#ffb8df', '#e75aab'])}
  </>}>
    {(id) => <>
      <path d={star} fill={`url(#${id('violet')})`} />
      <path d={star} fill={`url(#${id('gloss')})`} />
      <path d="M19 1.5c.5 2.5 1 3 3.5 3.5-2.5.5-3 1-3.5 3.5-.5-2.5-1-3-3.5-3.5 2.5-.5 3-1 3.5-3.5Z" fill={`url(#${id('blue')})`} />
      <path d="M18 14c.6 2.9 1.1 3.4 4 4-2.9.6-3.4 1.1-4 4-.6-2.9-1.1-3.4-4-4 2.9-.6 3.4-1.1 4-4Z" fill={`url(#${id('pink')})`} />
    </>}
  </Glyph>
}

export function BoltColorIcon({ className = 'size-4' }: { className?: string } = {}) {
  const bolt = 'M13.5 1.75 3.75 13h6.5L8.5 22.25 20.25 9h-7l2-7.25Z'
  return <Glyph className={className} defs={(id) => vertical(id('gold'), ['#ffe78d', '#f39a13'])}>
    {(id) => <>
      <path d={bolt} fill={`url(#${id('gold')})`} stroke="#c98012" strokeWidth=".5" strokeLinejoin="round" />
      <path d={bolt} fill={`url(#${id('gloss')})`} />
    </>}
  </Glyph>
}

export function FlameColorIcon({ className = 'size-4' }: { className?: string } = {}) {
  const flame = 'M13 1.5c1.5 5.5 6.75 7.5 6.75 13.25A7.75 7.75 0 0 1 4.25 15c0-3.5 1.5-5.75 4-8-.25 3.25 1 4.25 1 4.25S12.5 8 13 1.5Z'
  return <Glyph className={className} defs={(id) => <>
    {vertical(id('fire'), ['#ffb756', '#ed5036'])}
    {vertical(id('core'), ['#fff0a1', '#ffb733'])}
  </>}>
    {(id) => <>
      <path d={flame} fill={`url(#${id('fire')})`} />
      <path d={flame} fill={`url(#${id('gloss')})`} />
      <path d="M12.75 11c.5 3 3.25 4.25 3.25 7a4 4 0 0 1-8 0c0-2 1-3.25 2.5-4.75-.25 1.75.5 2.25.5 2.25s1.5-1.75 1.75-4.5Z" fill={`url(#${id('core')})`} />
    </>}
  </Glyph>
}

export function ChartColorIcon({ className = 'size-4' }: { className?: string } = {}) {
  const bars: Array<[number, number, number, Stops]> = [
    [3, 13, 8, ['#bca5ff', '#8050d7']],
    [10, 8, 13, ['#9cb5ff', '#597ce7']],
    [17, 3, 18, ['#84deed', '#2aa9c4']],
  ]
  return <Glyph className={className} defs={(id) => bars.map(([, , , stops], i) => <g key={i}>{vertical(id(`bar${i}`), stops)}</g>)}>
    {(id) => bars.map(([x, y, height], i) => <g key={i}>
      <rect x={x} y={y} width="5" height={height} rx="1.6" fill={`url(#${id(`bar${i}`)})`} />
      <rect x={x} y={y} width="5" height={height} rx="1.6" fill={`url(#${id('gloss')})`} />
    </g>)}
  </Glyph>
}

/** Four tiles in four colors. */
export function DashboardColorIcon() {
  const tiles: Array<[number, number, Stops]> = [
    [3, 3, ['#6cb8ff', '#1f7bf2']],
    [13, 3, ['#ffb35c', '#f57a12']],
    [3, 13, ['#7be08f', '#25b04a']],
    [13, 13, ['#ff8fc0', '#e8457f']],
  ]
  return <Glyph defs={(id) => tiles.map(([, , stops], i) => <g key={i}>{vertical(id(`t${i}`), stops)}</g>)}>
    {(id) => tiles.map(([x, y], i) => <g key={i}>
      <rect x={x} y={y} width="8" height="8" rx="2.4" fill={`url(#${id(`t${i}`)})`} />
      <rect x={x} y={y} width="8" height="8" rx="2.4" fill={`url(#${id('gloss')})`} />
    </g>)}
  </Glyph>
}

/** A calendar page with a red header, like the Calendar app. */
export function SessionsColorIcon({ className }: { className?: string } = {}) {
  return <Glyph className={className} defs={(id) => <>
    {vertical(id('head'), ['#ff6b63', '#e0322b'])}
    {vertical(id('page'), ['#ffffff', '#e9ebef'])}
  </>}>
    {(id) => <>
      <rect x="2.5" y="3.5" width="19" height="18" rx="4" fill={`url(#${id('page')})`} />
      <path d="M6.5 3.5h11a4 4 0 0 1 4 4V9h-19V7.5a4 4 0 0 1 4-4Z" fill={`url(#${id('head')})`} />
      <path d="M6.5 3.5h11a4 4 0 0 1 4 4V9h-19V7.5a4 4 0 0 1 4-4Z" fill={`url(#${id('gloss')})`} />
      <rect x="7" y="1.75" width="2" height="4" rx="1" fill="#9b1d18" />
      <rect x="15" y="1.75" width="2" height="4" rx="1" fill="#9b1d18" />
      <g fill="#8b929e">
        <circle cx="7.5" cy="13" r="1.25" /><circle cx="12" cy="13" r="1.25" />
        <circle cx="7.5" cy="17.25" r="1.25" /><circle cx="12" cy="17.25" r="1.25" /><circle cx="16.5" cy="17.25" r="1.25" />
      </g>
      <circle cx="16.5" cy="13" r="1.5" fill="#e0322b" />
    </>}
  </Glyph>
}

/** A clipboard with a sheet and green checks. */
export function PlansColorIcon({ className }: { className?: string } = {}) {
  return <Glyph className={className} defs={(id) => <>
    {vertical(id('board'), ['#e2b47a', '#b9803f'])}
    {vertical(id('clip'), ['#c9ced6', '#7d8592'])}
  </>}>
    {(id) => <>
      <rect x="3.5" y="3" width="17" height="19.5" rx="3.5" fill={`url(#${id('board')})`} />
      <rect x="3.5" y="3" width="17" height="19.5" rx="3.5" fill={`url(#${id('gloss')})`} />
      <rect x="6" y="5.5" width="12" height="15" rx="1.5" fill="#fbfbfc" />
      <rect x="8.5" y="1.5" width="7" height="4.5" rx="1.6" fill={`url(#${id('clip')})`} />
      <g fill="none" stroke="#28b24b" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
        <path d="m7.75 10 1 1 1.75-2" /><path d="m7.75 15 1 1 1.75-2" />
      </g>
      <g stroke="#b5bbc5" strokeWidth="1.5" strokeLinecap="round">
        <path d="M12.5 10h3.5" /><path d="M12.5 15h3.5" />
      </g>
    </>}
  </Glyph>
}

/** A barbell with blue plates on a steel bar. */
export function ExercisesColorIcon({ className }: { className?: string } = {}) {
  return <Glyph className={className} defs={(id) => <>
    {vertical(id('plate'), ['#6aa8ff', '#2257d6'])}
    {vertical(id('bar'), ['#e4e7ec', '#8a929e'])}
  </>}>
    {(id) => <>
      <rect x="1" y="10.75" width="22" height="2.5" rx="1.25" fill={`url(#${id('bar')})`} />
      {[[3.5, 7.5, 3, 9], [6.75, 5, 3.5, 14], [13.75, 5, 3.5, 14], [17.5, 7.5, 3, 9]].map(([x, y, w, h], i) => <g key={i}>
        <rect x={x} y={y} width={w} height={h} rx="1.4" fill={`url(#${id('plate')})`} />
        <rect x={x} y={y} width={w} height={h} rx="1.4" fill={`url(#${id('gloss')})`} />
      </g>)}
    </>}
  </Glyph>
}

/** Two people, violet in front of teal. */
export function CommunityColorIcon({ className }: { className?: string } = {}) {
  return <Glyph className={className} defs={(id) => <>
    {vertical(id('front'), ['#b38cff', '#6b3fe0'])}
    {vertical(id('back'), ['#62e0d0', '#159c9c'])}
  </>}>
    {(id) => <>
      <circle cx="16.5" cy="7" r="3.25" fill={`url(#${id('back')})`} />
      <path d="M11.5 18.5c0-3.6 2.2-6 5-6s5 2.4 5 6c0 .8-.6 1.5-1.5 1.5h-7c-.9 0-1.5-.7-1.5-1.5Z" fill={`url(#${id('back')})`} />
      <circle cx="9" cy="8" r="3.75" fill={`url(#${id('front')})`} />
      <circle cx="9" cy="8" r="3.75" fill={`url(#${id('gloss')})`} />
      <path d="M2.5 20c0-4.2 2.7-7 6.5-7s6.5 2.8 6.5 7c0 .9-.7 1.5-1.6 1.5H4.1c-.9 0-1.6-.6-1.6-1.5Z" fill={`url(#${id('front')})`} />
      <path d="M2.5 20c0-4.2 2.7-7 6.5-7s6.5 2.8 6.5 7c0 .9-.7 1.5-1.6 1.5H4.1c-.9 0-1.6-.6-1.6-1.5Z" fill={`url(#${id('gloss')})`} />
    </>}
  </Glyph>
}

/** A silver gear, like System Settings. */
export function SettingsColorIcon({ className }: { className?: string } = {}) {
  const teeth = Array.from({ length: 8 }, (_, i) => i * 45)
  return <Glyph className={className} defs={(id) => <>
    {vertical(id('steel'), ['#cbd1da', '#7b8390'])}
    {vertical(id('hub'), ['#5d6573', '#9aa2ae'])}
    <mask id={id('gear')} maskUnits="userSpaceOnUse" x="0" y="0" width="24" height="24">
      {teeth.map((angle) => <rect key={angle} x="10.25" y="1.25" width="3.5" height="5" rx="1.1" fill="#fff" transform={`rotate(${angle} 12 12)`} />)}
      <circle cx="12" cy="12" r="8" fill="#fff" />
    </mask>
  </>}>
    {(id) => <>
      <rect width="24" height="24" fill={`url(#${id('steel')})`} mask={`url(#${id('gear')})`} />
      <circle cx="12" cy="12" r="3.5" fill={`url(#${id('hub')})`} />
    </>}
  </Glyph>
}

/*
 * Solid versions of the icons above, for inactive rows. They use the same
 * shapes, drawn in one color (currentColor). Details are cut out through a
 * mask, white keeps and black cuts, so the solid and colored icons match.
 */
const keep = '#fff'
const cut = '#000'

function Solid({ children }: { children: ReactNode }) {
  const mask = `${useId().replace(/:/g, '')}-mask`
  return <svg viewBox="0 0 24 24" aria-hidden="true">
    <mask id={mask} maskUnits="userSpaceOnUse" x="0" y="0" width="24" height="24">{children}</mask>
    <rect width="24" height="24" fill="currentColor" mask={`url(#${mask})`} />
  </svg>
}

export function DashboardSolidIcon() {
  return <Solid>
    {[[3, 3], [13, 3], [3, 13], [13, 13]].map(([x, y]) => <rect key={`${x}-${y}`} x={x} y={y} width="8" height="8" rx="2.4" fill={keep} />)}
  </Solid>
}

export function SessionsSolidIcon() {
  return <Solid>
    <rect x="2.5" y="3.5" width="19" height="18" rx="4" fill={keep} />
    <rect x="2.5" y="9" width="19" height="1.25" fill={cut} />
    <g fill={cut}>
      <circle cx="7.5" cy="13" r="1.25" /><circle cx="12" cy="13" r="1.25" /><circle cx="16.5" cy="13" r="1.5" />
      <circle cx="7.5" cy="17.25" r="1.25" /><circle cx="12" cy="17.25" r="1.25" /><circle cx="16.5" cy="17.25" r="1.25" />
    </g>
    <g fill={cut}><rect x="6.25" y="1" width="3.5" height="5.5" rx="1.75" /><rect x="14.25" y="1" width="3.5" height="5.5" rx="1.75" /></g>
    <g fill={keep}><rect x="7" y="1.75" width="2" height="4" rx="1" /><rect x="15" y="1.75" width="2" height="4" rx="1" /></g>
  </Solid>
}

export function PlansSolidIcon() {
  return <Solid>
    <rect x="3.5" y="3" width="17" height="19.5" rx="3.5" fill={keep} />
    <rect x="6" y="5.5" width="12" height="15" rx="1.5" fill={cut} />
    <rect x="7.75" y="0.75" width="8.5" height="6" rx="2.2" fill={cut} />
    <rect x="8.5" y="1.5" width="7" height="4.5" rx="1.6" fill={keep} />
    <g fill="none" stroke={keep} strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
      <path d="m7.75 10 1 1 1.75-2" /><path d="m7.75 15 1 1 1.75-2" />
      <path d="M12.5 10h3.5" /><path d="M12.5 15h3.5" />
    </g>
  </Solid>
}

export function ExercisesSolidIcon() {
  return <Solid>
    <rect x="1" y="10.75" width="22" height="2.5" rx="1.25" fill={keep} />
    {[[3.5, 7.5, 3, 9], [6.75, 5, 3.5, 14], [13.75, 5, 3.5, 14], [17.5, 7.5, 3, 9]].map(([x, y, w, h]) =>
      <rect key={x} x={x} y={y} width={w} height={h} rx="1.4" fill={keep} />)}
  </Solid>
}

const frontHead = { cx: 9, cy: 8, r: 3.75 }
const frontBody = 'M2.5 20c0-4.2 2.7-7 6.5-7s6.5 2.8 6.5 7c0 .9-.7 1.5-1.6 1.5H4.1c-.9 0-1.6-.6-1.6-1.5Z'

export function CommunitySolidIcon() {
  return <Solid>
    <circle cx="16.5" cy="7" r="3.25" fill={keep} />
    <path d="M11.5 18.5c0-3.6 2.2-6 5-6s5 2.4 5 6c0 .8-.6 1.5-1.5 1.5h-7c-.9 0-1.5-.7-1.5-1.5Z" fill={keep} />
    <g fill={cut} stroke={cut} strokeWidth="3" strokeLinejoin="round"><circle {...frontHead} /><path d={frontBody} /></g>
    <g fill={keep}><circle {...frontHead} /><path d={frontBody} /></g>
  </Solid>
}

export function SettingsSolidIcon() {
  return <Solid>
    {Array.from({ length: 8 }, (_, i) => i * 45).map((angle) =>
      <rect key={angle} x="10.25" y="1.25" width="3.5" height="5" rx="1.1" fill={keep} transform={`rotate(${angle} 12 12)`} />)}
    <circle cx="12" cy="12" r="8" fill={keep} />
    <circle cx="12" cy="12" r="3.5" fill={cut} />
  </Solid>
}
