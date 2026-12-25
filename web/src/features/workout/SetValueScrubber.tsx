import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import {
  SetValueScrub,
  scrubDisplay,
  scrubLaneLabel,
  scrubMaximum,
  scrubMinimum,
  scrubSteps,
  scrubTapeLabel,
  type ScrubKind,
} from './SetValueScrub'

const HOLD_MILLIS = 300
const HOLD_SLOP_PX = 8
const REVEAL_STEPS = 8
const EDGE_ZONE_PX = 44
const EDGE_RATE = 6.0

type OverlaySnapshot = {
  container: HTMLElement
  revealed: boolean
  position: number
  value: number
  step: number
  kind: ScrubKind
  overshoot: number
  anchorX: number
  anchorY: number
  fingerY: number
  hasMultipleLanes: boolean
}

function ScrubBubbleOverlay({ state }: { state: OverlaySnapshot }) {
  if (!state.revealed) return null

  const { value: displayVal, unit } = scrubDisplay(state.value, state.kind)
  const min = scrubMinimum(state.kind)
  const max = scrubMaximum(state.kind)
  const step = state.step
  const pxPerStep = 24
  const tapeWidth = 256
  const centerX = tapeWidth / 2

  const minIdx = Math.ceil(min / step)
  const maxIdx = Math.floor(max / step)
  const centerIdx = Math.round(state.position / step)
  const halfVisible = Math.ceil(centerX / pxPerStep) + 2
  const firstIdx = Math.max(minIdx, centerIdx - halfVisible)
  const lastIdx = Math.min(maxIdx, centerIdx + halfVisible)

  const ticks: { idx: number; val: number; x: number; major: boolean }[] = []
  for (let idx = firstIdx; idx <= lastIdx; idx += 1) {
    const val = Math.round(idx * step * 1000) / 1000
    const x = centerX + ((val - state.position) / step) * pxPerStep
    ticks.push({ idx, val, x, major: idx % 5 === 0 })
  }

  const stretch = Math.tanh(state.overshoot / 120) * 14
  const bubbleLeft = Math.max(12, Math.min(window.innerWidth - tapeWidth - 12, state.anchorX - tapeWidth / 2 + stretch))
  const aboveY = state.anchorY - 128
  const bubbleTop = aboveY >= 12 ? aboveY : Math.min(window.innerHeight - 124, state.anchorY + 36)

  return createPortal(
    <>
      <div
        className="session-scrub-dimmer"
        aria-hidden="true"
      />
      <div
        className="session-scrub-bubble fixed z-50 flex w-64 flex-col items-center justify-between overflow-hidden rounded-[28px] px-3 py-2.5 select-none"
        style={{
          left: `${bubbleLeft}px`,
          top: `${bubbleTop}px`,
          height: '112px',
          pointerEvents: 'none',
        }}
        role="status"
        aria-live="polite"
      >
        <div className="flex items-baseline gap-1.5">
          <span className="session-scrub-value text-4xl font-bold tracking-tight tabular-nums">{displayVal}</span>
          <span className="text-xs font-semibold text-muted-foreground">{unit}</span>
        </div>

        <div className="relative h-11 w-full overflow-hidden">
          <div
            className="session-scrub-needle absolute bottom-0 left-1/2 h-6 w-0.5 -translate-x-1/2 rounded-full"
            aria-hidden="true"
          />
          {ticks.map((tick) => (
            <div
              key={tick.idx}
              className="absolute bottom-0 flex flex-col items-center"
              style={{ left: `${tick.x}px`, transform: 'translateX(-50%)' }}
            >
              {tick.major && (
                <span className="mb-1 text-[10px] font-medium tabular-nums text-muted-foreground">
                  {scrubTapeLabel(tick.val, state.kind)}
                </span>
              )}
              <span
                className={
                  tick.major
                    ? 'h-4 w-0.5 rounded-full bg-foreground/70'
                    : 'h-2.5 w-px rounded-full bg-muted-foreground/45'
                }
              />
            </div>
          ))}
        </div>
      </div>

      {state.hasMultipleLanes && (
        <div
          className="session-scrub-lane fixed z-50 rounded-full px-2.5 py-1 text-xs font-semibold tabular-nums select-none"
          style={{
            left: `${Math.max(12, state.anchorX - 110)}px`,
            top: `${Math.min(window.innerHeight - 36, Math.max(12, state.fingerY - 14))}px`,
            pointerEvents: 'none',
          }}
        >
          {scrubLaneLabel(state.step, state.kind)}
        </div>
      )}
    </>,
    state.container,
  )
}

/**
 * iOS `SetValueScrubber` / Android `ScrubbableValue`:
 * Drag horizontally (or hold 300 ms and drag) on any wrapped value pill/input to scrub it.
 * Moving vertically selects finer/coarser step lanes (2.5 / 5 / 10 / 25 / 45 lb).
 * Plain clicks and taps still pass through untouched.
 */
export function ScrubbableValue({
  kind,
  value,
  enabled = true,
  onChange,
  onEnd,
  children,
}: {
  kind: ScrubKind
  value: number
  enabled?: boolean
  onChange: (next: number) => void
  onEnd?: () => void
  children: ReactNode
}) {
  const [overlay, setOverlay] = useState<OverlaySnapshot | null>(null)
  const suppressNextClick = useRef(false)
  const host = useRef<HTMLSpanElement>(null)
  const enabledRef = useRef(enabled)
  useEffect(() => {
    enabledRef.current = enabled
  }, [enabled])

  // iOS starts its own long-press lift (a snapshot of the pill on a white
  // platter) at the same moment the scrub begins. Cancelling the touch keeps
  // only our pill and ruler on screen; taps are replayed in finish().
  useEffect(() => {
    const el = host.current
    if (!el) return
    const onTouchStart = (event: TouchEvent) => {
      if (!enabledRef.current || event.touches.length !== 1) return
      if ((event.target as Element | null)?.closest('input, textarea')) return
      event.preventDefault()
    }
    const onContextMenu = (event: Event) => event.preventDefault()
    el.addEventListener('touchstart', onTouchStart, { passive: false })
    el.addEventListener('contextmenu', onContextMenu)
    return () => {
      el.removeEventListener('touchstart', onTouchStart)
      el.removeEventListener('contextmenu', onContextMenu)
    }
  }, [])
  const onChangeRef = useRef(onChange)
  const onEndRef = useRef(onEnd)
  useEffect(() => {
    onChangeRef.current = onChange
    onEndRef.current = onEnd
  }, [onChange, onEnd])

  const sessionRef = useRef<{
    container: HTMLElement
    pointerId: number
    startX: number
    startY: number
    lastX: number
    lastY: number
    active: boolean
    revealed: boolean
    stepCount: number
    scrub: SetValueScrub
    holdTimer: number | null
    revealTimer: number | null
    edgeFrame: number | null
    edgeDir: -1 | 0 | 1
    edgeStart: number
    edgeLastStep: number
    suppressClick: boolean
  } | null>(null)

  const clearTimers = (s: NonNullable<typeof sessionRef.current>) => {
    if (s.holdTimer != null) {
      window.clearTimeout(s.holdTimer)
      s.holdTimer = null
    }
    if (s.revealTimer != null) {
      window.clearTimeout(s.revealTimer)
      s.revealTimer = null
    }
    if (s.edgeFrame != null) {
      cancelAnimationFrame(s.edgeFrame)
      s.edgeFrame = null
    }
  }

  useEffect(() => {
    return () => {
      if (sessionRef.current) clearTimers(sessionRef.current)
    }
  }, [])

  const syncOverlay = (s: NonNullable<typeof sessionRef.current>) => {
    setOverlay({
      container: s.container,
      revealed: s.revealed,
      position: s.scrub.position,
      value: s.scrub.value,
      step: s.scrub.step,
      kind: s.scrub.kind,
      overshoot: s.scrub.overshoot,
      anchorX: s.startX,
      anchorY: s.startY,
      fingerY: s.lastY,
      hasMultipleLanes: scrubSteps(s.scrub.kind).length > 1,
    })
  }

  const startEdgeLoop = (s: NonNullable<typeof sessionRef.current>) => {
    if (s.edgeFrame != null) return
    const tick = (now: number) => {
      if (sessionRef.current !== s || s.edgeDir === 0) {
        s.edgeFrame = null
        return
      }
      const elapsedSec = (now - s.edgeStart) / 1000
      const intervalMs = Math.max(45, 1000 / (EDGE_RATE * (1 + elapsedSec * 1.4)))
      if (now - s.edgeLastStep >= intervalMs) {
        s.edgeLastStep = now
        const change = s.scrub.repeatStep(s.edgeDir > 0)
        if (change.steps.length > 0) {
          onChangeRef.current(s.scrub.value)
        }
        syncOverlay(s)
      }
      s.edgeFrame = requestAnimationFrame(tick)
    }
    s.edgeFrame = requestAnimationFrame(tick)
  }

  const onPointerDown = (event: ReactPointerEvent<HTMLSpanElement>) => {
    if (!enabled || event.button !== 0 || !event.isPrimary) return
    const { currentTarget, pointerId } = event
    suppressNextClick.current = false
    const scrub = new SetValueScrub(kind, value)
    const s: NonNullable<typeof sessionRef.current> = {
      container: currentTarget.closest('dialog[open]') ?? document.body,
      pointerId: event.pointerId,
      startX: event.clientX,
      startY: event.clientY,
      lastX: event.clientX,
      lastY: event.clientY,
      active: false,
      revealed: false,
      stepCount: 0,
      scrub,
      holdTimer: null,
      revealTimer: null,
      edgeFrame: null,
      edgeDir: 0,
      edgeStart: 0,
      edgeLastStep: 0,
      suppressClick: false,
    }

    s.holdTimer = window.setTimeout(() => {
      if (sessionRef.current !== s || s.active) return
      s.active = true
      s.revealed = true
      s.suppressClick = true
      try {
        currentTarget.setPointerCapture(pointerId)
      } catch {
        // Ignore if element was detached.
      }
      syncOverlay(s)
    }, HOLD_MILLIS)

    sessionRef.current = s
  }

  const onPointerMove = (event: ReactPointerEvent<HTMLSpanElement>) => {
    const s = sessionRef.current
    if (!s || s.pointerId !== event.pointerId) return

    const totalDx = event.clientX - s.startX
    const totalDy = event.clientY - s.startY
    let dx = event.clientX - s.lastX
    s.lastX = event.clientX
    s.lastY = event.clientY

    if (!s.active) {
      if (Math.hypot(totalDx, totalDy) > HOLD_SLOP_PX && s.holdTimer != null) {
        window.clearTimeout(s.holdTimer)
        s.holdTimer = null
      }
      if (Math.abs(totalDx) > HOLD_SLOP_PX && Math.abs(totalDx) > Math.abs(totalDy) * 1.2) {
        dx = totalDx
        s.active = true
        s.suppressClick = true
        try {
          event.currentTarget.setPointerCapture(event.pointerId)
        } catch {
          // Ignore if capture fails.
        }
        s.revealTimer = window.setTimeout(() => {
          if (sessionRef.current === s && s.active && !s.revealed) {
            s.revealed = true
            syncOverlay(s)
          }
        }, HOLD_MILLIS)
      } else {
        return
      }
    }

    const laneChanged = s.scrub.setDepth(event.clientY - s.startY)
    const change = s.scrub.drag(dx)
    if (change.steps.length > 0) {
      s.stepCount += change.steps.length
      onChangeRef.current(s.scrub.value)
    }

    if (!s.revealed && (laneChanged || s.stepCount >= REVEAL_STEPS)) {
      s.revealed = true
    }

    const edgeDir: -1 | 0 | 1 =
      event.clientX <= EDGE_ZONE_PX ? -1 : event.clientX >= window.innerWidth - EDGE_ZONE_PX ? 1 : 0
    if (edgeDir !== s.edgeDir) {
      s.edgeDir = edgeDir
      if (edgeDir !== 0) {
        s.edgeStart = performance.now()
        s.edgeLastStep = s.edgeStart
        startEdgeLoop(s)
      }
    }

    syncOverlay(s)
  }

  const finish = (event: ReactPointerEvent<HTMLSpanElement>) => {
    const s = sessionRef.current
    if (!s || s.pointerId !== event.pointerId) return
    clearTimers(s)
    const wasActive = s.active
    sessionRef.current = null
    setOverlay(null)
    if (wasActive) onEndRef.current?.()
    else if (event.type === 'pointerup' && event.pointerType === 'touch'
      && Math.hypot(event.clientX - s.startX, event.clientY - s.startY) <= HOLD_SLOP_PX) {
      // The cancelled touch produces no click, so replay the tap.
      const target = (event.target as Element | null)?.closest<HTMLElement>('button, [role="button"], input, textarea')
      if (target && event.currentTarget.contains(target)) {
        if (target.matches('input, textarea')) target.focus()
        else target.click()
      }
    }
  }

  return (
    <>
      <span
        ref={host}
        className="session-scrub-host inline-flex touch-pan-y select-none"
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={(e) => {
          if (sessionRef.current?.suppressClick) suppressNextClick.current = true
          finish(e)
        }}
        onPointerCancel={finish}
        onLostPointerCapture={finish}
        onClickCapture={(e) => {
          if (suppressNextClick.current && e.detail > 0) {
            suppressNextClick.current = false
            e.preventDefault()
            e.stopPropagation()
          }
        }}
      >
        {children}
      </span>
      {overlay && <ScrubBubbleOverlay state={overlay} />}
    </>
  )
}
