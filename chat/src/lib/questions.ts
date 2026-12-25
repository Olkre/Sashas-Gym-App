export type QuestionPrompt = {
  question: string
  type: "radio" | "check"
  options: string[]
}

export type QuestionRequest = { questions: QuestionPrompt[] }
export type QuestionAnswer = {
  selected: number[]
  custom: string
  skipped?: boolean
}

function record(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value)
}

/** Validates bounded question/choice text before it reaches the interactive card. */
export function parseQuestionRequest(value: unknown): QuestionRequest | null {
  if (
    !record(value) ||
    !Array.isArray(value.questions) ||
    value.questions.length < 1 ||
    value.questions.length > 3
  )
    return null
  const questions: QuestionPrompt[] = []
  for (const item of value.questions) {
    if (
      !record(item) ||
      typeof item.question !== "string" ||
      !item.question.trim() ||
      item.question.length > 300 ||
      (item.type !== undefined &&
        item.type !== "radio" &&
        item.type !== "check") ||
      !Array.isArray(item.options) ||
      item.options.length < 2 ||
      item.options.length > 6 ||
      !item.options.every(
        (option) =>
          typeof option === "string" &&
          option.trim().length > 0 &&
          option.length <= 160
      )
    )
      return null
    const options = item.options.map((option: string) => option.trim())
    if (
      new Set(options.map((option) => option.toLowerCase())).size !==
      options.length
    )
      return null
    questions.push({
      question: item.question.trim(),
      type: item.type === "check" ? "check" : "radio",
      options,
    })
  }
  return { questions }
}

/** Converts an explicit ambiguity result into one question using only returned names. */
export function questionFromDisambiguation(
  data: unknown
): QuestionRequest | null {
  if (
    !record(data) ||
    data.status !== "needs_disambiguation" ||
    !Array.isArray(data.candidates)
  )
    return null
  const names = [
    ...new Set(
      data.candidates.flatMap((candidate) =>
        record(candidate) && typeof candidate.exerciseName === "string"
          ? [candidate.exerciseName.trim()]
          : []
      )
    ),
  ]
    .filter(Boolean)
    .slice(0, 6)
  return parseQuestionRequest({
    questions: [
      {
        question: "Which exercise did you mean?",
        type: "radio",
        options: names,
      },
    ],
  })
}

/** Keeps unanswered question context in the next model turn without duplicating it in the UI. */
export function questionHistoryText(request: QuestionRequest) {
  return request.questions
    .map((q) => `${q.question}\nChoices: ${q.options.join("; ")}`)
    .join("\n\n")
}

/** Formats only the choices/custom text the person actually submitted. */
export function questionAnswerText(
  request: QuestionRequest,
  answers: QuestionAnswer[]
) {
  return request.questions
    .map((q, i) => {
      const answer = answers[i]
      if (!answer || answer.skipped)
        return `Skipped: ${q.question}. Continue without assuming an answer.`
      const choices = answer.selected
        .filter(
          (index) =>
            Number.isInteger(index) && index >= 0 && index < q.options.length
        )
        .map((index) => q.options[index])
      const value = [...choices, answer.custom.trim()]
        .filter(Boolean)
        .join(", ")
      return request.questions.length === 1 ? value : `${q.question}\n${value}`
    })
    .join("\n\n")
}
