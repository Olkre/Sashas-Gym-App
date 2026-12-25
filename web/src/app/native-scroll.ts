/**
 * Scrolling that behaves like iOS on any device:
 * - a mouse can grab the page (or any scrolling section) and fling it, with momentum;
 * - thin overlay indicators fade in while something scrolls and fade out after.
 */

const DRAG_THRESHOLD = 5
/** UIScrollView.DecelerationRate.normal, per millisecond. */
const DECELERATION = 0.998
const excluded = 'input, textarea, select, [contenteditable]:not([contenteditable="false"]), [role="slider"], canvas, video, .value-ruler, .session-set-drag-handle, [data-set-drag-handle], [data-no-drag-scroll], [data-glass-host], .ios-chart, .assistant-panel-resizer'
const ordinaryCursors = new Set(['auto', 'default', 'pointer'])

type Axis = 'x' | 'y'

function pageScroller() {
  return document.scrollingElement ?? document.documentElement
}

function canScroll(element: Element, axis: Axis) {
  if (element === pageScroller()) {
    return axis === 'y' ? element.scrollHeight > window.innerHeight + 1 : element.scrollWidth > window.innerWidth + 1
  }
  const style = getComputedStyle(element)
  const overflow = axis === 'y' ? style.overflowY : style.overflowX
  if (overflow !== 'auto' && overflow !== 'scroll') return false
  return axis === 'y' ? element.scrollHeight > element.clientHeight + 1 : element.scrollWidth > element.clientWidth + 1
}

function scrollerFor(target: Element, axis: Axis): Element | null {
  for (let element: Element | null = target; element && element !== document.body && element !== document.documentElement; element = element.parentElement) {
    if (canScroll(element, axis)) return element
    // A modal sheet never hands the drag to the page behind it.
    if (element instanceof HTMLDialogElement && element.open) return null
  }
  const page = pageScroller()
  return canScroll(page, axis) ? page : null
}

function scrollBy(element: Element, axis: Axis, delta: number) {
  if (axis === 'y') element.scrollTop += delta
  else element.scrollLeft += delta
}

function installDragScroll() {
  let candidate: { id: number; x: number; y: number; target: Element } | null = null
  let drag: { scroller: Element; axis: Axis; last: number; samples: { t: number; p: number }[] } | null = null
  let glide = 0

  const stopGlide = () => {
    if (glide) cancelAnimationFrame(glide)
    glide = 0
    document.documentElement.classList.remove('is-drag-scrolling')
  }

  const fling = (scroller: Element, axis: Axis, velocity: number) => {
    let last = performance.now()
    const step = (now: number) => {
      const dt = Math.min(now - last, 40)
      last = now
      velocity *= Math.pow(DECELERATION, dt)
      const before = axis === 'y' ? scroller.scrollTop : scroller.scrollLeft
      scrollBy(scroller, axis, velocity * dt)
      const after = axis === 'y' ? scroller.scrollTop : scroller.scrollLeft
      if (Math.abs(velocity) < 0.02 || before === after) { stopGlide(); return }
      glide = requestAnimationFrame(step)
    }
    glide = requestAnimationFrame(step)
  }

  window.addEventListener('pointerdown', (event) => {
    stopGlide()
    if (event.pointerType !== 'mouse' || event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return
    const target = event.target as Element | null
    if (!target?.closest || target.closest(excluded)) return
    // Things with their own drag (carousels, resizers, rulers) show a special cursor.
    if (!ordinaryCursors.has(getComputedStyle(target).cursor)) return
    candidate = { id: event.pointerId, x: event.clientX, y: event.clientY, target }
  }, { capture: true })

  window.addEventListener('pointermove', (event) => {
    if (!candidate || event.pointerId !== candidate.id) return
    if (!drag) {
      const dx = event.clientX - candidate.x
      const dy = event.clientY - candidate.y
      if (Math.hypot(dx, dy) < DRAG_THRESHOLD) return
      const axis: Axis = Math.abs(dy) >= Math.abs(dx) ? 'y' : 'x'
      const scroller = scrollerFor(candidate.target, axis)
      if (!scroller) { candidate = null; return }
      drag = { scroller, axis, last: axis === 'y' ? candidate.y : candidate.x, samples: [] }
      document.documentElement.classList.add('is-drag-scrolling')
      window.getSelection()?.removeAllRanges()
    }
    event.preventDefault()
    const position = drag.axis === 'y' ? event.clientY : event.clientX
    scrollBy(drag.scroller, drag.axis, drag.last - position)
    drag.last = position
    const now = performance.now()
    drag.samples.push({ t: now, p: position })
    while (drag.samples.length > 2 && now - drag.samples[0].t > 80) drag.samples.shift()
  }, { capture: true, passive: false })

  const end = (event: PointerEvent) => {
    if (!candidate || event.pointerId !== candidate.id) return
    candidate = null
    const finished = drag
    drag = null
    if (!finished) return
    // The press became a scroll, so it must not also click what it started on.
    const swallow = (click: MouseEvent) => { click.preventDefault(); click.stopPropagation() }
    window.addEventListener('click', swallow, { capture: true, once: true })
    setTimeout(() => window.removeEventListener('click', swallow, { capture: true }), 0)
    const { samples } = finished
    const first = samples[0]
    const last = samples[samples.length - 1]
    const recent = first && last && performance.now() - last.t < 60 && last.t > first.t
    const velocity = recent ? -(last.p - first.p) / (last.t - first.t) : 0
    if (event.type === 'pointerup' && Math.abs(velocity) > 0.1) fling(finished.scroller, finished.axis, velocity)
    else stopGlide()
  }
  window.addEventListener('pointerup', end, { capture: true })
  window.addEventListener('pointercancel', end, { capture: true })
  window.addEventListener('wheel', stopGlide, { passive: true })
  // Links and images would otherwise start a native drag-and-drop.
  window.addEventListener('dragstart', (event) => { if (candidate) event.preventDefault() }, { capture: true })
}

type Indicators = { x?: HTMLElement; y?: HTMLElement; top: number; left: number; hide?: ReturnType<typeof setTimeout>; remove?: ReturnType<typeof setTimeout> }

function installScrollIndicators() {
  const live = new Map<Element, Indicators>()
  const pending = new Set<Element>()
  let frame = 0
  // A new screen resetting its scroll position isn't the user scrolling.
  let quietUntil = 0
  const quiet = () => { quietUntil = performance.now() + 250 }
  window.addEventListener('sgym:navigate', quiet)
  window.addEventListener('popstate', quiet)

  const indicator = (scroller: Element) => {
    const element = document.createElement('div')
    element.className = 'ios-scroll-indicator'
    element.setAttribute('aria-hidden', 'true')
    // Inside a modal sheet the indicator must live in the sheet's top layer.
    const host = scroller === pageScroller() ? document.body : scroller.closest('dialog[open]') ?? document.body
    host.appendChild(element)
    return element
  }

  const place = (element: HTMLElement, x: number, y: number, width: number, height: number) => {
    // A transformed ancestor (a sheet mid-animation) moves the fixed origin, so measure it.
    element.style.transform = 'none'
    element.style.width = `${width}px`
    element.style.height = `${height}px`
    const origin = element.getBoundingClientRect()
    element.style.transform = `translate(${x - origin.left}px, ${y - origin.top}px)`
  }

  const update = (scroller: Element) => {
    const isPage = scroller === pageScroller()
    const rect = isPage ? new DOMRect(0, 0, window.innerWidth, window.innerHeight) : scroller.getBoundingClientRect()
    const state = live.get(scroller) ?? { top: Number.NaN, left: Number.NaN }
    live.set(scroller, state)
    const clientHeight = isPage ? window.innerHeight : scroller.clientHeight
    const clientWidth = isPage ? window.innerWidth : scroller.clientWidth
    const inset = 3
    const thickness = 3

    if (scroller.scrollTop !== state.top && canScroll(scroller, 'y')) {
      const top = rect.top + inset
      const track = rect.height - inset * 2
      const max = scroller.scrollHeight - clientHeight
      const length = Math.max(36, track * clientHeight / scroller.scrollHeight)
      const progress = Math.min(1, Math.max(0, scroller.scrollTop / max))
      state.y ??= indicator(scroller)
      place(state.y, rect.right - inset - thickness, top + (track - length) * progress, thickness, length)
      state.y.classList.add('is-visible')
    }
    // iOS hides the indicator on these two strips (HistoryChartView, CoachSuggestionStrip).
    if (scroller.scrollLeft !== state.left && canScroll(scroller, 'x') && !scroller.matches('.ios-chart-scroll, .coach-empty-prompts > div')) {
      const track = rect.width - inset * 2
      const max = scroller.scrollWidth - clientWidth
      const length = Math.max(36, track * clientWidth / scroller.scrollWidth)
      const progress = Math.min(1, Math.max(0, scroller.scrollLeft / max))
      state.x ??= indicator(scroller)
      place(state.x, rect.left + inset + (track - length) * progress, rect.bottom - inset - thickness, length, thickness)
      state.x.classList.add('is-visible')
    }
    state.top = scroller.scrollTop
    state.left = scroller.scrollLeft

    clearTimeout(state.hide)
    clearTimeout(state.remove)
    state.hide = setTimeout(() => {
      state.x?.classList.remove('is-visible')
      state.y?.classList.remove('is-visible')
    }, 120)
    state.remove = setTimeout(() => {
      state.x?.remove()
      state.y?.remove()
      live.delete(scroller)
    }, 1500)
  }

  document.addEventListener('scroll', (event) => {
    const target = event.target
    const scroller = target === document || target === document.documentElement || target === document.body ? pageScroller() : target as Element
    if (!(scroller instanceof Element) || performance.now() < quietUntil) return
    // A scroller seen for the first time shows every axis it can move along.
    if (!live.has(scroller)) live.set(scroller, { top: Number.NaN, left: Number.NaN })
    pending.add(scroller)
    frame ||= requestAnimationFrame(() => {
      frame = 0
      pending.forEach(update)
      pending.clear()
    })
  }, { capture: true, passive: true })
}

let installed = false
export function installNativeScrolling() {
  if (installed) return
  installed = true
  installDragScroll()
  installScrollIndicators()
}
