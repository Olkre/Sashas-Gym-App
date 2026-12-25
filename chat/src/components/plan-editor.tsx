import * as React from "react"
import {
  BackspaceIcon,
  ChevronDownIcon,
  ChevronUpIcon,
  CopyIcon,
  PlusIcon,
  SearchIcon,
} from "@/components/icons"
import { searchExercises, type ExerciseHit } from "@/lib/exercise-search"
import type { WorkoutSession } from "@/lib/sse"

/*
 * Editing for an unsaved plan card, modeled on the iOS set editor: each set
 * is a "reps @ weight" row that opens into rulers, with copy and delete on
 * the row and "Add set" at the end.
 */

export type PlanExercise = WorkoutSession["exercises"][number]
export type PlanSet = PlanExercise["sets"][number]

const ACCENT = "var(--viz-2)"
const ACCENT_TINT = "color-mix(in oklab, var(--viz-2) 14%, transparent)"
/** Agreed set-editor motion: 240 ms ease-out, no bounce. */
const MOTION = "240ms cubic-bezier(0.215, 0.61, 0.355, 1)"

type Kind = "strength" | "timed" | "cardio"

export function exerciseKind(exercise: {
  exerciseType: string | null
  sets: PlanSet[]
}): Kind {
  const type = exercise.exerciseType
  if (type === "cardio" || type === "activity") return "cardio"
  if (exercise.sets.some((s) => s.miles)) return "cardio"
  if (exercise.sets.some((s) => s.reps)) return "strength"
  if (type === "holds" || exercise.sets.some((s) => s.seconds)) return "timed"
  return "strength"
}

const blank: PlanSet = { reps: null, weightLb: null, seconds: null, miles: null }

export function defaultSets(exerciseType: string | null): PlanSet[] {
  const kind = exerciseKind({ exerciseType, sets: [] })
  if (kind === "cardio") return [{ ...blank, seconds: 20 * 60 }]
  if (kind === "timed")
    return Array.from({ length: 3 }, () => ({ ...blank, seconds: 30 }))
  return Array.from({ length: 3 }, () => ({ ...blank, reps: 10 }))
}

type Field = {
  key: string
  unit: string
  min: number
  max: number
  step: number
  /** A labeled long tick every this many ticks. */
  major: number
  get: (set: PlanSet) => number | null
  set: (set: PlanSet, value: number) => PlanSet
}

const roundTo = (value: number, step: number) =>
  Math.round(Math.round(value / step) * step * 100) / 100

const FIELDS: Record<string, Field> = {
  reps: {
    key: "reps",
    unit: "reps",
    min: 1,
    max: 50,
    step: 1,
    major: 5,
    get: (s) => s.reps,
    set: (s, v) => ({ ...s, reps: v }),
  },
  weight: {
    key: "weight",
    unit: "lb",
    min: 0,
    max: 600,
    step: 2.5,
    major: 4,
    get: (s) => s.weightLb,
    set: (s, v) => ({ ...s, weightLb: v || null }),
  },
  seconds: {
    key: "seconds",
    unit: "sec",
    min: 5,
    max: 600,
    step: 5,
    major: 6,
    get: (s) => s.seconds,
    set: (s, v) => ({ ...s, seconds: v }),
  },
  minutes: {
    key: "minutes",
    unit: "min",
    min: 1,
    max: 180,
    step: 1,
    major: 5,
    get: (s) => (s.seconds ? Math.round(s.seconds / 60) : null),
    set: (s, v) => ({ ...s, seconds: v * 60 }),
  },
  miles: {
    key: "miles",
    unit: "mi",
    min: 0,
    max: 30,
    step: 0.1,
    major: 10,
    get: (s) => s.miles,
    set: (s, v) => ({ ...s, miles: v || null }),
  },
}

const FIELDS_BY_KIND: Record<Kind, Field[]> = {
  strength: [FIELDS.reps, FIELDS.weight],
  timed: [FIELDS.seconds, FIELDS.weight],
  cardio: [FIELDS.minutes, FIELDS.miles],
}

function clock(seconds: number) {
  if (seconds < 60) return `${seconds}s`
  const m = Math.floor(seconds / 60)
  const s = seconds % 60
  return s ? `${m}:${String(s).padStart(2, "0")}` : `${m} min`
}

/** "8 @ 135 lb" with the numbers in the accent, like the iOS rows. */
function SetSummary({ set, kind }: { set: PlanSet; kind: Kind }) {
  const n = (text: React.ReactNode) => (
    <span style={{ color: ACCENT }}>{text}</span>
  )
  const quiet = (text: string) => (
    <span className="text-muted-foreground">{text}</span>
  )
  const main =
    kind === "cardio"
      ? n(set.seconds ? clock(set.seconds) : "—")
      : kind === "timed"
        ? n(set.seconds ? clock(set.seconds) : "—")
        : n(set.reps ?? "—")
  const extra =
    kind === "cardio"
      ? set.miles
        ? [quiet(" · "), n(Math.round(set.miles * 100) / 100), quiet(" mi")]
        : null
      : set.weightLb
        ? [quiet(" @ "), n(set.weightLb), quiet(" lb")]
        : kind === "strength"
          ? [quiet(" reps")]
          : null
  return (
    <span className="tabular-nums">
      {main}
      {extra?.map((part, i) => <React.Fragment key={i}>{part}</React.Fragment>)}
    </span>
  )
}

/** Opens and closes its children by height, without a bounce. */
function Reveal({
  open,
  children,
}: {
  open: boolean
  children: React.ReactNode
}) {
  return (
    <div
      className="grid grid-cols-1 motion-reduce:transition-none"
      style={{
        gridTemplateRows: open ? "1fr" : "0fr",
        opacity: open ? 1 : 0,
        transition: `grid-template-rows ${MOTION}, opacity ${open ? MOTION : "120ms ease-out"}`,
      }}
      inert={!open}
    >
      <div className="min-h-0 overflow-hidden">{children}</div>
    </div>
  )
}

const TICK = 12

/**
 * Horizontal ruler like the iOS one: scroll, drag, click a tick or use the
 * arrow keys. Ticks up to the value are dark, the value tick is the accent.
 */
function Ruler({
  field,
  value,
  onChange,
}: {
  field: Field
  value: number
  onChange: (value: number) => void
}) {
  const ref = React.useRef<HTMLDivElement>(null)
  const drag = React.useRef<{ x: number; left: number; moved: boolean } | null>(
    null
  )
  const count = Math.round((field.max - field.min) / field.step)
  const clampIndex = (i: number) => Math.min(count, Math.max(0, i))
  const index = clampIndex(Math.round((value - field.min) / field.step))
  const valueAt = (i: number) => roundTo(field.min + i * field.step, field.step)

  // Follow outside changes (typed value, copied set) without fighting a scroll.
  React.useLayoutEffect(() => {
    const el = ref.current
    if (!el || drag.current) return
    if (Math.round(el.scrollLeft / TICK) !== index) el.scrollLeft = index * TICK
  }, [index])

  function onScroll() {
    const el = ref.current
    if (!el) return
    const i = clampIndex(Math.round(el.scrollLeft / TICK))
    if (i !== index) onChange(valueAt(i))
  }

  function go(i: number, smooth = true) {
    ref.current?.scrollTo({
      left: clampIndex(i) * TICK,
      behavior: smooth ? "smooth" : "instant",
    })
  }

  function onKeyDown(e: React.KeyboardEvent) {
    const step =
      e.key === "ArrowRight" || e.key === "ArrowUp"
        ? 1
        : e.key === "ArrowLeft" || e.key === "ArrowDown"
          ? -1
          : e.key === "PageUp"
            ? field.major
            : e.key === "PageDown"
              ? -field.major
              : null
    if (e.key === "Home") go(0)
    else if (e.key === "End") go(count)
    else if (step === null) return
    else go(index + step, false)
    e.preventDefault()
  }

  return (
    <div className="relative min-w-0">
      <div
        ref={ref}
        role="slider"
        tabIndex={0}
        aria-label={field.unit}
        aria-valuemin={field.min}
        aria-valuemax={field.max}
        aria-valuenow={valueAt(index)}
        onScroll={onScroll}
        onKeyDown={onKeyDown}
        onPointerDown={(e) => {
          if (e.pointerType !== "mouse" || e.button !== 0) return
          const el = e.currentTarget
          drag.current = { x: e.clientX, left: el.scrollLeft, moved: false }
          el.setPointerCapture(e.pointerId)
          el.style.scrollSnapType = "none"
        }}
        onPointerMove={(e) => {
          const d = drag.current
          if (!d) return
          const dx = e.clientX - d.x
          if (Math.abs(dx) > 3) d.moved = true
          e.currentTarget.scrollLeft = d.left - dx
        }}
        onPointerUp={(e) => {
          const d = drag.current
          if (!d) return
          drag.current = null
          const el = e.currentTarget
          el.style.scrollSnapType = ""
          if (d.moved) go(Math.round(el.scrollLeft / TICK))
          else {
            const tick = (e.target as HTMLElement).closest<HTMLElement>(
              "[data-i]"
            )
            if (tick) go(Number(tick.dataset.i))
          }
        }}
        onPointerCancel={(e) => {
          drag.current = null
          e.currentTarget.style.scrollSnapType = ""
        }}
        className="snap-x snap-mandatory overflow-x-auto overscroll-x-contain rounded-lg outline-none [scrollbar-width:none] focus-visible:ring-2 focus-visible:ring-ring/50 [&::-webkit-scrollbar]:hidden"
        style={{
          maskImage:
            "linear-gradient(to right, transparent, #000 14%, #000 86%, transparent)",
          WebkitMaskImage:
            "linear-gradient(to right, transparent, #000 14%, #000 86%, transparent)",
        }}
      >
        <div
          className="flex h-12 w-max cursor-grab items-end pb-2 select-none active:cursor-grabbing"
          style={{ paddingInline: `calc(50% - ${TICK / 2}px)` }}
        >
          {Array.from({ length: count + 1 }, (_, i) => {
            const isMajor =
              Math.abs(valueAt(i) / (field.major * field.step) % 1) < 1e-6 ||
              Math.abs(valueAt(i) / (field.major * field.step) % 1) > 1 - 1e-6
            const color =
              i === index
                ? ACCENT
                : i < index
                  ? "var(--foreground)"
                  : "color-mix(in oklab, var(--muted-foreground) 45%, transparent)"
            return (
              <div
                key={i}
                data-i={i}
                className="relative flex h-full shrink-0 snap-center items-end justify-center"
                style={{ width: TICK }}
              >
                {isMajor && (
                  <span
                    className="absolute top-0 text-[11px] leading-none font-medium tabular-nums"
                    style={{ color }}
                  >
                    {valueAt(i)}
                  </span>
                )}
                <span
                  className="w-[2px] rounded-full"
                  style={{ height: isMajor ? 20 : 12, background: color }}
                />
              </div>
            )
          })}
        </div>
      </div>
      <span
        aria-hidden
        className="pointer-events-none absolute bottom-0 left-1/2 size-0 -translate-x-1/2 border-x-[5px] border-b-[6px] border-x-transparent"
        style={{ borderBottomColor: ACCENT }}
      />
    </div>
  )
}

/** The "8 reps" chip over a ruler; typing a number works too. */
function FieldEditor({
  field,
  set,
  onChange,
}: {
  field: Field
  set: PlanSet
  onChange: (set: PlanSet) => void
}) {
  const value = field.get(set) ?? field.min
  const [draft, setDraft] = React.useState<string | null>(null)
  const commit = () => {
    if (draft === null) return
    const n = Number(draft)
    if (draft.trim() && Number.isFinite(n))
      onChange(
        field.set(
          set,
          Math.min(field.max, Math.max(field.min, roundTo(n, field.step)))
        )
      )
    setDraft(null)
  }
  const shown = draft ?? String(value)
  return (
    <div className="rounded-xl bg-background/70 px-2.5 pt-2 pb-1 dark:bg-background/40">
      <label className="flex items-baseline gap-1.5">
        <input
          value={shown}
          inputMode="decimal"
          aria-label={field.unit}
          onChange={(e) => setDraft(e.target.value)}
          onFocus={(e) => e.target.select()}
          onBlur={commit}
          onKeyDown={(e) => {
            if (e.key === "Enter") e.currentTarget.blur()
            if (e.key === "Escape") {
              setDraft(null)
              e.currentTarget.blur()
            }
          }}
          className="rounded-lg px-1.5 py-0.5 text-center text-[17px] leading-6 font-semibold tabular-nums outline-none focus-visible:ring-2 focus-visible:ring-ring/50"
          style={{
            color: ACCENT,
            background: ACCENT_TINT,
            width: `calc(${Math.max(shown.length, 1)}ch + 1rem)`,
          }}
        />
        <span className="text-[15px] text-muted-foreground">{field.unit}</span>
      </label>
      <Ruler
        field={field}
        value={value}
        onChange={(v) => onChange(field.set(set, v))}
      />
    </div>
  )
}

function IconButton({
  label,
  onClick,
  children,
  disabled,
}: {
  label: string
  onClick: () => void
  children: React.ReactNode
  disabled?: boolean
}) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      disabled={disabled}
      onClick={onClick}
      className="grid size-8 shrink-0 place-items-center rounded-lg text-foreground/80 transition-colors duration-150 ease-out outline-none hover:bg-muted hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50 disabled:pointer-events-none disabled:opacity-30"
    >
      {children}
    </button>
  )
}

/** Every set of one exercise, as iOS-style rows with rulers. */
export function SetsEditor({
  exercise,
  onChange,
  onRemove,
}: {
  exercise: PlanExercise
  onChange: (exercise: PlanExercise) => void
  onRemove: () => void
}) {
  const kind = exerciseKind(exercise)
  const fields = FIELDS_BY_KIND[kind]
  const [open, setOpen] = React.useState<number | null>(null)
  const sets = exercise.sets
  const update = (next: PlanSet[]) => onChange({ ...exercise, sets: next })

  return (
    <div className="grid min-w-0 grid-cols-1 gap-1.5 pt-1.5 pb-1">
      {sets.map((set, i) => {
        const expanded = open === i
        return (
          <div key={i} className="rounded-xl bg-muted/60">
            <div className="flex items-center gap-1 py-1 pr-1 pl-1">
              <button
                type="button"
                aria-expanded={expanded}
                onClick={() => setOpen(expanded ? null : i)}
                className="flex min-w-0 flex-1 items-center gap-2 rounded-lg px-1.5 py-1 text-left text-[15px] leading-6 font-semibold outline-none focus-visible:ring-2 focus-visible:ring-ring/50"
              >
                {expanded ? (
                  <ChevronUpIcon className="size-3.5 shrink-0" />
                ) : (
                  <ChevronDownIcon className="size-3.5 shrink-0" />
                )}
                {expanded ? (
                  <span>Set {i + 1}</span>
                ) : (
                  <SetSummary set={set} kind={kind} />
                )}
              </button>
              <IconButton
                label={`Copy set ${i + 1}`}
                disabled={sets.length >= 20}
                onClick={() => {
                  update([...sets.slice(0, i + 1), { ...set }, ...sets.slice(i + 1)])
                  setOpen((o) => (o !== null && o > i ? o + 1 : o))
                }}
              >
                <CopyIcon className="size-4" />
              </IconButton>
              <IconButton
                label={`Delete set ${i + 1}`}
                onClick={() => {
                  if (sets.length === 1) return onRemove()
                  update(sets.filter((_, j) => j !== i))
                  setOpen((o) => (o === null || o < i ? o : o === i ? null : o - 1))
                }}
              >
                <BackspaceIcon className="size-[18px]" />
              </IconButton>
            </div>
            <Reveal open={expanded}>
              <div className="grid grid-cols-1 gap-1.5 px-1.5 pb-1.5">
                {fields.map((field) => (
                  <FieldEditor
                    key={field.key}
                    field={field}
                    set={set}
                    onChange={(next) =>
                      update(sets.map((s, j) => (j === i ? next : s)))
                    }
                  />
                ))}
              </div>
            </Reveal>
          </div>
        )
      })}
      <div className="flex items-center gap-1">
        <button
          type="button"
          disabled={sets.length >= 20}
          onClick={() => {
            const last = sets[sets.length - 1]
            update([...sets, last ? { ...last } : defaultSets(exercise.exerciseType)[0]])
            setOpen(null)
          }}
          className="flex flex-1 items-center gap-2 rounded-xl bg-muted/60 px-2.5 py-2 text-[15px] leading-6 font-semibold outline-none transition-colors duration-150 ease-out hover:bg-muted focus-visible:ring-2 focus-visible:ring-ring/50 disabled:opacity-40"
        >
          <PlusIcon className="size-3.5" />
          Add set
        </button>
        <button
          type="button"
          onClick={onRemove}
          className="rounded-xl px-2.5 py-2 text-[13px] leading-6 font-medium text-destructive outline-none transition-colors duration-150 ease-out hover:bg-destructive/10 focus-visible:ring-2 focus-visible:ring-ring/50"
        >
          Remove
        </button>
      </div>
    </div>
  )
}

/** "Add exercise": searches the SGym library, or adds what was typed. */
export function AddExercise({
  disabled,
  onAdd,
  renderIcon,
}: {
  disabled?: boolean
  onAdd: (hit: ExerciseHit) => void
  renderIcon: (hit: ExerciseHit) => React.ReactNode
}) {
  const [open, setOpen] = React.useState(false)
  const [query, setQuery] = React.useState("")
  const [hits, setHits] = React.useState<ExerciseHit[] | null>(null)
  const [active, setActive] = React.useState(0)
  /** The query the shown results answer; differs while a search runs. */
  const [resultsFor, setResultsFor] = React.useState<string | null>(null)
  const loading = open && resultsFor !== query
  const listId = React.useId()

  React.useEffect(() => {
    if (!open) return
    const controller = new AbortController()
    const timer = setTimeout(() => {
      searchExercises(query, controller.signal)
        .then((result) => {
          setHits(result)
          setActive(0)
          setResultsFor(query)
        })
        .catch(() => {
          if (controller.signal.aborted) return
          setHits([])
          setResultsFor(query)
        })
    }, 180)
    return () => {
      clearTimeout(timer)
      controller.abort()
    }
  }, [open, query])

  const typed = query.trim()
  const options: ExerciseHit[] = [
    ...(hits ?? []),
    ...(typed &&
    !(hits ?? []).some((h) => h.name.toLowerCase() === typed.toLowerCase())
      ? [{ name: typed, exerciseType: null }]
      : []),
  ]
  const close = () => {
    setOpen(false)
    setQuery("")
    setHits(null)
    setResultsFor(null)
  }
  const pick = (hit: ExerciseHit) => {
    onAdd(hit)
    close()
  }

  if (!open)
    return (
      <button
        type="button"
        disabled={disabled}
        onClick={() => setOpen(true)}
        className="mt-1 flex w-full items-center gap-2.5 rounded-xl px-2 py-2 text-left text-[14px] leading-5 font-medium outline-none transition-colors duration-150 ease-out hover:bg-muted/50 focus-visible:ring-2 focus-visible:ring-ring/50 disabled:opacity-40"
      >
        <span className="grid size-8 shrink-0 place-items-center">
          <PlusIcon className="size-4" style={{ color: ACCENT }} />
        </span>
        Add exercise
      </button>
    )

  return (
    <div className="mt-1 rounded-xl bg-muted/60 p-1.5">
      <label className="flex items-center gap-2 rounded-lg bg-background px-2.5 py-1.5 focus-within:ring-2 focus-within:ring-ring/50">
        <SearchIcon className="size-3.5 shrink-0 text-muted-foreground" />
        <input
          autoFocus
          role="combobox"
          aria-expanded
          aria-controls={listId}
          aria-activedescendant={
            options[active] ? `${listId}-${active}` : undefined
          }
          aria-label="Search exercises"
          placeholder="Search exercises"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === "Escape") close()
            else if (e.key === "ArrowDown")
              setActive((a) => Math.min(options.length - 1, a + 1))
            else if (e.key === "ArrowUp") setActive((a) => Math.max(0, a - 1))
            else if (e.key === "Enter" && !loading && options[active])
              pick(options[active])
            else return
            e.preventDefault()
          }}
          className="min-w-0 flex-1 bg-transparent text-[14px] leading-5 outline-none placeholder:text-muted-foreground"
        />
        <button
          type="button"
          onClick={close}
          className="text-[13px] font-medium text-muted-foreground outline-none hover:text-foreground focus-visible:underline"
        >
          Cancel
        </button>
      </label>
      <ul id={listId} role="listbox" className="mt-1 max-h-64 overflow-y-auto">
        {loading && (
          <li className="px-2 py-2 text-[12px] text-muted-foreground">
            Searching…
          </li>
        )}
        {options.map((hit, i) => (
          <li
            key={`${hit.name}-${i}`}
            id={`${listId}-${i}`}
            role="option"
            aria-selected={i === active}
            onPointerEnter={() => setActive(i)}
            onClick={() => pick(hit)}
            className="flex cursor-pointer items-center gap-2 rounded-lg px-1 py-1 text-[14px] leading-5 aria-selected:bg-background"
          >
            {renderIcon(hit)}
            <span className="min-w-0 flex-1 truncate">
              {i === (hits ?? []).length ? (
                <>
                  Add <span className="font-medium">“{hit.name}”</span>
                </>
              ) : (
                hit.name
              )}
            </span>
          </li>
        ))}
        {hits !== null && options.length === 0 && (
          <li className="px-2 py-2 text-[12px] text-muted-foreground">
            Type an exercise name
          </li>
        )}
      </ul>
    </div>
  )
}
