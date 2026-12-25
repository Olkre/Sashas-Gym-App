import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from 'react'
import { History, Trophy } from 'lucide-react'

/**
 * A horizontal scrub ruler, modelled on the iOS FitnessValueRuler: the value sits
 * under a fixed center pointer, the ticks slide past it. Drag (with momentum),
 * trackpad swipe, tap a tick, or use the arrow keys.
 */
export type ValueRulerProps = {
  value: number
  onChange: (value: number) => void
  min: number
  max: number
  /** Pixels per unit. */
  spacing: number
  /** Ticks every 5 units are long and labelled. */
  labelEvery?: number
  label: string
  unit: string
  /** Values from the last workout, drawn with a clock marker. */
  previous?: number[]
  /** Best value so far, drawn with a trophy. */
  best?: number
  /** Taps near a multiple of 5 select it (weights). */
  preferMajor?: boolean
}

type Drag = { id: number; startX: number; startPos: number; moved: boolean; samples: { t: number; x: number }[] }
type LabelBox = { tick: number; x: number; left: number; right: number; kind: 'selected' | 'best' | 'previous' | 'plain' }

const TICK_BOTTOM = 52
const RULER_HEIGHT = 68

function clamp(value: number, min: number, max: number) {
  return Math.min(max, Math.max(min, value))
}

function format(value: number) {
  return Number.isInteger(value) ? String(value) : value.toFixed(1).replace(/\.0$/, '')
}

export function ValueRuler({ value, onChange, min, max, spacing, labelEvery = 5, label, unit, previous = [], best, preferMajor = false }: ValueRulerProps) {
  const root = useRef<HTMLDivElement>(null)
  const [width, setWidth] = useState(320)
  const [pos, setPos] = useState(() => clamp(value, min, max))
  const posRef = useRef(pos)
  const committed = useRef(value)
  const frame = useRef<number | null>(null)
  const drag = useRef<Drag | null>(null)
  const wheelTimer = useRef<number | null>(null)
  const onChangeRef = useRef(onChange)
  useLayoutEffect(() => { onChangeRef.current = onChange })

  const stop = () => {
    if (frame.current != null) cancelAnimationFrame(frame.current)
    frame.current = null
  }

  const place = (next: number, emit: boolean) => {
    const p = clamp(next, min, max)
    posRef.current = p
    setPos(p)
    if (!emit) return
    const snapped = Math.round(p)
    if (snapped !== committed.current) {
      committed.current = snapped
      onChangeRef.current(snapped)
    }
  }

  const animateTo = (target: number, emit: boolean, duration = 260) => {
    stop()
    const from = posRef.current
    const to = clamp(target, min, max)
    if (Math.abs(from - to) < 0.001 || matchMedia('(prefers-reduced-motion: reduce)').matches) { place(to, emit); return }
    const start = performance.now()
    const step = (now: number) => {
      const t = Math.min(1, (now - start) / duration)
      const eased = 1 - Math.pow(1 - t, 3)
      place(from + (to - from) * eased, emit)
      frame.current = t < 1 ? requestAnimationFrame(step) : null
    }
    frame.current = requestAnimationFrame(step)
  }

  const snap = () => animateTo(Math.round(posRef.current), true, 160)

  // Pick up changes made elsewhere (typed value, presets, a copied set).
  useEffect(() => {
    if (value === committed.current) return
    committed.current = value
    if (!drag.current) animateTo(value, false)
  })

  useLayoutEffect(() => {
    const element = root.current
    if (!element) return
    const observer = new ResizeObserver(([entry]) => setWidth(entry.contentRect.width))
    observer.observe(element)
    return () => observer.disconnect()
  }, [])

  // Horizontal trackpad swipes scrub the ruler; vertical ones still scroll the sheet.
  useEffect(() => {
    const element = root.current
    if (!element) return
    const onWheel = (event: WheelEvent) => {
      if (Math.abs(event.deltaX) <= Math.abs(event.deltaY)) return
      event.preventDefault()
      stop()
      place(posRef.current + event.deltaX / spacing, true)
      if (wheelTimer.current) window.clearTimeout(wheelTimer.current)
      wheelTimer.current = window.setTimeout(snap, 140)
    }
    element.addEventListener('wheel', onWheel, { passive: false })
    return () => element.removeEventListener('wheel', onWheel)
  })

  useEffect(() => () => {
    if (frame.current != null) cancelAnimationFrame(frame.current)
    if (wheelTimer.current) window.clearTimeout(wheelTimer.current)
  }, [])

  const center = width / 2
  // A typed value between ticks (102.5 lb) gets its own marker at the pointer.
  const between = !Number.isInteger(value) && Math.abs(pos - value) < 0.01
  const selected = between ? value : Math.round(pos)
  const xFor = (tick: number) => center + (tick - pos) * spacing

  // Labels: the selected value, history markers, then plain labels where they fit.
  const half = Math.ceil(center / spacing) + 2
  const first = Math.max(Math.ceil(min), Math.floor(pos) - half)
  const last = Math.min(Math.floor(max), Math.ceil(pos) + half)
  const prior = new Set(previous.filter((item) => item >= first && item <= last))
  const labelWidth = (tick: number, icon: boolean) => format(tick).length * 7.4 + (icon ? 15 : 0)
  const candidates: LabelBox[] = []
  const push = (tick: number, kind: LabelBox['kind']) => {
    if (tick < first - 1 || tick > last + 1 || candidates.some((item) => item.tick === tick)) return
    const icon = kind === 'best' || kind === 'previous' || (kind === 'selected' && (tick === best || prior.has(tick)))
    const x = xFor(tick)
    const w = labelWidth(tick, icon)
    candidates.push({ tick, x, left: x - w / 2, right: x + w / 2, kind })
  }
  push(selected, 'selected')
  if (best != null) push(best, 'best')
  for (const tick of prior) push(tick, 'previous')
  for (let tick = Math.ceil(first / labelEvery) * labelEvery; tick <= last; tick += labelEvery) push(tick, 'plain')
  const labels: LabelBox[] = []
  for (const candidate of candidates) {
    if (labels.some((item) => candidate.left < item.right + 5 && candidate.right > item.left - 5)) continue
    labels.push(candidate)
  }

  const ticks: number[] = []
  for (let tick = first; tick <= last; tick += 1) ticks.push(tick)

  const valueAt = (clientX: number) => {
    const rect = root.current!.getBoundingClientRect()
    return posRef.current + (clientX - rect.left - center) / spacing
  }

  const onPointerDown = (event: PointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return
    stop()
    event.currentTarget.setPointerCapture(event.pointerId)
    drag.current = { id: event.pointerId, startX: event.clientX, startPos: posRef.current, moved: false, samples: [{ t: event.timeStamp, x: event.clientX }] }
  }

  const onPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    const current = drag.current
    if (!current || current.id !== event.pointerId) return
    const dx = event.clientX - current.startX
    if (!current.moved && Math.abs(dx) < 4) return
    current.moved = true
    current.samples.push({ t: event.timeStamp, x: event.clientX })
    if (current.samples.length > 6) current.samples.shift()
    place(current.startPos - dx / spacing, true)
  }

  const onPointerUp = (event: PointerEvent<HTMLDivElement>) => {
    const current = drag.current
    if (!current || current.id !== event.pointerId) return
    drag.current = null
    if (!current.moved) {
      // A tap selects the tick (or history label) under the finger.
      const raw = valueAt(event.clientX)
      const tapX = event.clientX - root.current!.getBoundingClientRect().left
      const hit = labels.find((item) => item.kind !== 'plain' && item.kind !== 'selected' && tapX >= item.left - 4 && tapX <= item.right + 4 && event.clientY - root.current!.getBoundingClientRect().top < 24)
      let target = hit ? hit.tick : Math.round(raw)
      if (!hit && preferMajor && Math.abs(target - Math.round(target / 5) * 5) <= 1) target = Math.round(target / 5) * 5
      target = clamp(target, min, max)
      committed.current = target
      onChangeRef.current(target)
      animateTo(target, false)
      return
    }
    // Momentum: carry the release velocity and let it decay, then snap to a tick.
    const samples = current.samples.filter((sample) => event.timeStamp - sample.t < 90)
    const span = samples.length > 1 ? samples[samples.length - 1].t - samples[0].t : 0
    let velocity = span > 0 ? -(samples[samples.length - 1].x - samples[0].x) / span / spacing : 0
    if (Math.abs(velocity) < 0.01 || matchMedia('(prefers-reduced-motion: reduce)').matches) { snap(); return }
    let previousTime = event.timeStamp
    const glide = (now: number) => {
      const dt = now - previousTime
      previousTime = now
      velocity *= Math.pow(0.994, dt)
      const next = posRef.current + velocity * dt
      const hitEdge = next <= min || next >= max
      place(next, true)
      if (hitEdge || Math.abs(velocity) < 0.004) { frame.current = null; snap(); return }
      frame.current = requestAnimationFrame(glide)
    }
    frame.current = requestAnimationFrame(glide)
  }

  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    const jump = event.shiftKey || event.key === 'PageUp' || event.key === 'PageDown' ? labelEvery : 1
    let next: number | null = null
    if (event.key === 'ArrowRight' || event.key === 'ArrowUp' || event.key === 'PageUp') next = Math.round(committed.current) + jump
    if (event.key === 'ArrowLeft' || event.key === 'ArrowDown' || event.key === 'PageDown') next = Math.round(committed.current) - jump
    if (event.key === 'Home') next = min
    if (event.key === 'End') next = max
    if (next == null) return
    event.preventDefault()
    next = clamp(next, min, max)
    committed.current = next
    onChangeRef.current(next)
    animateTo(next, false, 140)
  }

  return <div
    ref={root}
    className="value-ruler"
    role="slider"
    tabIndex={0}
    aria-label={label}
    aria-valuemin={min}
    aria-valuemax={max}
    aria-valuenow={value}
    aria-valuetext={`${format(value)} ${unit}`}
    onPointerDown={onPointerDown}
    onPointerMove={onPointerMove}
    onPointerUp={onPointerUp}
    onPointerCancel={onPointerUp}
    onKeyDown={onKeyDown}
  >
    <svg width={width} height={RULER_HEIGHT} aria-hidden="true">
      {ticks.map((tick) => {
        const major = tick % labelEvery === 0
        const isSelected = tick === selected
        const height = isSelected ? 30 : major ? 22 : 13
        const x = xFor(tick)
        return <line key={tick} x1={x} x2={x} y1={TICK_BOTTOM - height} y2={TICK_BOTTOM} className={isSelected ? 'is-selected' : tick < selected ? 'is-before' : 'is-after'} />
      })}
      {between && <line x1={center} x2={center} y1={TICK_BOTTOM - 30} y2={TICK_BOTTOM} className="is-selected" />}
      <path d={`M${center - 5} ${RULER_HEIGHT - 4} L${center} ${TICK_BOTTOM + 4} L${center + 5} ${RULER_HEIGHT - 4} Z`} className="value-ruler-pointer" />
    </svg>
    {labels.map((item) => {
      const isBest = item.tick === best
      const isPrevious = prior.has(item.tick)
      return <span key={item.tick} className={`value-ruler-label ${item.kind === 'selected' ? 'is-selected' : ''} ${isBest || isPrevious ? 'is-marked' : ''} ${item.tick < selected ? 'is-before' : ''}`} style={{ left: item.x }}>
        {isBest ? <Trophy size={11} strokeWidth={2.5} /> : isPrevious ? <History size={11} strokeWidth={2.5} /> : null}
        {format(item.tick)}
      </span>
    })}
  </div>
}
