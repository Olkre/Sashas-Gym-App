import { AppIcon } from '../../components/icons/AppIcon'
import { useRef, useState, type PointerEvent, type ReactNode } from 'react'

type SetDrag = { id: number; key: string; startY: number; offset: number; target: string }

export function SetRowReordering({ keys, onMove, renderRow }: {
  keys: string[]
  onMove: (from: string, to: string) => void
  renderRow: (key: string, index: number, handle?: ReactNode) => ReactNode
}) {
  const list = useRef<HTMLDivElement>(null)
  const gesture = useRef<SetDrag | null>(null)
  const [drag, setDrag] = useState<SetDrag | null>(null)

  function move(event: PointerEvent) {
    const current = gesture.current
    if (!current || current.id !== event.pointerId) return
    const offset = event.clientY - current.startY
    const rows = Array.from(list.current?.children ?? []) as HTMLElement[]
    const from = keys.indexOf(current.key)
    let target = from
    for (const [index, row] of rows.entries()) {
      if (index === from) continue
      const bounds = row.getBoundingClientRect()
      const middle = (bounds.top + bounds.bottom) / 2
      if (index > from && event.clientY >= middle) target = index
      if (index < from && event.clientY <= middle) { target = index; break }
    }
    gesture.current = { ...current, offset, target: keys[target] ?? current.key }
    if (Math.abs(offset) >= 5 || drag) setDrag(gesture.current)
  }

  function end(event: PointerEvent, commit: boolean) {
    const current = gesture.current
    if (!current || current.id !== event.pointerId) return
    gesture.current = null
    setDrag(null)
    if (commit && Math.abs(current.offset) >= 5 && current.key !== current.target) {
      onMove(current.key, current.target)
    }
  }

  return <div className="session-set-rows" ref={list}>
    {keys.map((key, index) => <div key={key} className="session-sortable-set"
      data-dragging={drag?.key === key || undefined}
      data-drop-target={drag?.target === key && drag.key !== key || undefined}
      style={drag?.key === key ? { transform: `translateY(${drag.offset}px)` } : undefined}>
      {renderRow(key, index, keys.length > 1 ? <span className="session-set-drag-handle" data-set-drag-handle aria-hidden="true"
        onPointerDown={event => {
          if (!event.isPrimary || event.button !== 0 || gesture.current) return
          event.currentTarget.setPointerCapture(event.pointerId)
          gesture.current = { id: event.pointerId, key, startY: event.clientY, offset: 0, target: key }
        }}
        onPointerMove={move}
        onPointerUp={event => end(event, true)}
        onPointerCancel={event => end(event, false)}
        onLostPointerCapture={event => end(event, false)}><AppIcon name="grip" size={16} /></span> : undefined)}
    </div>)}
  </div>
}
