import { useLayoutEffect, useRef, type ReactNode } from "react"

import { cn } from "@/lib/utils"

/**
 * A list whose hover highlight glides from row to row under the pointer.
 * Rows are any descendants matching `rowSelector`. The highlight fades in
 * where the pointer enters, slides while it moves, and fades out on leave.
 */
export function GlideMenu({
  children,
  className,
  highlightClassName,
  rowSelector = "[data-row]",
  selectionSelector,
}: {
  children: ReactNode
  className?: string
  highlightClassName?: string
  rowSelector?: string
  /** Keep the highlight on the selected row, and move it on press instead of hover. */
  selectionSelector?: string
}) {
  const rootRef = useRef<HTMLDivElement>(null)
  const highlightRef = useRef<HTMLDivElement>(null)
  const shown = useRef(false)

  useLayoutEffect(() => {
    if (!selectionSelector || !rootRef.current) return
    const root = rootRef.current
    const selected = root.querySelector(selectionSelector)
    moveTo(selected)
    const observer = new ResizeObserver(() => moveTo(root.querySelector(selectionSelector)))
    observer.observe(root)
    if (selected) observer.observe(selected)
    return () => observer.disconnect()
  })

  function moveTo(row: Element | null) {
    const root = rootRef.current
    const highlight = highlightRef.current
    if (!root || !highlight) return
    if (!row) {
      hide()
      return
    }
    const a = root.getBoundingClientRect()
    const b = row.getBoundingClientRect()
    const style = highlight.style
    // First appearance: jump into place, then only fade in.
    style.transitionProperty = shown.current
      ? "opacity, transform, width, height"
      : "opacity"
    style.transform = `translate(${b.left - a.left}px, ${b.top - a.top}px)`
    style.width = `${b.width}px`
    style.height = `${b.height}px`
    style.opacity = "1"
    shown.current = true
    root.dataset.gliding = "true"
  }

  function hide() {
    const highlight = highlightRef.current
    if (highlight) {
      highlight.style.transitionProperty = "opacity"
      highlight.style.opacity = "0"
    }
    shown.current = false
    if (rootRef.current) delete rootRef.current.dataset.gliding
  }

  function rowFrom(target: EventTarget | null) {
    const row = (target as Element | null)?.closest?.(rowSelector)
    return row && rootRef.current?.contains(row) ? row : null
  }

  return (
    <div
      ref={rootRef}
      className={cn("group/glide relative", className)}
      data-selection-glide={selectionSelector ? "true" : undefined}
      onPointerDown={(e) => {
        if (selectionSelector && e.button === 0) moveTo(rowFrom(e.target))
      }}
      onPointerMove={(e) => {
        if (selectionSelector) return
        if (e.pointerType === "touch") return
        // Between rows (gaps, group labels) the highlight stays put.
        const row = rowFrom(e.target)
        if (row) moveTo(row)
      }}
      onPointerLeave={selectionSelector ? undefined : hide}
      onFocus={(e) => {
        if (e.target.matches(":focus-visible")) moveTo(rowFrom(e.target))
      }}
      onBlur={(e) => {
        if (selectionSelector) return
        if (!rootRef.current?.contains(e.relatedTarget as Node | null)) hide()
      }}
    >
      <div
        ref={highlightRef}
        aria-hidden
        className={cn(
          "pointer-events-none absolute top-0 left-0 opacity-0 duration-200 ease-[cubic-bezier(0.16,1,0.3,1)] motion-reduce:transition-none",
          highlightClassName
        )}
      />
      {children}
    </div>
  )
}
