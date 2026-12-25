import * as React from "react"
import { TextMorph } from "torph/react"

/*
 * Shared pieces for the fitness insight cards: the card shell, big number and
 * change line, sliding pill tabs, a minimal line chart, the hover tooltip and
 * the smooth line geometry. Charts draw in real pixels (measured width) so dots stay
 * round and strokes stay crisp at any size.
 */

export const EASE = "cubic-bezier(0.16, 1, 0.3, 1)"
export const SPRING = "cubic-bezier(0.34, 1.56, 0.64, 1)"

/**
 * Text that morphs letter by letter (numbers roll by place value) when it
 * changes, via Torph. Use for any chart text that changes in place.
 */
export function Morph({
  children,
  className,
  style,
  duration = 420,
}: {
  children: string | number
  className?: string
  style?: React.CSSProperties
  duration?: number
}) {
  return (
    <TextMorph
      as="span"
      className={className}
      style={style}
      duration={duration}
      ease="cubic-bezier(0.19, 1, 0.22, 1)"
      respectReducedMotion
    >
      {children}
    </TextMorph>
  )
}

export function InsightCard({
  children,
  label,
}: {
  children: React.ReactNode
  label: string
}) {
  return (
    <section
      aria-label={label}
      className="w-full max-w-md overflow-hidden rounded-2xl bg-card px-3.5 pt-3 pb-3.5 text-card-foreground shadow-[0_1px_2px_rgb(0_0_0/0.04)] dark:shadow-none"
      style={{
        animation: `card-in 520ms ${SPRING} both`,
        transformOrigin: "top left",
      }}
    >
      {children}
    </section>
  )
}

/** Small icon + title line at the top of a card, with an optional chip. */
export function CardTitle({
  icon,
  title,
  chip,
  align = "center",
  chipOverlay = false,
}: {
  icon: React.ReactNode
  title: React.ReactNode
  chip?: React.ReactNode
  align?: "center" | "start"
  chipOverlay?: boolean
}) {
  const renderedChip = typeof chip === "string" ? <Chip>{chip}</Chip> : chip
  return (
    <div
      className={`flex min-h-6 justify-between gap-2 ${align === "start" ? "items-start" : "items-center"} ${chipOverlay ? "relative" : ""}`}
    >
      <span
        className={`flex min-w-0 items-center gap-1.5 text-xs font-medium text-muted-foreground ${chipOverlay ? "pr-12" : ""}`}
      >
        {icon}
        <span className="truncate">{title}</span>
      </span>
      {chipOverlay ? (
        <span className="absolute top-0 right-0">{renderedChip}</span>
      ) : (
        renderedChip
      )}
    </div>
  )
}

export function Chip({ children }: { children: React.ReactNode }) {
  return (
    <span className="shrink-0 rounded-full bg-muted px-2 py-0.5 text-[10.5px] font-medium text-muted-foreground tabular-nums">
      {children}
    </span>
  )
}

/** Big number that re-animates whenever its key changes. */
export function HeroValue({
  value,
  unit,
  animKey,
}: {
  value: React.ReactNode
  unit?: React.ReactNode
  animKey: React.Key
}) {
  return (
    <span
      key={animKey}
      className="text-[26px] leading-none font-semibold tracking-[-0.02em] tabular-nums"
      style={{ animation: `fade-up 240ms ${EASE} both` }}
    >
      {value}
      {unit && (
        <span className="ml-1 text-sm font-medium tracking-normal text-muted-foreground">
          {unit}
        </span>
      )}
    </span>
  )
}

/** Up/down change, green when it went the good way. */
export function Delta({
  value,
  format,
  suffix,
}: {
  value: number
  format: (v: number) => string
  suffix?: string
}) {
  if (!Number.isFinite(value) || value === 0) return null
  const up = value > 0
  return (
    <span
      className="inline-flex items-center gap-0.5 rounded-full px-1.5 py-0.5 text-[11px] font-medium tabular-nums"
      style={{
        color: up ? "var(--viz-good)" : "var(--fitness-coral)",
        background: `color-mix(in oklab, ${up ? "var(--viz-good)" : "var(--fitness-coral)"} 12%, transparent)`,
      }}
    >
      <svg
        width="9"
        height="9"
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        strokeWidth="3"
        strokeLinecap="round"
        strokeLinejoin="round"
        aria-hidden
        style={{ rotate: up ? "0deg" : "180deg" }}
      >
        <path d="M12 19V5M5 12l7-7 7 7" />
      </svg>
      {format(Math.abs(value))}
      {suffix && <span className="font-normal opacity-80">&nbsp;{suffix}</span>}
    </span>
  )
}

/** A chart with a quiet caption row and optional controls above it. */
export function Stage({
  caption,
  controls,
  children,
}: {
  caption?: React.ReactNode
  controls?: React.ReactNode
  children: React.ReactNode
}) {
  return (
    <div className="mt-3">
      {(caption || controls) && (
        <div className="flex min-h-7 items-center justify-between gap-2">
          {caption && (
            <span className="min-w-0 truncate text-[11px] text-muted-foreground tabular-nums">
              {typeof caption === "string" ? <Morph>{caption}</Morph> : caption}
            </span>
          )}
          {controls}
        </div>
      )}
      {children}
    </div>
  )
}

/** Animates its container to match content whose height changes between views. */
export function AnimatedHeight({
  animationKey,
  children,
}: {
  animationKey: React.Key
  children: React.ReactNode
}) {
  const contentRef = React.useRef<HTMLDivElement>(null)
  const [height, setHeight] = React.useState<number | null>(null)

  React.useLayoutEffect(() => {
    const content = contentRef.current
    if (!content) return
    const measure = () => setHeight(content.getBoundingClientRect().height)
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(content)
    return () => observer.disconnect()
  }, [animationKey])

  return (
    <div
      className="animated-height overflow-hidden"
      style={{
        height: height === null ? "auto" : height,
      }}
    >
      <div ref={contentRef}>{children}</div>
    </div>
  )
}

export function Segmented<T extends string>({
  value,
  options,
  onChange,
  label,
}: {
  value: T
  options: { value: T; label: string }[]
  onChange: (value: T) => void
  label: string
}) {
  const index = Math.max(
    0,
    options.findIndex((o) => o.value === value)
  )
  return (
    <span
      role="radiogroup"
      aria-label={label}
      className="relative grid shrink-0 rounded-full bg-muted p-0.5"
      style={{
        gridTemplateColumns: `repeat(${options.length}, minmax(0, 1fr))`,
      }}
    >
      <span
        aria-hidden
        className="absolute inset-y-0.5 left-0.5 rounded-full bg-card shadow-[0_1px_2px_rgb(0_0_0/0.1)] ring-1 ring-foreground/8"
        style={{
          width: `calc((100% - 4px) / ${options.length})`,
          transform: `translateX(${index * 100}%)`,
          transition: `transform 320ms ${EASE}`,
        }}
      />
      {options.map((option) => {
        const on = option.value === value
        return (
          <button
            key={option.value}
            type="button"
            role="radio"
            aria-checked={on}
            onClick={() => onChange(option.value)}
            className={`relative min-w-9 rounded-full px-2 py-0.5 text-[10.5px] font-medium transition-[color,scale] duration-200 active:scale-[0.96] ${
              on
                ? "text-foreground"
                : "text-muted-foreground hover:text-foreground"
            }`}
          >
            {option.label}
          </button>
        )
      })}
    </span>
  )
}

/** Small label-over-value stat for the footer row of a card. */
export function Stat({
  label,
  value,
}: {
  label: string
  value: React.ReactNode
}) {
  return (
    <div className="min-w-0 flex-1">
      <div className="truncate text-[10.5px] text-muted-foreground">
        {label}
      </div>
      <div className="truncate text-[13px] font-semibold tabular-nums">
        {typeof value === "string" || typeof value === "number" ? (
          <Morph>{value}</Morph>
        ) : (
          value
        )}
      </div>
    </div>
  )
}

/** Footer row of stats, separated from the chart by a hairline. */
export function StatRow({ children }: { children: React.ReactNode }) {
  return (
    <div className="mt-3 flex gap-3 border-t border-border/60 pt-2.5">
      {children}
    </div>
  )
}

/**
 * Big figure in the style of a balance readout: the whole part at full
 * weight, decimals and unit quieter.
 */
export function BigNumber({
  value,
  decimals = 0,
  unit,
  unitClassName,
  sizeClassName = "text-[34px]",
}: {
  value: number
  decimals?: number
  unit?: string
  unitClassName?: string
  sizeClassName?: string
  /** Older props, no longer needed: Torph animates every change. */
  mode?: string
  animKey?: React.Key
}) {
  const fixed = Math.abs(value).toFixed(decimals)
  const [intPart, fracPart = ""] = fixed.split(".")
  const whole = Number(intPart) * Math.sign(value || 1)
  const sep = (1.5).toLocaleString().charAt(1)
  return (
    <span
      className={`inline-flex items-baseline leading-none font-semibold tracking-[-0.03em] tabular-nums ${sizeClassName}`}
    >
      <Morph>{whole}</Morph>
      {decimals > 0 && (
        <Morph className="text-muted-foreground/70">{`${sep}${fracPart}`}</Morph>
      )}
      {unit && (
        <Morph
          className={
            unitClassName ??
            "ml-1.5 text-[15px] font-medium tracking-normal text-muted-foreground"
          }
        >
          {unit}
        </Morph>
      )}
    </span>
  )
}

/** Change line under a big number: green up, red down, with a time label. */
export function Change({
  value,
  base,
  format,
  label,
  invert = false,
  inline = false,
}: {
  value: number
  /** Starting value, to show the change as a percent too. */
  base?: number
  format: (v: number) => string
  label: React.ReactNode
  /** When down is the good direction. */
  invert?: boolean
  /** Removes the usual top gap when aligned beside a headline metric. */
  inline?: boolean
}) {
  const good = invert ? value < 0 : value > 0
  const color =
    value === 0
      ? "var(--muted-foreground)"
      : good
        ? "var(--viz-good)"
        : "var(--fitness-coral)"
  const pct =
    base && Number.isFinite(base) && base !== 0
      ? ` (${value > 0 ? "+" : value < 0 ? "−" : ""}${Math.abs((value / base) * 100).toFixed(1)}%)`
      : ""
  return (
    <div
      className={`${inline ? "mt-0" : "mt-1.5"} flex min-h-4 items-baseline gap-1.5 text-[12px] tabular-nums`}
    >
      <Morph
        className="font-medium"
        style={{ color, transition: "color 200ms" }}
      >
        {`${value > 0 ? "+" : value < 0 ? "−" : ""}${format(Math.abs(value))}${pct}`}
      </Morph>
      {typeof label === "string" ? (
        <Morph className="truncate text-muted-foreground">{label}</Morph>
      ) : (
        <span className="truncate text-muted-foreground">{label}</span>
      )}
    </div>
  )
}

export type LinePoint = { x: number; y: number }

/**
 * Minimal line chart: one smooth line per series, no fill or grid, an end
 * dot, and a scrub guide with a dot riding the curve. Reports the scrubbed
 * point index (snapped to real data) through onActive.
 */
export function LineChart({
  series,
  height = 132,
  active,
  onActive,
  label,
  markers,
}: {
  series: { color: string; points: LinePoint[] }[]
  height?: number
  active: number | null
  onActive: (index: number | null) => void
  label: string
  /** Extra hollow dots on the first series, by point index. */
  markers?: Set<number>
}) {
  const [ref, width] = useWidth<HTMLDivElement>()
  const gradientId = React.useId()
  const pad = { top: 10, bottom: 10, x: 6 }
  const all = series.flatMap((s) => s.points)
  const n = series[0]?.points.length ?? 0
  const xMin = Math.min(...all.map((p) => p.x))
  const xMax = Math.max(...all.map((p) => p.x))
  const yMin = Math.min(...all.map((p) => p.y))
  const yMax = Math.max(...all.map((p) => p.y))
  const ySpan = yMax - yMin || Math.abs(yMax) || 1
  const lo = yMin - ySpan * 0.12
  const hi = yMax + ySpan * 0.12
  const sx = (x: number) =>
    n <= 1 || xMax === xMin
      ? width / 2
      : pad.x + ((x - xMin) / (xMax - xMin)) * (width - pad.x * 2)
  const sy = (y: number) =>
    pad.top + (1 - (y - lo) / (hi - lo)) * (height - pad.top - pad.bottom)
  const xs = (series[0]?.points ?? []).map((p) => sx(p.x))
  const screen = series.map((s) =>
    s.points.map((p) => ({ x: sx(p.x), y: sy(p.y) }))
  )
  const dataKey = series
    .map((s) => s.points.map((p) => `${p.x}:${p.y}`).join(","))
    .join("|")
  const morph = useLineMorph(screen, dataKey, width, height)
  const resting = morph === null

  return (
    <div
      ref={ref}
      role="img"
      aria-label={label}
      className="relative mt-1 touch-none select-none"
      style={{ height }}
      onPointerMove={(e) => onActive(nearestIndex(e, xs))}
      onPointerDown={(e) => onActive(nearestIndex(e, xs))}
      onPointerLeave={() => onActive(null)}
      onPointerCancel={() => onActive(null)}
    >
      {width > 0 && n > 0 && (
        <svg
          width={width}
          height={height}
          className="absolute inset-0 block overflow-visible"
        >
          <defs>
            {series.map((s, si) => (
              <linearGradient
                key={si}
                id={`${gradientId}-${si}`}
                gradientUnits="userSpaceOnUse"
                x1={0}
                x2={0}
                y1={sy(yMax)}
                y2={sy(yMin) + (yMin === yMax ? 1 : 0)}
              >
                <stop offset="0%" stopColor={s.color} />
                <stop
                  offset="100%"
                  stopColor={`color-mix(in oklab, ${s.color} 48%, var(--card))`}
                />
              </linearGradient>
            ))}
          </defs>
          {active !== null && resting && (
            <line
              x1={xs[active]}
              x2={xs[active]}
              y1={0}
              y2={height}
              stroke="currentColor"
              strokeDasharray="2 3"
              className="text-muted-foreground/50"
            />
          )}
          {series.map((s, si) => {
            const pts = screen[si]
            const drawn = morph?.[si]
            const last = drawn ? drawn[drawn.length - 1] : pts[pts.length - 1]
            const dim = active !== null
            return (
              <g key={si}>
                <path
                  d={smoothPath(drawn ?? pts)}
                  fill="none"
                  stroke={`url(#${gradientId}-${si})`}
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
                {si === 0 &&
                  markers &&
                  resting &&
                  pts.map((p, i) =>
                    markers.has(i) && i !== pts.length - 1 ? (
                      <circle
                        key={`${dataKey}-${i}`}
                        cx={p.x}
                        cy={p.y}
                        r={2.75}
                        fill="var(--card)"
                        stroke={s.color}
                        strokeWidth={1.5}
                        style={{
                          transformBox: "fill-box",
                          transformOrigin: "center",
                          animation: `dot-in 320ms ${EASE} ${(p.x / width) * 300}ms both`,
                        }}
                      />
                    ) : null
                  )}
                {/* Resting end dot with a soft halo; it rides the line while it morphs. */}
                <circle
                  cx={last.x}
                  cy={last.y}
                  r={7}
                  fill={s.color}
                  opacity={dim || !resting ? 0 : 0.16}
                  style={{ transition: "opacity 200ms" }}
                />
                <circle
                  cx={last.x}
                  cy={last.y}
                  r={3.5}
                  fill={s.color}
                  opacity={dim ? 0.35 : 1}
                  style={{ transition: "opacity 160ms" }}
                />
                {active !== null && resting && pts[active] && (
                  <circle
                    cx={pts[active].x}
                    cy={pts[active].y}
                    r={4.5}
                    fill={s.color}
                    stroke="var(--card)"
                    strokeWidth={2}
                    style={{ transition: `cx 140ms ${EASE}, cy 140ms ${EASE}` }}
                  />
                )}
              </g>
            )
          })}
        </svg>
      )}
    </div>
  )
}

/** Floating tooltip pinned above a chart at an x position (0–1). */
export function ChartTooltip({
  x,
  title,
  rows,
}: {
  x: number
  title: React.ReactNode
  rows: { color?: string; label?: React.ReactNode; value: React.ReactNode }[]
}) {
  return (
    <div
      className="pointer-events-none absolute top-1.5 z-10 -translate-x-1/2 rounded-lg bg-popover px-2 py-1 text-[11px] whitespace-nowrap text-popover-foreground shadow-[0_4px_14px_rgb(0_0_0/0.14)] ring-1 ring-foreground/10"
      style={{
        left: `${Math.min(Math.max(x * 100, 18), 82)}%`,
        animation: `fade-in 120ms ease-out both`,
      }}
    >
      <div className="text-[10px] text-muted-foreground">{title}</div>
      {rows.map((row, i) => (
        <div
          key={i}
          className="flex items-center gap-1.5 font-medium tabular-nums"
        >
          {row.color && (
            <span
              className="size-1.5 rounded-full"
              style={{ background: row.color }}
            />
          )}
          {row.label && (
            <span className="font-normal text-muted-foreground">
              {row.label}
            </span>
          )}
          {row.value}
        </div>
      ))}
    </div>
  )
}

/** Tracks an element's width so charts can draw in real pixels. */
export function useWidth<T extends HTMLElement>() {
  // A callback ref, so a remounted element is measured again.
  const [el, setEl] = React.useState<T | null>(null)
  const [width, setWidth] = React.useState(0)
  React.useLayoutEffect(() => {
    if (!el) return
    // The observer also reports the starting size.
    const observer = new ResizeObserver(([entry]) =>
      setWidth(entry.contentRect.width)
    )
    observer.observe(el)
    return () => observer.disconnect()
  }, [el])
  return [setEl, width] as const
}

export type Pt = { x: number; y: number }

/**
 * Smooth path through points using monotone cubic interpolation: curves like
 * Catmull-Rom but never overshoots, so the line can't invent a peak or dip
 * that isn't in the data.
 */
function monotoneTangents(pts: Pt[]) {
  const n = pts.length
  const dx: number[] = []
  const slope: number[] = []
  for (let i = 0; i < n - 1; i++) {
    dx.push(pts[i + 1].x - pts[i].x || 1e-6)
    slope.push((pts[i + 1].y - pts[i].y) / dx[i])
  }
  const tangent: number[] = [slope[0]]
  for (let i = 1; i < n - 1; i++) {
    if (slope[i - 1] * slope[i] <= 0) tangent.push(0)
    else {
      const w1 = 2 * dx[i] + dx[i - 1]
      const w2 = dx[i] + 2 * dx[i - 1]
      tangent.push((w1 + w2) / (w1 / slope[i - 1] + w2 / slope[i]))
    }
  }
  tangent.push(slope[n - 2])
  return { dx, tangent }
}

export function smoothPath(pts: Pt[]) {
  const n = pts.length
  if (n === 0) return ""
  if (n === 1) return `M${pts[0].x},${pts[0].y}`
  if (n === 2) return `M${pts[0].x},${pts[0].y}L${pts[1].x},${pts[1].y}`
  const { dx, tangent } = monotoneTangents(pts)
  let d = `M${pts[0].x},${pts[0].y}`
  for (let i = 0; i < n - 1; i++) {
    const h = dx[i] / 3
    d += `C${pts[i].x + h},${pts[i].y + tangent[i] * h} ${pts[i + 1].x - h},${pts[i + 1].y - tangent[i + 1] * h} ${pts[i + 1].x},${pts[i + 1].y}`
  }
  return d
}

/**
 * The same smooth curve as smoothPath, sampled at `count` evenly spaced x
 * positions. Two curves sampled this way can be blended point by point,
 * which is how a line morphs into a new shape.
 */
function sampleSmooth(pts: Pt[], count: number): Pt[] {
  const n = pts.length
  if (n === 0) return []
  if (n === 1) return Array.from({ length: count }, () => ({ ...pts[0] }))
  const { dx, tangent } =
    n === 2
      ? {
          dx: [pts[1].x - pts[0].x || 1e-6],
          tangent: Array(2).fill(
            (pts[1].y - pts[0].y) / (pts[1].x - pts[0].x || 1e-6)
          ),
        }
      : monotoneTangents(pts)
  const x0 = pts[0].x
  const x1 = pts[n - 1].x
  const out: Pt[] = []
  let seg = 0
  for (let k = 0; k < count; k++) {
    const x = x0 + ((x1 - x0) * k) / (count - 1)
    while (seg < n - 2 && x > pts[seg + 1].x) seg++
    const h = dx[seg]
    const t = Math.min(1, Math.max(0, (x - pts[seg].x) / h))
    const t2 = t * t
    const t3 = t2 * t
    const y =
      (2 * t3 - 3 * t2 + 1) * pts[seg].y +
      (t3 - 2 * t2 + t) * h * tangent[seg] +
      (-2 * t3 + 3 * t2) * pts[seg + 1].y +
      (t3 - t2) * h * tangent[seg + 1]
    out.push({ x, y })
  }
  return out
}

// Dense samples preserve tight peaks while keeping the interpolated path curved.
const MORPH_POINTS = 192
const MORPH_MS = 250
const easeOut = (t: number) => 1 - Math.pow(1 - t, 4)

type Shape = { knots: Pt[][]; dense: Pt[][] }

function blend(from: Pt[][], to: Pt[][], e: number) {
  return to.map((line, si) =>
    line.map((p, i) => ({
      x: from[si][i].x + (p.x - from[si][i].x) * e,
      y: from[si][i].y + (p.y - from[si][i].y) * e,
    }))
  )
}

const sameShape = (a: Pt[][], b: Pt[][]) =>
  a.length === b.length && a.every((line, i) => line.length === b[i].length)

/**
 * Opens a newly mounted insight from a flat line, then morphs metric/range
 * changes from the currently visible curve. Every frame is drawn with the
 * same smooth curve as the resting chart, so the line never looks angular
 * mid-move or "pops" round at the end: when the old and new lines have the
 * same points (a metric switch, the opening) the data points themselves
 * glide and the curve is rebuilt through them; otherwise (a new range) both
 * curves are finely sampled and blended. Returns null at rest; reduced
 * motion displays the final curve immediately.
 */
function useLineMorph(
  target: Pt[][],
  dataKey: string,
  width: number,
  height: number
) {
  const [frame, setFrame] = React.useState<Pt[][] | null>(null)
  const shown = React.useRef<Shape | null>(null)
  const lastKey = React.useRef(dataKey)
  React.useLayoutEffect(() => {
    if (width <= 0) return
    const to: Shape = {
      knots: target,
      dense: target.map((pts) => sampleSmooth(pts, MORPH_POINTS)),
    }
    const previous = shown.current
    const changed = lastKey.current !== dataKey
    lastKey.current = dataKey
    shown.current = to
    const motion = window.matchMedia("(prefers-reduced-motion: reduce)")
    if (motion.matches || (previous && !changed)) {
      setFrame(null)
      return
    }
    // An insight enters as a flat line at its latest value, then opens into
    // its curve. Metric/range changes continue from the currently visible shape.
    const flat = (lines: Pt[][]) =>
      lines.map((line) => line.map((p) => ({ x: p.x, y: line.at(-1)!.y })))
    const from: Shape = previous ?? {
      knots: flat(to.knots),
      dense: flat(to.dense),
    }
    const byKnots = sameShape(from.knots, to.knots)
    const fromDense = to.dense.map((line, si) =>
      from.dense[si]?.length === line.length ? from.dense[si] : flat([line])[0]
    )
    let raf = 0
    const finish = () => {
      cancelAnimationFrame(raf)
      shown.current = to
      setFrame(null)
    }
    const onMotionChange = () => {
      if (motion.matches) finish()
    }
    motion.addEventListener("change", onMotionChange)
    const start = performance.now()
    const tick = (now: number) => {
      const t = Math.min(1, (now - start) / MORPH_MS)
      const e = easeOut(t)
      // Mid-blend there are no exact data points; [] makes an interrupting
      // switch continue from the sampled curve instead.
      const knots = byKnots ? blend(from.knots, to.knots, e) : []
      const dense = blend(fromDense, to.dense, e)
      shown.current = t < 1 ? { knots, dense } : to
      setFrame(t < 1 ? (byKnots ? knots : dense) : null)
      if (t < 1) raf = requestAnimationFrame(tick)
    }
    shown.current = { knots: byKnots ? from.knots : [], dense: fromDense }
    setFrame(byKnots ? from.knots : fromDense)
    raf = requestAnimationFrame(tick)
    return () => {
      cancelAnimationFrame(raf)
      motion.removeEventListener("change", onMotionChange)
    }
    // The target is fully described by dataKey and the chart dimensions.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dataKey, width, height])
  return frame
}

/** Index of the point nearest the pointer, along x. */
export function nearestIndex(event: React.PointerEvent<Element>, xs: number[]) {
  const rect = event.currentTarget.getBoundingClientRect()
  const x = event.clientX - rect.left
  let best = 0
  for (let i = 1; i < xs.length; i++) {
    if (Math.abs(xs[i] - x) < Math.abs(xs[best] - x)) best = i
  }
  return best
}

export function formatLb(value: number) {
  if (value >= 10000) return `${(value / 1000).toFixed(1)}k`
  return Math.round(value).toLocaleString()
}

export function shortDate(date: string | Date, withYear = false) {
  return new Date(date).toLocaleDateString(undefined, {
    month: "short",
    day: "numeric",
    ...(withYear ? { year: "numeric" } : {}),
  })
}

/*
 * Muscle groups keep the same color everywhere (color follows the group, not
 * its rank). Groups outside the main six share the neutral "Other" color.
 */
export const GROUP_COLORS: Record<string, string> = {
  "Upper Legs": "var(--viz-1)",
  Back: "var(--viz-2)",
  Chest: "var(--viz-3)",
  Shoulders: "var(--viz-4)",
  Biceps: "var(--viz-5)",
  Triceps: "var(--viz-6)",
}
export const OTHER_COLOR =
  "color-mix(in oklab, var(--muted-foreground) 55%, var(--card))"

export function groupColor(name: string) {
  return GROUP_COLORS[name] ?? OTHER_COLOR
}

export function relativeDay(date: string | number | Date) {
  const start = (d: Date) => {
    const c = new Date(d)
    c.setHours(0, 0, 0, 0)
    return c.getTime()
  }
  const days = Math.round(
    (start(new Date()) - start(new Date(date))) / 86400000
  )
  if (days <= 0) return "Today"
  if (days === 1) return "Yesterday"
  if (days < 7)
    return new Date(date).toLocaleDateString(undefined, { weekday: "long" })
  return shortDate(new Date(date))
}

/**
 * Lays out a reply's chart cards. One card shows as is; several sit in a
 * horizontal row that scrolls and snaps card by card, with the next card
 * peeking in and a small "1 of 3" pager with arrows above.
 */
export function ChartRow({ children }: { children: React.ReactNode[] }) {
  const cards = children.filter(Boolean)
  const scroller = React.useRef<HTMLDivElement>(null)
  const [index, setIndex] = React.useState(0)
  // Scroll position in cards (1.5 = halfway between the second and third).
  const [pos, setPos] = React.useState(0)
  const [bleed, setBleed] = React.useState({ left: 0, right: 0, end: 0 })
  const many = cards.length > 1

  // Let the row run edge to edge across the chat area (the nearest scrolling
  // ancestor) instead of being cropped by the text column; the first card
  // still lines up with the text.
  React.useLayoutEffect(() => {
    const row = scroller.current
    const wrapper = row?.parentElement
    if (!row || !wrapper || !many) return
    let bound = wrapper.parentElement
    while (bound && getComputedStyle(bound).overflowX === "visible") {
      bound = bound.parentElement
    }
    if (!bound) return
    const area = bound
    const measure = () => {
      const a = area.getBoundingClientRect()
      const w = wrapper.getBoundingClientRect()
      const left = Math.max(0, Math.round(w.left - a.left))
      const right = Math.max(0, Math.round(a.left + area.clientWidth - w.right))
      const first = row.firstElementChild as HTMLElement | null
      // Leave enough trailing space for the final card to reach the text edge.
      const end =
        right + Math.max(0, wrapper.clientWidth - (first?.offsetWidth ?? 0))
      setBleed((b) =>
        b.left === left && b.right === right && b.end === end
          ? b
          : { left, right, end }
      )
    }
    const observer = new ResizeObserver(measure)
    observer.observe(area)
    observer.observe(wrapper)
    return () => observer.disconnect()
  }, [many])

  if (cards.length === 0) return null

  const step = () => {
    const el = scroller.current
    const first = el?.firstElementChild as HTMLElement | null
    return first ? first.offsetWidth + 12 : 1
  }
  const go = (next: number) => {
    const el = scroller.current
    if (!el) return
    const clamped = Math.max(0, Math.min(cards.length - 1, next))
    el.scrollTo({ left: clamped * step(), behavior: "smooth" })
  }

  return (
    <div className="chart-row w-full max-w-full min-w-0">
      {many && (
        <div className="mb-1.5 flex items-center justify-between">
          <span className="text-[11px] text-muted-foreground tabular-nums">
            <Morph>{`${index + 1} of ${cards.length} charts`}</Morph>
          </span>
          <span className="flex items-center gap-0.5">
            <span className="mr-1.5 flex items-center gap-1" aria-hidden>
              {cards.map((_, i) => (
                <span
                  key={i}
                  className="h-1.5 rounded-full bg-foreground transition-[width,opacity] duration-300"
                  style={{
                    width: i === index ? 14 : 6,
                    opacity: i === index ? 0.6 : 0.18,
                    transitionTimingFunction: EASE,
                  }}
                />
              ))}
            </span>
            {[-1, 1].map((dir) => (
              <button
                key={dir}
                type="button"
                aria-label={dir < 0 ? "Previous chart" : "Next chart"}
                disabled={dir < 0 ? index === 0 : index === cards.length - 1}
                onClick={() => go(index + dir)}
                className="flex size-6 items-center justify-center rounded-md text-muted-foreground transition-[background-color,color,opacity,scale] duration-150 hover:bg-muted hover:text-foreground active:scale-[0.94] disabled:opacity-35 disabled:hover:bg-transparent"
              >
                <svg
                  width="13"
                  height="13"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2.4"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  aria-hidden
                >
                  <path d={dir < 0 ? "M15 18l-6-6 6-6" : "M9 6l6 6-6 6"} />
                </svg>
              </button>
            ))}
          </span>
        </div>
      )}
      <div
        ref={scroller}
        style={
          many
            ? {
                marginLeft: -bleed.left,
                marginRight: -bleed.right,
                paddingLeft: bleed.left,
                paddingRight: bleed.end,
                scrollPaddingLeft: bleed.left,
              }
            : undefined
        }
        onScroll={(e) => {
          const p = e.currentTarget.scrollLeft / step()
          setPos(p)
          const i = Math.round(p)
          if (i !== index) setIndex(Math.max(0, Math.min(cards.length - 1, i)))
        }}
        className="flex snap-x snap-mandatory [scrollbar-width:none] items-start gap-3 overflow-x-auto overscroll-x-contain pb-1 [&::-webkit-scrollbar]:hidden"
      >
        {/* Same structure for one card or many, so a card never remounts
            (and replays its entrance) when a second chart streams in. */}
        {cards.map((card, i) => (
          <div
            key={React.isValidElement(card) && card.key != null ? card.key : i}
            className={`shrink-0 snap-start ${many ? "w-[min(28rem,82vw)] [&>section]:max-w-none" : "w-full"}`}
            // Cards scrolled past fade out as they slide left of the text
            // column, so the one in focus stands out.
            style={
              many && i < pos
                ? { opacity: 1 - Math.min(1, pos - i) * 0.7 }
                : undefined
            }
          >
            {card}
          </div>
        ))}
      </div>
    </div>
  )
}

/**
 * Groups a reply's chart cards by kind: cards of the same kind (say three
 * lift progress charts) share one swipeable row, while cards of different
 * kinds stack vertically, each in the order it first appeared.
 */
export function ChartGroups({
  items,
  order = [],
}: {
  items: { kind: string; node: React.ReactElement }[]
  order?: string[]
}) {
  const groups: { kind: string; nodes: React.ReactElement[] }[] = []
  for (const item of items) {
    const group = groups.find((g) => g.kind === item.kind)
    if (group) group.nodes.push(item.node)
    else groups.push({ kind: item.kind, nodes: [item.node] })
  }
  // Items arrive in separate data arrays; use stream order rather than type
  // order so a later lift chart cannot jump above an earlier training chart.
  const rank = (kind: string) => {
    const index = order.indexOf(kind)
    return index < 0 ? Infinity : index
  }
  groups.sort((a, b) => rank(a.kind) - rank(b.kind))
  // Every group renders through ChartRow, even with one card, so a card
  // doesn't remount when a second one of its kind streams in.
  return (
    <>
      {groups.map((g) => (
        <ChartRow key={g.kind}>{g.nodes}</ChartRow>
      ))}
    </>
  )
}
