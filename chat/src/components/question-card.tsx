import * as React from "react"
import {
  CheckIcon,
  ChevronDownIcon,
  ChevronRightIcon,
} from "@/components/icons"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { cn } from "cn"
import {
  questionAnswerText,
  type QuestionAnswer,
  type QuestionRequest,
} from "@/lib/questions"

type Props = {
  request: QuestionRequest
  answers?: QuestionAnswer[]
  active: boolean
  busy: boolean
  onSubmit: (answers: QuestionAnswer[]) => void
}

/** One question at a time, with explicit submission and a free-text alternative. */
export function QuestionCard({
  request,
  answers: submitted,
  active,
  busy,
  onSubmit,
}: Props) {
  const [step, setStep] = React.useState(0)
  const [answers, setAnswers] = React.useState<QuestionAnswer[]>(() =>
    request.questions.map(() => ({ selected: [], custom: "" }))
  )
  const sent = React.useRef(false)
  const headingId = React.useId()
  const question = request.questions[step]
  const current = answers[step]
  const last = step === request.questions.length - 1
  const hasAnswer =
    current.selected.length > 0 || Boolean(current.custom.trim())

  function update(answer: QuestionAnswer) {
    setAnswers((values) =>
      values.map((value, i) => (i === step ? answer : value))
    )
  }

  function advance(skip = false) {
    if (busy || !active || submitted || sent.current || (!skip && !hasAnswer))
      return
    const next = answers.map((answer, i) =>
      i === step
        ? skip
          ? { selected: [], custom: "", skipped: true }
          : { ...answer, skipped: false }
        : answer
    )
    setAnswers(next)
    if (last) {
      sent.current = true
      onSubmit(next)
    } else setStep(step + 1)
  }

  if (submitted || !active) {
    return (
      <div className="flex max-w-md items-start gap-2 text-xs text-muted-foreground">
        <CheckIcon className="mt-0.5 size-3.5 shrink-0" aria-hidden />
        <div>
          <p className="font-medium">
            {submitted ? "Answers sent" : "Continued in chat"}
          </p>
          {submitted && (
            <p className="mt-1 whitespace-pre-wrap">
              {questionAnswerText(request, submitted)}
            </p>
          )}
        </div>
      </div>
    )
  }

  return (
    <form
      aria-labelledby={headingId}
      className="w-full max-w-sm overflow-hidden rounded-2xl bg-card text-card-foreground shadow-sm ring-1 ring-border/60"
      onSubmit={(event) => {
        event.preventDefault()
        advance()
      }}
    >
      <fieldset disabled={busy} className="min-w-0 p-4">
        <legend className="sr-only">{question.question}</legend>
        <h3
          id={headingId}
          aria-live="polite"
          className="text-sm font-medium text-balance"
        >
          {question.question}
        </h3>
        <div className="mt-3 flex flex-col gap-1">
          {question.options.map((option, index) => (
            <label
              key={`${step}-${option}`}
              className={cn(
                "flex cursor-pointer items-start gap-2.5 rounded-lg px-2 py-2 text-[13px] hover:bg-muted has-focus-visible:ring-2 has-focus-visible:ring-ring/50",
                current.selected.includes(index) && "bg-muted",
                busy && "pointer-events-none opacity-60"
              )}
            >
              <input
                type={question.type === "radio" ? "radio" : "checkbox"}
                name={`${headingId}-${step}`}
                checked={current.selected.includes(index)}
                onChange={(event) =>
                  update({
                    selected:
                      question.type === "radio"
                        ? [index]
                        : event.target.checked
                          ? [...current.selected, index]
                          : current.selected.filter((item) => item !== index),
                    custom: question.type === "radio" ? "" : current.custom,
                  })
                }
                className="peer sr-only"
              />
              <span
                aria-hidden
                className={cn(
                  "mt-0.5 flex size-4 shrink-0 items-center justify-center border border-muted-foreground/40 peer-checked:border-primary peer-checked:bg-primary peer-checked:text-primary-foreground",
                  question.type === "radio" ? "rounded-full" : "rounded",
                  !current.selected.includes(index) && "text-transparent"
                )}
              >
                {question.type === "radio" ? (
                  <span
                    className={cn(
                      "size-1.5 rounded-full",
                      current.selected.includes(index) &&
                        "bg-primary-foreground"
                    )}
                  />
                ) : (
                  <CheckIcon className="size-3" />
                )}
              </span>
              <span className="min-w-0 leading-5">{option}</span>
            </label>
          ))}
          <Input
            aria-label="Custom answer"
            placeholder="Something else…"
            value={current.custom}
            maxLength={500}
            onChange={(event) =>
              update({
                selected: question.type === "radio" ? [] : current.selected,
                custom: event.target.value,
              })
            }
            className="mt-1 text-[13px] md:text-[13px]"
          />
        </div>
      </fieldset>
      <div className="flex items-center justify-between gap-3 border-t border-border/60 px-4 py-2.5">
        <div className="flex items-center gap-1 text-xs text-muted-foreground tabular-nums">
          {request.questions.length > 1 && (
            <>
              <Button
                type="button"
                variant="ghost"
                size="icon-xs"
                aria-label="Previous question"
                disabled={step === 0 || busy}
                onClick={() => setStep(step - 1)}
              >
                <ChevronDownIcon className="size-3.5 rotate-90" />
              </Button>
              <span>
                {step + 1} / {request.questions.length}
              </span>
            </>
          )}
        </div>
        <div className="flex items-center gap-1.5">
          <Button
            type="button"
            variant="ghost"
            size="sm"
            className="rounded-full"
            disabled={busy}
            onClick={() => advance(true)}
          >
            Skip
          </Button>
          <Button
            type="submit"
            size="sm"
            className="rounded-full px-3"
            disabled={busy || !hasAnswer}
          >
            {last ? "Send" : "Continue"}
            <ChevronRightIcon className="size-3" />
          </Button>
        </div>
      </div>
    </form>
  )
}
