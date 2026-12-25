import { bodySvgPaths } from '../bodySvgPaths'
import { MUSCLE_MAP, resolveMuscleMapIds } from './muscle-usage-types'

/**
 * `<sgym-bodymap>` — embeddable visual bodymap for any HTML page.
 *
 * ```html
 * <script type="module" src="/src/components/sgym-bodymap-element.ts"></script>
 * <sgym-bodymap
 *   title="Barbell bench press"
 *   mode="activation"
 *   gender="female"
 *   muscles='[{"name":"Upper Chest","value":100},{"name":"Triceps","value":70}]'
 * ></sgym-bodymap>
 * ```
 *
 * `mode="activation"` colors regions blue by 0–100 activation.
 * `mode="volume"` colors regions green by progress to `total` sets.
 * `gender="female"` selects the female variant (male is the standard).
 */

export type SgymBodymapMuscle = {
  name: string
  value: number
  total?: number
  role?: 'primary' | 'secondary'
}

const INACTIVE = '#dfe5ed'
const BLUE: [number, number, number] = [71, 121, 239]
const BLUE_BASE: [number, number, number] = [219, 227, 239]
const GREENS: Array<[number, number, number]> = [
  [255, 250, 112],
  [255, 218, 28],
  [199, 227, 0],
  [125, 214, 64],
  [87, 173, 31],
  [56, 144, 0],
]

function mix(a: [number, number, number], b: [number, number, number], t: number): string {
  const c = Math.max(0, Math.min(1, t))
  return `rgb(${a.map((v, i) => Math.round(v + (b[i] - v) * (1 - c))).join(', ')})`
}

function green(ratio: number): string {
  const pos = Math.max(0, Math.min(1, ratio)) * (GREENS.length - 1)
  const lo = Math.min(Math.floor(pos), GREENS.length - 2)
  const f = pos - lo
  return `rgb(${GREENS[lo].map((v, i) => Math.round(v + (GREENS[lo + 1][i] - v) * f)).join(', ')})`
}

function esc(value: string): string {
  return value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
}

export function sgymBodymapSvg(
  muscles: SgymBodymapMuscle[],
  mode: 'activation' | 'volume',
  gender: 'male' | 'female' = 'male',
): string {
  const max = Math.max(1, ...muscles.map((m) => m.value))
  const variant = bodySvgPaths[gender]
  // Female has no dedicated Upper Chest (2) / Front Delts (4) paths.
  const paths: Record<string, readonly string[]> = { ...(variant.paths as Record<string, readonly string[]>) }
  if (gender === 'female') {
    paths['2'] = paths['1']
    paths['4'] = paths['5']
  }
  const fillById = new Map<number, string>()
  const infoById = new Map<number, { name: string; value: number }>()
  for (const muscle of muscles) {
    if (muscle.value <= 0) continue
    const base = mode === 'activation' ? muscle.value / 100 : muscle.total !== undefined && muscle.total > 0 ? muscle.value / muscle.total : muscle.value / max
    const ratio = Math.max(0, Math.min(1, base))
    const fill = mode === 'activation' ? mix(BLUE, BLUE_BASE, Math.max(0.28, ratio)) : green(ratio)
    for (const id of resolveMuscleMapIds(muscle.name)) {
      fillById.set(id, fill)
      const current = infoById.get(id)
      if (!current || muscle.value > current.value) infoById.set(id, { name: String(muscle.name), value: Number(muscle.value) })
    }
  }
  const heads = variant.static.map((d) => `<path d="${d}" fill="#e8edf2"/>`).join('')
  const bodies = Object.entries(paths)
    .map(([idText, ds]) => {
      const id = Number(idText)
      const fill = fillById.get(id) ?? INACTIVE
      const info = infoById.get(id)
      const tip = info && mode === 'activation' ? `${info.name} • ${Math.round(info.value)}%` : (info?.name ?? MUSCLE_MAP[id] ?? `Muscle ${id}`)
      const attrs = info ? ` data-mid="${id}" data-name="${esc(info.name)}"${mode === 'activation' ? ` data-value="${Math.round(info.value)}"` : ''}` : ''
      return (ds as readonly string[])
        .map(
          (d) =>
            `<path d="${d}" fill="${fill}" fill-opacity="${fillById.has(id) ? 1 : 0.85}"${attrs}><title>${esc(tip)}</title></path>`,
        )
        .join('')
    })
    .join('')
  return `<svg viewBox="${variant.contentViewBox}" role="img" aria-label="Muscle map">${heads}${bodies}</svg>`
}

class SgymBodymapElement extends HTMLElement {
  static observedAttributes = ['title', 'mode', 'muscles', 'gender']

  connectedCallback() {
    this.render()
  }

  attributeChangedCallback() {
    if (this.isConnected) this.render()
  }

  private render() {
    const title = this.getAttribute('title') || ''
    const mode = this.getAttribute('mode') === 'volume' ? 'volume' : 'activation'
    const gender = this.getAttribute('gender') === 'female' ? 'female' : 'male'
    let muscles: SgymBodymapMuscle[] = []
    try {
      const parsed = JSON.parse(this.getAttribute('muscles') || '[]')
      if (Array.isArray(parsed)) muscles = parsed
    } catch {
      muscles = []
    }
    this.innerHTML = `<section class="sgym-bodymap" aria-label="${esc(title || 'Muscle map')}">
      <style>
        .sgym-bodymap { font-family: inherit; }
        .sgym-bodymap h4 { margin: 0 0 8px; font-size: 15px; }
        .sgym-bodymap svg { display: block; width: 100%; height: auto; max-height: 100%; }
        .sgym-bodymap svg path[data-mid] { cursor: pointer; transition: opacity 160ms ease, filter 160ms ease; }
        .sgym-bodymap svg:has(path[data-mid]:hover) path[data-mid]:not(:hover) { opacity: 0.25; }
        .sgym-bodymap svg path[data-mid]:hover { filter: brightness(1.1) saturate(1.3); }
      </style>
      ${title ? `<h4>${esc(title)}</h4>` : ''}
      ${sgymBodymapSvg(muscles, mode, gender)}
    </section>`
  }
}

if (!customElements.get('sgym-bodymap')) {
  customElements.define('sgym-bodymap', SgymBodymapElement)
}
