import { Fragment, useRef, useState, type ReactNode } from "react"
import { ChevronDownIcon, DumbbellIcon } from "@/components/icons"
import { AddExercise, SetsEditor, defaultSets } from "@/components/plan-editor"
import {
  CardTitle,
  InsightCard,
  relativeDay,
  formatLb,
} from "@/components/chart-kit"
import {
  Tooltip,
  TooltipContent,
  TooltipTrigger,
} from "@/components/ui/tooltip"

import type { WorkoutSession } from "@/lib/sse"
import { generatedExerciseIconUrl } from "@/lib/exercise-icon-url"
import { workoutSessionAction } from "@/lib/host"
import { workoutTitle } from "@/lib/workout-title"

/*
 * The exercise icons are the shared set at the repo root (shared/
 * exercise-icons), the same drawings the iOS app and web dashboard use.
 */
const ICON_URLS = import.meta.glob<string>(
  "../../../../shared/exercise-icons/*.svg",
  { eager: true, query: "?url", import: "default" }
)
const ICONS = new Map(
  Object.entries(ICON_URLS).map(([path, url]) => [
    path.slice(path.lastIndexOf("/") + 1, -".svg".length),
    url,
  ])
)

/** Same fallbacks as the web dashboard, for exercises without an icon. */
const TYPE_ICONS: Record<string, string> = {
  dumbbell: "hammercurl",
  barbell: "barbell",
  machine: "machine",
  smith: "smithmachine",
  cable: "cable",
  calisthenics: "bodyweight",
  holds: "weightedhangs",
  cardio: "stretch",
  activity: "bouldering",
}

const TYPE_COLORS: Record<string, string> = {
  barbell: "var(--viz-1)",
  dumbbell: "var(--viz-6)",
  machine: "var(--viz-3)",
  smith: "var(--viz-2)",
  cable: "var(--viz-4)",
  calisthenics: "var(--viz-6)",
  holds: "var(--viz-5)",
  cardio: "var(--viz-2)",
  activity: "var(--viz-3)",
}

type IconExercise = Pick<
  WorkoutSession["exercises"][number],
  "name" | "icon" | "exerciseType"
>

function iconFile(exercise: IconExercise) {
  const id = exercise.icon?.replace(/^ExerciseIcons\//, "")
  if (id && ICONS.has(id)) return id
  const name = exercise.name.toLowerCase()
  if (name.includes("bouldering")) return "bouldering"
  if (name.includes("face pull")) return "facepull"
  if (name.includes("pull-apart") || name.includes("pull apart"))
    return "facepull"
  if (name.includes("cable row") || name.includes("seated row"))
    return "cablerow"
  if (name.includes("barbell row")) return "barbellrow"
  if (name.includes("row")) return "singlearmmtsrow"
  if (name.includes("pull-up") || name.includes("pull up") || name.includes("chin-up"))
    return "pullupbar"
  if (name.includes("dead hang")) return "weightedhangs"
  if (name.includes("hip thrust") || name.includes("glute bridge"))
    return "glutelift"
  if (name.includes("overhead press") || name.includes("shoulder press"))
    return "overheadpress"
  if (
    /stretch|mobility|cat-cow|cat cow|thoracic|chin tuck|wall angel|wall slide/.test(
      name
    )
  )
    return "stretch"
  if (name.includes("deadlift")) return "barbell"
  if (name.includes("pulldown")) return "latpulldown"
  if (name.includes("leg raise")) return "absmachine"
  if (name.includes("bench")) return "benchpress"
  if (name.includes("squat")) return "squat"
  if (name.includes("rear delt") || name.includes("lateral raise"))
    return "lateraldumbbellraise"
  if (name.includes("hammer curl")) return "hammercurl"
  if (name.includes("preacher curl")) return "singlearmdumbbellpreachercurl"
  if (name.includes("curl")) return "forearmbarbellcurl"
  return (
    (exercise.exerciseType && TYPE_ICONS[exercise.exerciseType]) || "bodyweight"
  )
}

export function ExerciseIcon({ exercise }: { exercise: IconExercise }) {
  const generatedUrl = generatedExerciseIconUrl(exercise.icon)
  const url = ICONS.get(iconFile(exercise))
  const color =
    (exercise.exerciseType && TYPE_COLORS[exercise.exerciseType]) ||
    "var(--viz-1)"
  return (
    <span className="grid size-8 shrink-0 place-items-center">
      {generatedUrl ? (
        <img src={generatedUrl} alt="" className="size-5 object-contain" />
      ) : url ? (
        <span
          aria-hidden
          className="size-5"
          style={{
            backgroundColor: color,
            maskImage: `url("${url}")`,
            maskPosition: "center",
            maskRepeat: "no-repeat",
            maskSize: "contain",
            WebkitMaskImage: `url("${url}")`,
            WebkitMaskPosition: "center",
            WebkitMaskRepeat: "no-repeat",
            WebkitMaskSize: "contain",
          }}
        />
      ) : (
        <DumbbellIcon className="size-4" style={{ color }} />
      )}
    </span>
  )
}

/** Keep units and separators quieter than the numbers. */
function Faint({
  children,
  className,
}: {
  children: ReactNode
  className?: string
}) {
  return (
    <span className={`text-muted-foreground ${className ?? ""}`}>
      {children}
    </span>
  )
}

function duration(seconds: number) {
  if (seconds < 60) return `${seconds}s`
  const m = Math.floor(seconds / 60)
  const s = seconds % 60
  return s ? `${m}:${String(s).padStart(2, "0")}` : `${m} min`
}

function SetLabel({
  set,
}: {
  set: WorkoutSession["exercises"][number]["sets"][number]
}) {
  if (set.reps && set.weightLb)
    return (
      <>
        {set.reps}
        <Faint>
          <span className="mx-[0.125em]">@</span>
        </Faint>
        {set.weightLb}
        <Faint>
          <span className="ml-[0.125em]">lb</span>
        </Faint>
      </>
    )
  if (set.weightLb && set.seconds)
    return (
      <>
        {duration(set.seconds)}
        <Faint>
          <span className="mx-[0.125em]">@</span>
        </Faint>
        {set.weightLb}
        <Faint>
          <span className="ml-[0.125em]">lb</span>
        </Faint>
      </>
    )
  if (set.reps)
    return (
      <>
        {set.reps}
        <Faint> reps</Faint>
      </>
    )
  if (set.miles)
    return (
      <>
        {Math.round(set.miles * 100) / 100}
        <Faint>
          <span className="ml-[0.125em]">mi</span>
        </Faint>
        {set.seconds ? (
          <>
            <Faint> · </Faint>
            {duration(set.seconds)}
          </>
        ) : null}
      </>
    )
  if (set.seconds) return <>{duration(set.seconds)}</>
  return (
    <>
      {set.weightLb}
      <Faint>
        <span className="ml-[0.125em]">lb</span>
      </Faint>
    </>
  )
}

/** One workout, with the same quiet labels and spacing as the chart cards. */
export function SessionCard({
  data,
  onChange,
}: {
  data: WorkoutSession
  /** Set for an unsaved plan the user may edit before saving. */
  onChange?: (data: WorkoutSession) => void
}) {
  const addToSession = workoutSessionAction()
  const addingRef = useRef(false)
  const [adding, setAdding] = useState(false)
  const [added, setAdded] = useState(false)
  const [error, setError] = useState("")
  async function addWorkout() {
    if (!addToSession || addingRef.current || added) return
    addingRef.current = true
    setAdding(true)
    setError("")
    try {
      await addToSession(data)
      setAdded(true)
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not add this workout. Please try again.")
    } finally {
      addingRef.current = false
      setAdding(false)
    }
  }
  const editable = Boolean(data.planned && data.preview && onChange)
  const [openExercise, setOpenExercise] = useState<number | null>(null)
  const edit = (exercises: WorkoutSession["exercises"]) =>
    onChange?.({ ...data, exercises, edited: true })
  const day = relativeDay(data.startedAt)
  const sets = data.exercises.reduce((sum, e) => sum + e.sets.length, 0)
  const heading = data.planned
    ? "Planned workout"
    : data.live
      ? "Workout in progress"
      : day === "Today"
        ? "Today's workout"
        : "Workout"
  const counts = [
    `${data.exercises.length} ${data.exercises.length === 1 ? "exercise" : "exercises"}`,
    `${sets} ${sets === 1 ? "set" : "sets"}`,
  ].join(" · ")
  const status = data.live
    ? "Live"
    : data.planned
      ? data.preview
        ? data.edited
          ? "Edited · not saved"
          : "Not saved"
        : "Saved for later"
      : day === "Today"
        ? null
        : day
  const details = [
    status,
    !data.planned && data.minutes ? `${data.minutes} min` : null,
  ]
    .filter(Boolean)
    .join(" · ")

  return (
    <InsightCard label={heading}>
      <CardTitle
        icon={
          <DumbbellIcon
            className="size-3.5"
            style={{ color: "var(--viz-1)" }}
          />
        }
        title={heading}
      />
      <div className="mt-1.5 text-[15px] leading-5 font-semibold text-pretty">
        {workoutTitle(data)}
      </div>
      <div className="mt-1 flex flex-wrap items-baseline gap-x-1 text-[11px] leading-5 text-muted-foreground tabular-nums">
        <span>{counts}</span>
        {details && <span>· {details}</span>}
      </div>

      {data.notes && (
        <p className="mt-2 text-xs leading-relaxed whitespace-pre-wrap text-muted-foreground">
          {data.notes}
        </p>
      )}
      <ul className="-mx-2.5 mt-3 -mb-1 px-2.5">
        {data.exercises.map((exercise, i) => {
          const open = editable && openExercise === i
          const summary = (
            <>
              <ExerciseIcon exercise={exercise} />
              <div className="min-w-0 flex-1">
                <div className="text-[14px] leading-5 font-medium text-pretty">
                  {exercise.name}
                </div>
                {exercise.sets.length ? (
                  <div className="flex flex-wrap text-[11px] leading-5 tabular-nums">
                    {exercise.sets.map((set, j) => (
                      <Fragment key={j}>
                        {editable ? (
                          <span className="whitespace-nowrap">
                            <SetLabel set={set} />
                          </span>
                        ) : (
                          <Tooltip>
                            <TooltipTrigger
                              render={<span tabIndex={0} />}
                              className="rounded-sm whitespace-nowrap outline-none focus-visible:ring-2 focus-visible:ring-ring/50"
                            >
                              <SetLabel set={set} />
                            </TooltipTrigger>
                            <TooltipContent className="text-[11px] tabular-nums">
                              Set {j + 1} of {exercise.sets.length}
                              {set.reps && set.weightLb
                                ? ` · ${formatLb(set.reps * set.weightLb)} lb volume`
                                : null}
                            </TooltipContent>
                          </Tooltip>
                        )}
                        {j < exercise.sets.length - 1 && (
                          <Faint className="mr-[0.25em]">,</Faint>
                        )}
                      </Fragment>
                    ))}
                  </div>
                ) : (
                  <div className="mt-1 text-[11px] leading-5 text-muted-foreground">
                    No sets yet
                  </div>
                )}
                {exercise.notes && (
                  <p className="mt-1 text-xs whitespace-pre-wrap text-muted-foreground">
                    {exercise.notes}
                  </p>
                )}
              </div>
            </>
          )
          if (!editable)
            return (
              <li
                key={`${exercise.name}-${i}`}
                className="ease flex items-start gap-2.5 rounded-xl px-2 py-2 transition-colors duration-150 focus-within:bg-muted/50 hover:bg-muted/50"
              >
                {summary}
              </li>
            )
          return (
            <li
              key={`${exercise.name}-${i}`}
              className={`rounded-xl transition-colors duration-150 ease-out ${open ? "bg-muted/30" : ""}`}
            >
              <button
                type="button"
                aria-expanded={open}
                onClick={() => setOpenExercise(open ? null : i)}
                className="flex w-full items-start gap-2.5 rounded-xl px-2 py-2 text-left transition-colors duration-150 ease-out outline-none hover:bg-muted/50 focus-visible:ring-2 focus-visible:ring-ring/50"
              >
                {summary}
                <ChevronDownIcon
                  className="mt-1 size-3.5 shrink-0 text-muted-foreground transition-transform duration-[240ms] ease-out"
                  style={{ transform: open ? "rotate(180deg)" : undefined }}
                />
              </button>
              {open && (
                <div className="px-1 pb-1">
                  <SetsEditor
                    exercise={exercise}
                    onChange={(next) =>
                      edit(data.exercises.map((e, j) => (j === i ? next : e)))
                    }
                    onRemove={() => {
                      setOpenExercise(null)
                      edit(data.exercises.filter((_, j) => j !== i))
                    }}
                  />
                </div>
              )}
            </li>
          )
        })}
      </ul>
      {editable && (
        <AddExercise
          disabled={data.exercises.length >= 30}
          renderIcon={(hit) => (
            <ExerciseIcon
              exercise={{ name: hit.name, icon: null, exerciseType: hit.exerciseType }}
            />
          )}
          onAdd={(hit) => {
            setOpenExercise(data.exercises.length)
            edit([
              ...data.exercises,
              {
                name: hit.name,
                icon: null,
                exerciseType: hit.exerciseType,
                sets: defaultSets(hit.exerciseType),
              },
            ])
          }}
        />
      )}
      {data.planned && addToSession && (
        <div className="mt-4 border-t border-border pt-3">
          <button
            type="button"
            disabled={adding || added || data.exercises.length === 0}
            onClick={() => void addWorkout()}
            className="w-full rounded-xl bg-primary px-4 py-2.5 text-sm font-medium text-primary-foreground outline-none focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50"
          >
            {adding ? "Adding to session…" : added ? "Added to session" : "Add to session"}
          </button>
          <p className="mt-2 text-xs text-muted-foreground">Adds exercises to your current session, or starts one. Sets stay as suggestions until you log them.</p>
          {error && <p role="alert" className="mt-2 text-xs text-destructive">{error}</p>}
        </div>
      )}
    </InsightCard>
  )
}
