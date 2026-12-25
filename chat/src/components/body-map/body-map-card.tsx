import * as React from "react"
import { PersonSimpleIcon } from "@phosphor-icons/react"
import {
  BigNumber,
  CardTitle,
  EASE,
  InsightCard,
  Segmented,
} from "@/components/chart-kit"
import { MALE_BACK, MALE_FRONT, type BodyView } from "./male-body-paths"
import { muscleHeatColor } from "./muscle-colors"

import type { BodyMapChart, MuscleRecovery } from "@/lib/sse"

/*
 * A front-and-back body figure for an sgym_muscle_overview result, using the
 * outlines from the Body Map repo. Each muscle is shaded by how recently it
 * was trained or by how much work it got, the same scale as the muscle
 * recovery tiles. Tap a muscle to read its numbers.
 */

/** SGym muscle names in body map region order: index + 1 is the region id. */
const REGION_NAMES = [
  "Lower Chest",
  "Upper Chest",
  "Triceps",
  "Front Delts",
  "Side Delts",
  "Biceps",
  "Lats",
  "Rear Delts",
  "Forearms",
  "Abs",
  "Obliques",
  "Hamstrings",
  "Quadriceps",
  "Glutes",
  "Traps",
  "Calves",
  "Lower Back",
]
const ALIASES: Record<string, string> = {
  quads: "quadriceps",
  "erector spinae": "lower back",
  "anterior deltoids": "front delts",
  "lateral deltoids": "side delts",
  "posterior deltoids": "rear delts",
}

function regionFor(name: string) {
  const key = name.trim().toLowerCase().replace(/[_-]+/g, " ")
  const canonical = ALIASES[key] ?? key
  const index = REGION_NAMES.findIndex((n) => n.toLowerCase() === canonical)
  return index === -1 ? null : index + 1
}

function daysSince(date: string | null) {
  if (!date) return Infinity
  const start = (d: Date) => {
    const c = new Date(d)
    c.setHours(0, 0, 0, 0)
    return c.getTime()
  }
  return Math.max(0, Math.round((start(new Date()) - start(new Date(date))) / 86400000))
}

/** Recency steps, most recent first: today, 1 day, 2–3, 4–6, 7+ days. */
const RECENCY_STEPS = [88, 64, 42, 22, 0]
const VOLUME_STEPS = [90, 66, 42, 18, 0]
function recencyStep(days: number) {
  if (days <= 0) return 0
  if (days === 1) return 1
  if (days <= 3) return 2
  if (days <= 6) return 3
  return 4
}

function regionFill(percent: number) {
  return muscleHeatColor(percent)
}

function trainedLabel(days: number) {
  if (!Number.isFinite(days)) return "not trained recently"
  if (days === 0) return "trained today"
  if (days === 1) return "trained yesterday"
  return `trained ${days} days ago`
}

type Muscle = MuscleRecovery["muscles"][number] & { days: number; region: number }

function groupByRegion(view: BodyView) {
  const map = new Map<number, string[]>()
  for (const [id, d] of view.paths) map.set(id, [...(map.get(id) ?? []), d])
  return [...map.entries()]
}
const FRONT_REGIONS = groupByRegion(MALE_FRONT)
const BACK_REGIONS = groupByRegion(MALE_BACK)

/** How one region is drawn: fill strength (0–100) and its accessible label. */
type Shade = { percent: number; label: string }

function Figure({
  view,
  regions,
  label,
  shades,
  selected,
  hovered,
  onSelect,
  onHover,
  delay,
}: {
  view: BodyView
  regions: [number, string[]][]
  label: string
  shades: Map<number, Shade>
  selected: number | null
  hovered: number | null
  onSelect: (region: number) => void
  onHover: (region: number | null) => void
  delay: number
}) {
  const focus = hovered ?? selected
  return (
    <figure className="m-0 flex min-w-0 flex-1 flex-col items-center">
      <svg
        viewBox={view.viewBox}
        className="block h-auto w-full max-w-[11rem]"
        role="group"
        aria-label={`${label} of body`}
        style={{ animation: `fade-up 420ms ${EASE} ${delay}ms backwards` }}
      >
        {regions.map(([region, paths]) => {
          const shade = shades.get(region)
          const percent = shade?.percent ?? 0
          const dim = focus !== null && focus !== region
          const interactive = shade !== undefined
          return (
            <g
              key={region}
              role={interactive ? "button" : undefined}
              tabIndex={interactive ? 0 : undefined}
              aria-pressed={interactive ? selected === region : undefined}
              aria-label={shade?.label}
              onClick={interactive ? () => onSelect(region) : undefined}
              onKeyDown={
                interactive
                  ? (e) => {
                      if (e.key === "Enter" || e.key === " ") {
                        e.preventDefault()
                        onSelect(region)
                      }
                    }
                  : undefined
              }
              onPointerEnter={interactive ? () => onHover(region) : undefined}
              onPointerLeave={interactive ? () => onHover(null) : undefined}
              className={interactive ? "cursor-pointer outline-none" : undefined}
              style={{
                fill: region === 0 ? "var(--viz-gap)" : regionFill(percent),
                opacity: dim ? 0.35 : 1,
                transition: `fill 320ms ${EASE}, opacity 160ms ease-out`,
              }}
            >
              {paths.map((d, i) => (
                <path key={i} d={d} fillRule="evenodd" clipRule="evenodd" />
              ))}
            </g>
          )
        })}
      </svg>
      <figcaption className="mt-1 text-[10.5px] text-muted-foreground">{label}</figcaption>
    </figure>
  )
}

export function BodyMapCard({ data }: { data: MuscleRecovery }) {
  const [mode, setMode] = React.useState<"recency" | "volume">("recency")
  const [selected, setSelected] = React.useState<number | null>(null)
  const [hovered, setHovered] = React.useState<number | null>(null)

  const muscles = React.useMemo(() => {
    const list: Muscle[] = []
    for (const m of data.muscles) {
      const region = regionFor(m.name)
      if (region !== null) list.push({ ...m, days: daysSince(m.lastTrainedAt), region })
    }
    return list
  }, [data])
  const byRegion = React.useMemo(
    () => new Map(muscles.map((m) => [m.region, m])),
    [muscles]
  )
  const maxSets = Math.max(1, ...muscles.map((m) => m.weightedSets))
  const fillFor = (m: Muscle) =>
    mode === "recency"
      ? RECENCY_STEPS[recencyStep(m.days)]
      : m.weightedSets > 0
        ? Math.round(18 + (m.weightedSets / maxSets) * 72)
        : 0

  // About 48 hours is the usual recovery window for a trained muscle.
  const ready = muscles.filter((m) => m.days >= 2)
  const totalSets = Math.round(muscles.reduce((sum, m) => sum + m.weightedSets, 0))
  const pick = byRegion.get(hovered ?? selected ?? -1) ?? null
  const shades = new Map(
    muscles.map((m) => [
      m.region,
      {
        percent: fillFor(m),
        label: `${m.name}: ${trainedLabel(m.days)}, ${m.weightedSets} weighted sets`,
      },
    ])
  )

  if (muscles.length < 3) return null

  const select = (region: number) => setSelected((s) => (s === region ? null : region))

  return (
    <InsightCard label="Muscle map">
      <CardTitle
        icon={<PersonSimpleIcon weight="fill" className="size-3.5" style={{ color: "var(--viz-1)" }} />}
        title="Muscle map"
        chip={
          <Segmented
            label="Shade by"
            value={mode}
            options={[
              { value: "recency", label: "Recency" },
              { value: "volume", label: "Volume" },
            ]}
            onChange={setMode}
          />
        }
      />

      <div className="mt-3 h-[3.65rem] overflow-hidden whitespace-nowrap">
        {pick ? (
          <>
            <BigNumber animKey={pick.name} value={pick.weightedSets} decimals={1} unit={`sets · ${pick.name}`} />
            <div className="mt-1.5 h-[18px] truncate text-[12px] leading-[18px] text-muted-foreground">
              {trainedLabel(pick.days)}
              {pick.exercises.length
                ? ` · ${pick.exercises.map((e) => e.name).join(", ")}`
                : ""}
            </div>
          </>
        ) : mode === "recency" ? (
          <>
            <BigNumber animKey="ready" value={ready.length} unit={`of ${muscles.length} muscles rested 2+ days`} />
            <div className="mt-1.5 h-[18px] truncate text-[12px] leading-[18px] text-muted-foreground">
              Green means trained more recently
            </div>
          </>
        ) : (
          <>
            <BigNumber animKey="sets" value={totalSets} unit={`weighted sets in ${data.days} days`} />
            <div className="mt-1.5 h-[18px] truncate text-[12px] leading-[18px] text-muted-foreground">
              Yellow to green shows increasing training volume
            </div>
          </>
        )}
      </div>

      <div className="mt-2 flex items-start justify-center gap-2 px-2">
        <Figure
          view={MALE_FRONT}
          regions={FRONT_REGIONS}
          label="Front"
          shades={shades}
          selected={selected}
          hovered={hovered}
          onSelect={select}
          onHover={setHovered}
          delay={0}
        />
        <Figure
          view={MALE_BACK}
          regions={BACK_REGIONS}
          label="Back"
          shades={shades}
          selected={selected}
          hovered={hovered}
          onSelect={select}
          onHover={setHovered}
          delay={70}
        />
      </div>

      <div className="mt-3 flex items-center justify-between border-t border-border/60 pt-2.5 text-[10.5px] text-muted-foreground">
        <span>{selected !== null ? "Tap again to see all" : `Last ${data.days} days · tap a muscle`}</span>
        <span className="flex items-center gap-1">
          {mode === "recency" ? "Today" : "More"}
          {(mode === "recency" ? RECENCY_STEPS : VOLUME_STEPS).map((p) => (
            <span key={p} className="h-2 w-3 rounded-[3px]" style={{ background: regionFill(p) }} />
          ))}
          {mode === "recency" ? "7+ days" : "None"}
        </span>
      </div>
    </InsightCard>
  )
}

/**
 * A body map from SGym's own map tools: which muscles an exercise works (by
 * activation percent) or weighted sets per muscle over a window.
 */
export function MuscleMapCard({ data }: { data: BodyMapChart }) {
  const [selected, setSelected] = React.useState<number | null>(null)
  const [hovered, setHovered] = React.useState<number | null>(null)
  const activation = data.mode === "activation"

  const muscles = React.useMemo(() => {
    const list: (BodyMapChart["muscles"][number] & { region: number })[] = []
    for (const m of data.muscles) {
      const region = regionFor(m.name)
      if (region !== null && m.value > 0) list.push({ ...m, region })
    }
    return list.sort((a, b) => b.value - a.value)
  }, [data])
  const byRegion = new Map(muscles.map((m) => [m.region, m]))
  const max = activation ? 100 : Math.max(1, ...muscles.map((m) => m.value))
  const valueText = (value: number) =>
    activation ? `${Math.round(value)}%` : `${value} sets`
  const shades = new Map(
    muscles.map((m) => [
      m.region,
      {
        percent: Math.round(18 + Math.min(1, m.value / max) * 72),
        label: `${m.name}: ${valueText(m.value)}`,
      },
    ])
  )
  const pick = byRegion.get(hovered ?? selected ?? -1) ?? null
  const primary = muscles.filter((m) => (activation ? m.value >= 60 : true)).slice(0, 3)
  const total = Math.round(muscles.reduce((sum, m) => sum + m.value, 0))
  const select = (region: number) => setSelected((s) => (s === region ? null : region))

  if (!muscles.length) return null

  return (
    <InsightCard label={data.title}>
      <CardTitle
        icon={<PersonSimpleIcon weight="fill" className="size-3.5" style={{ color: "var(--viz-1)" }} />}
        title={data.title}
        chip={activation ? "Activation" : data.days ? `Last ${data.days} days` : undefined}
      />

      <div className="mt-3 h-[3.65rem] overflow-hidden whitespace-nowrap">
        {pick ? (
          <>
            {activation ? (
              <BigNumber animKey={pick.name} value={Math.round(pick.value)} unit={`% · ${pick.name}`} />
            ) : (
              <BigNumber animKey={pick.name} value={pick.value} decimals={1} unit={`sets · ${pick.name}`} />
            )}
            <div className="mt-1.5 h-[18px] truncate text-[12px] leading-[18px] text-muted-foreground">
              {activation
                ? pick.value >= 60
                  ? "Primary mover"
                  : "Secondary muscle"
                : [
                    pick.lastTrainedAt ? trainedLabel(daysSince(pick.lastTrainedAt)) : null,
                    pick.note ? `mostly ${pick.note}` : null,
                  ]
                    .filter(Boolean)
                    .join(" · ")}
            </div>
          </>
        ) : activation ? (
          <>
            <BigNumber animKey="worked" value={muscles.length} unit={muscles.length === 1 ? "muscle worked" : "muscles worked"} />
            <div className="mt-1.5 h-[18px] truncate text-[12px] leading-[18px] text-muted-foreground">
              {primary.length ? `Mainly ${primary.map((m) => m.name).join(", ")}` : "No primary movers"}
            </div>
          </>
        ) : (
          <>
            <BigNumber animKey="sets" value={total} unit={data.days ? `weighted sets in ${data.days} days` : "weighted sets"} />
            <div className="mt-1.5 h-[18px] truncate text-[12px] leading-[18px] text-muted-foreground">
              Most work: {primary.map((m) => m.name).join(", ")}
            </div>
          </>
        )}
      </div>

      <div className="mt-2 flex items-start justify-center gap-2 px-2">
        <Figure
          view={MALE_FRONT}
          regions={FRONT_REGIONS}
          label="Front"
          shades={shades}
          selected={selected}
          hovered={hovered}
          onSelect={select}
          onHover={setHovered}
          delay={0}
        />
        <Figure
          view={MALE_BACK}
          regions={BACK_REGIONS}
          label="Back"
          shades={shades}
          selected={selected}
          hovered={hovered}
          onSelect={select}
          onHover={setHovered}
          delay={70}
        />
      </div>

      <div className="mt-3 flex items-center justify-between border-t border-border/60 pt-2.5 text-[10.5px] text-muted-foreground">
        <span>{selected !== null ? "Tap again to see all" : "Tap a muscle"}</span>
        <span className="flex items-center gap-1">
          {activation ? "100%" : "More"}
          {VOLUME_STEPS.map((p) => (
            <span key={p} className="h-2 w-3 rounded-[3px]" style={{ background: regionFill(p) }} />
          ))}
          {activation ? "Not used" : "None"}
        </span>
      </div>
    </InsightCard>
  )
}
