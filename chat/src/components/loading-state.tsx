import * as React from "react"

/* Chevron wavefront across a 3×3 grid: each cell's delay grows with its
 * distance from the left edge, bent at the middle row. */
const DELAYS = Array.from({ length: 9 }, (_, i) => {
  const r = Math.floor(i / 3)
  const c = i % 3
  return (c + Math.abs(r - 1)) * 90
})
const CYCLE_MS = 650

export function LoaderGrid() {
  return (
    <span
      aria-hidden
      className="grid shrink-0 grid-cols-[repeat(3,4px)] gap-[1.5px]"
    >
      {DELAYS.map((delay, i) => (
        <span
          key={i}
          className="size-[4px] rounded-[1px] bg-foreground"
          style={{
            opacity: 0.15,
            animation: `pixel-on ${CYCLE_MS}ms ease-in-out ${delay}ms infinite`,
          }}
        />
      ))}
    </span>
  )
}

function useElapsed(start: number) {
  const [now, setNow] = React.useState(() => Date.now())
  React.useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), 100)
    return () => clearInterval(t)
  }, [])
  const total = Math.max(0, now - start) / 1000
  if (total < 60) return `${total.toFixed(1)}s`
  return `${Math.floor(total / 60)}m ${(total % 60).toFixed(1)}s`
}

/** Pixel-grid loader with a shimmering label and a live elapsed timer. */
export function LoadingState({
  label,
  since,
}: {
  label: string
  /** When the work started (ms since epoch), so the timer survives remounts. */
  since: number
}) {
  const elapsed = useElapsed(since)
  return (
    <div role="status" className="flex h-6 w-fit items-center gap-2.5">
      <LoaderGrid />
      <span
        key={label}
        className="bg-clip-text text-[13px] font-medium text-transparent"
        style={{
          backgroundImage:
            "linear-gradient(90deg, var(--muted-foreground) 35%, var(--foreground) 50%, var(--muted-foreground) 65%)",
          backgroundSize: "200% 100%",
          animation:
            "shimmer-text 1.4s linear infinite, fade-in 250ms ease-out both",
        }}
      >
        {label}
      </span>
      <span className="font-mono text-xs text-muted-foreground tabular-nums">
        {elapsed}
      </span>
    </div>
  )
}
