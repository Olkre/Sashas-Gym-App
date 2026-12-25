import { useLayoutEffect, useRef, type ReactNode } from 'react'

export function ExercisePager({ children, previous, next, close, fullScreen }: {
  children: ReactNode
  previous?: () => void
  next?: () => void
  close: () => void
  fullScreen: boolean
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const swipeStart = useRef<{ x: number; y: number; canDismiss: boolean } | null>(null)

  useLayoutEffect(() => {
    const element = dialog.current
    if (!element) return
    element.showModal()
    // Start on the heading rather than the first button, so no focus ring shows on open.
    element.querySelector<HTMLElement>('[data-autofocus]')?.focus()
    return () => element.close()
  }, [])

  return <dialog ref={dialog} className={`session-sheet${fullScreen ? ' exercise-pager' : ''}`} aria-labelledby="session-sheet-title"
    onCancel={event => { event.preventDefault(); close() }}
    onClick={event => { if (event.target !== event.currentTarget) return
      const bounds = event.currentTarget.getBoundingClientRect()
      if (event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < bounds.top || event.clientY > bounds.bottom) close() }}
    onKeyDown={event => {
      if ((event.target as Element).closest('input, textarea, select, [contenteditable], [role="slider"]')) return
      const move = event.key === 'ArrowLeft' ? previous : event.key === 'ArrowRight' ? next : undefined
      if (move) { event.preventDefault(); move() }
    }}
    onTouchStart={event => {
      const target = event.target as Element
      const excluded = target.closest('button, a, input, textarea, select, summary, [contenteditable], [role="slider"], .session-history, .ios-chart, [data-set-drag-handle]')
      const touch = event.touches[0]
      swipeStart.current = event.touches.length === 1 && !excluded ? {
        x: touch.clientX,
        y: touch.clientY,
        canDismiss: fullScreen && event.currentTarget.scrollTop === 0 && Boolean(target.closest('.session-sheet-header, .session-sheet-title')),
      } : null
    }}
    onTouchCancel={() => { swipeStart.current = null }}
    onTouchEnd={event => {
      const start = swipeStart.current
      swipeStart.current = null
      if (!start || event.touches.length !== 0) return
      const touch = event.changedTouches[0]
      const dx = touch.clientX - start.x
      const dy = touch.clientY - start.y
      if (start.canDismiss && dy > 60 && dy > 1.5 * Math.abs(dx)) { close(); return }
      if (Math.abs(dx) < 48 || Math.abs(dx) < 1.5 * Math.abs(dy)) return
      if (dx < 0) next?.()
      else previous?.()
    }}>
    {fullScreen && <div className="session-sheet-status-tint" aria-hidden="true" />}
    {children}
  </dialog>
}
