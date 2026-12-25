import { DumbbellIcon } from "@/components/icons"
import { ExerciseIcon } from "@/components/session-card"
import type { ExerciseSuggestions } from "@/lib/sse"

const STAGGER_MS = 55

/**
 * Recommended exercises, drawn in the reading flow rather than inside a
 * card: the same icon rows as the session card, settling in one by one.
 */
export function ExerciseSuggestionsList({
  data,
  onAsk,
}: {
  data: ExerciseSuggestions
  /** Set once the reply is done; turns the list into a plan request. */
  onAsk?: (question: string) => void
}) {
  const count = data.exercises.length
  return (
    <section aria-label={data.title} className="w-full max-w-md">
      <div
        className="flex items-center gap-1.5 text-xs font-medium text-muted-foreground"
        style={{ animation: "suggestion-in 420ms ease-out both" }}
      >
        <DumbbellIcon className="size-3.5" style={{ color: "var(--viz-1)" }} />
        <span className="truncate">{data.title}</span>
      </div>
      <ol className="-mx-2 mt-1.5">
        {data.exercises.map((exercise, i) => (
          <li
            key={`${exercise.name}-${i}`}
            className="flex items-start gap-2.5 rounded-xl px-2 py-2 transition-colors duration-150 ease-out hover:bg-muted/40"
            style={{
              animation: `suggestion-in 480ms cubic-bezier(0.16, 1, 0.3, 1) ${
                (i + 1) * STAGGER_MS
              }ms both`,
            }}
          >
            <ExerciseIcon
              exercise={{
                name: exercise.name,
                icon: null,
                exerciseType: exercise.exerciseType,
              }}
            />
            <div className="min-w-0 flex-1">
              <div className="flex items-baseline justify-between gap-3">
                <span className="text-[14px] leading-5 font-medium text-pretty">
                  {exercise.name}
                </span>
                {exercise.dose && (
                  <span className="shrink-0 text-[11px] leading-5 text-muted-foreground tabular-nums">
                    {exercise.dose}
                  </span>
                )}
              </div>
              <p className="text-xs leading-relaxed text-pretty text-muted-foreground">
                {exercise.why}
              </p>
            </div>
          </li>
        ))}
      </ol>
      {onAsk && (
        <button
          type="button"
          onClick={() =>
            onAsk(
              `Turn these ${count} exercises into a workout plan: ${data.exercises
                .map((e) => e.name)
                .join(", ")}.`
            )
          }
          className="glass-pill mt-2 inline-flex items-center gap-1.5 rounded-full px-3.5 py-1.5 text-xs font-medium text-foreground transition-transform duration-150 ease-out outline-none focus-visible:ring-2 focus-visible:ring-ring/50 active:scale-[0.97]"
          style={{
            animation: `suggestion-in 480ms cubic-bezier(0.16, 1, 0.3, 1) ${
              (count + 1) * STAGGER_MS
            }ms both`,
          }}
        >
          Make it a workout
        </button>
      )}
    </section>
  )
}
