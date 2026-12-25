import type { EditorView, TooltipView } from '@codemirror/view'
import { appHref } from '../../app-paths'
import { TYPE_LABELS, type CatalogExercise } from '../sessions/workout-session'

type ExerciseDetails = Pick<CatalogExercise, 'id' | 'exerciseType' | 'categories' | 'muscleActivations'> & {
  description?: string | null
}

export type RelatedExercises = {
  total: number
  items: Array<{ id: string; name: string; image: string; percent?: number }>
}

export type MentionPreview = {
  name: string
  image: string
} & (
  | { kind: 'muscle' | 'equipment'; related?: () => RelatedExercises }
  | { kind: 'exercise'; exercise: ExerciseDetails }
)

const EXIT_MS = 120
let lastClosedAt = -Infinity

function element<K extends keyof HTMLElementTagNameMap>(tag: K, className: string, text?: string) {
  const node = document.createElement(tag)
  node.className = className
  if (text) node.textContent = text
  return node
}

/** Line-art icons are drawn with currentColor through a mask so they read in light and dark. */
function iconView(src: string, className: string) {
  const icon = element('span', className)
  icon.style.setProperty('--icon', `url(${JSON.stringify(src)})`)
  icon.setAttribute('aria-hidden', 'true')
  return icon
}

function relatedView(related: RelatedExercises, showPercent: boolean) {
  const list = element('div', 'coach-mention-preview-related')
  for (const item of related.items) {
    const row = element('a', 'coach-mention-preview-related-row')
    row.href = appHref(`/exercises/${encodeURIComponent(item.id)}`)
    row.append(iconView(item.image, 'coach-mention-preview-related-icon'), element('span', 'coach-mention-preview-related-name', item.name))
    if (showPercent && item.percent) row.append(element('span', 'coach-mention-preview-related-value', `${Math.round(item.percent)}%`))
    list.append(row)
  }
  return list
}

/** Top muscles as thin activation bars, or plain tags when the exercise has no activation data. */
function targetsView(exercise: ExerciseDetails) {
  const muscles = [...exercise.muscleActivations]
    .filter(muscle => muscle.activationPercent > 0)
    .sort((a, b) => b.activationPercent - a.activationPercent)
  const seen = new Set<string>()
  const top = muscles.filter(({ muscleName }) => !seen.has(muscleName) && seen.add(muscleName)).slice(0, 3)
  if (top.length) {
    const list = element('div', 'coach-mention-preview-muscles')
    const max = top[0].activationPercent
    for (const muscle of top) {
      const row = element('div', 'coach-mention-preview-muscle')
      const bar = element('span', 'coach-mention-preview-bar')
      bar.style.setProperty('--fill', String(muscle.activationPercent / max))
      row.append(element('span', 'coach-mention-preview-muscle-name', muscle.muscleName), bar)
      list.append(row)
    }
    return list
  }
  const tags = [...new Set(exercise.categories)].slice(0, 3)
  return tags.length ? element('div', 'coach-mention-preview-meta', tags.join(' · ')) : null
}

export function createMentionPreview(mention: MentionPreview, view?: EditorView, pos?: number): TooltipView {
  const dom = element('div', `coach-mention-preview coach-mention-card-${mention.kind}`)
  const header = element('div', 'coach-mention-preview-header')
  let image: HTMLElement
  if (mention.kind === 'muscle') {
    const img = element('img', 'coach-mention-preview-image coach-mention-preview-thumb')
    img.src = mention.image
    img.alt = ''
    image = img
  } else {
    image = iconView(mention.image, 'coach-mention-preview-image')
  }
  const labels = element('div', 'coach-mention-preview-labels')
  const exercise = mention.kind === 'exercise' ? mention.exercise : undefined
  const related = mention.kind !== 'exercise' ? mention.related?.() : undefined
  const count = related?.total ? ` · ${related.total} exercise${related.total === 1 ? '' : 's'}` : ''
  const subtitle = exercise
    ? TYPE_LABELS[exercise.exerciseType] ?? 'Exercise'
    : (mention.kind === 'muscle' ? 'Muscle group' : 'Equipment') + count
  labels.append(
    element('div', 'coach-mention-preview-title', mention.name),
    element('div', 'coach-mention-preview-meta', subtitle),
  )
  header.append(image, labels)
  const parts: HTMLElement[] = [header]

  if (exercise) {
    const targets = targetsView(exercise)
    if (targets) parts.push(targets)
    if (exercise.description?.trim()) parts.push(element('p', 'coach-mention-preview-description', exercise.description.trim()))
    const link = element('a', 'coach-mention-preview-link', 'Open exercise')
    link.href = appHref(`/exercises/${encodeURIComponent(exercise.id)}`)
    link.append(element('span', 'coach-mention-preview-arrow', '→'))
    parts.push(link)
  } else if (related?.items.length) {
    parts.push(relatedView(related, mention.kind === 'muscle'))
  }
  dom.append(...parts)
  // Hopping straight from one chip to the next shows the new card without replaying the entrance.
  if (document.querySelector('.cm-tooltip:not(.coach-mention-leaving) .coach-mention-preview') || performance.now() - lastClosedAt < 220) {
    dom.classList.add('coach-mention-preview-instant')
  }

  // CodeMirror drops the tooltip DOM synchronously on hover-out. Put the detached
  // shell back for a moment so the card can fade out instead of vanishing.
  let shell: HTMLElement | null = null
  let host: ParentNode | null = null
  return {
    dom,
    mount() {
      shell = dom.closest<HTMLElement>('.cm-tooltip')
      host = shell?.parentNode ?? null
    },
    positioned() {
      // Grow out of the chip: put the transform origin over the hovered mention.
      // CodeMirror forbids its own layout reads here, so measure the chip element directly.
      if (!view || pos == null) return
      const { node } = view.domAtPos(pos + 1)
      const chip = (node instanceof Element ? node : node.parentElement)?.closest('.coach-mention-badge')?.getBoundingClientRect()
      const card = dom.getBoundingClientRect()
      if (!chip || !card.width) return
      const x = Math.min(Math.max(chip.left + 12 - card.left, 16), card.width - 16)
      dom.style.setProperty('--origin-x', `${Math.round(x)}px`)
    },
    destroy() {
      lastClosedAt = performance.now()
      if (!shell || !host || shell.isConnected || !(host as Node).isConnected) return
      if (matchMedia('(prefers-reduced-motion: reduce)').matches) return
      const leaving = shell
      leaving.classList.add('coach-mention-leaving')
      leaving.setAttribute('aria-hidden', 'true')
      host.appendChild(leaving)
      setTimeout(() => leaving.remove(), EXIT_MS)
    },
  }
}
