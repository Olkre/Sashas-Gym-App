import assert from "node:assert/strict"
import { readFile } from "node:fs/promises"
import { createRequire } from "node:module"
import { dirname, resolve } from "node:path"
import { fileURLToPath, pathToFileURL } from "node:url"
import ts from "../../node_modules/typescript/lib/typescript.js"

const chatRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..")
const require = createRequire(resolve(chatRoot, "../package.json"))
const modules = new Map()
async function load(relative) {
  const path = resolve(chatRoot, relative)
  if (modules.has(path)) return modules.get(path)
  let code = ts.transpileModule(await readFile(path, "utf8"), {
    compilerOptions: {
      target: ts.ScriptTarget.ES2023,
      module: ts.ModuleKind.ESNext,
    },
  }).outputText
  const imports = [...code.matchAll(/from\s+["']([^"']+)["']/g)]
  for (const match of imports) {
    const specifier = match[1]
    const url = specifier.startsWith(".")
      ? await load(resolve(dirname(path), `${specifier}.ts`))
      : specifier.startsWith("@/")
        ? await load(resolve(chatRoot, "src", `${specifier.slice(2)}.ts`))
        : pathToFileURL(require.resolve(specifier)).href
    code = code.replace(match[0], `from ${JSON.stringify(url)}`)
  }
  const url = `data:text/javascript;base64,${Buffer.from(code).toString("base64")}`
  modules.set(path, url)
  return url
}

const { runAgent } = await import(await load("server/agent.ts"))
const {
  parseQuestionRequest,
  questionFromDisambiguation,
  questionAnswerText,
  questionHistoryText,
} = await import(await load("src/lib/questions.ts"))
const { streamChat } = await import(await load("src/lib/chat.ts"))
const request = {
  questions: [
    {
      question: "Which exercise did you mean?",
      type: "radio",
      options: ["Smith Bench Press", "Incline Smith bench press"],
    },
  ],
}
assert.deepEqual(parseQuestionRequest(request), request)
for (const invalid of [
  null,
  {},
  { questions: [] },
  { questions: Array(4).fill(request.questions[0]) },
  { questions: [{ ...request.questions[0], options: ["One"] }] },
  { questions: [{ ...request.questions[0], options: ["Same", " same "] }] },
  { questions: [{ ...request.questions[0], question: "x".repeat(301) }] },
  { questions: [{ ...request.questions[0], type: "arbitrary" }] },
])
  assert.equal(parseQuestionRequest(invalid), null)
assert.equal(
  questionFromDisambiguation({
    status: "needs_disambiguation",
    candidates: request.questions[0].options.map((exerciseName) => ({
      exerciseName,
    })),
  }).questions[0].options.length,
  2
)
assert.equal(
  questionFromDisambiguation({ status: "multiple_matches", results: [] }),
  null,
  "Existing automatic multi-chart results remain unchanged"
)
assert.equal(
  questionAnswerText(request, [{ selected: [1], custom: "" }]),
  "Incline Smith bench press"
)
assert.equal(
  questionAnswerText(request, [{ selected: [], custom: "My custom exercise" }]),
  "My custom exercise"
)
assert(
  questionAnswerText(request, [
    { selected: [], custom: "", skipped: true },
  ]).includes("without assuming")
)
assert.equal(
  questionAnswerText(request, [{ selected: [900], custom: "" }]),
  "",
  "Invalid choice indices cannot invent an answer"
)
assert(questionHistoryText(request).includes("Smith Bench Press"))

const realFetch = globalThis.fetch
const options = {
  apiKey: "test",
  model: "test",
  messages: [
    {
      role: "user",
      content: "Show progress, but ask which bench variant first.",
    },
  ],
  origin: "https://example.invalid",
  signal: new AbortController().signal,
}
function modelResponse(calls) {
  return new Response(
    `data: ${JSON.stringify({ choices: [{ delta: { tool_calls: calls.map(([name, args], index) => ({ index, id: `call-${index}`, function: { name, arguments: JSON.stringify(args) } })) } }] })}\n\ndata: [DONE]\n\n`
  )
}
let requests = 0
let followups = 0
const events = []
globalThis.fetch = async (_url, init) => {
  const body = JSON.parse(init.body)
  if (!body.stream) {
    followups++
    throw new Error("Should not suggest follow-ups while waiting")
  }
  requests++
  assert(body.tools.some((t) => t.function.name === "ask_question"))
  return modelResponse([["ask_question", request]])
}
await runAgent({ ...options, mcp: null, emit: (e) => events.push(e) })
assert.equal(requests, 1)
assert.equal(followups, 0)
assert.deepEqual(events.find((e) => e.type === "question").request, request)
assert(events.some((e) => e.type === "settled"))
assert(!events.some((e) => e.type === "error"))

let writes = 0
requests = 0
const mcp = {
  references: () => [],
  isReadOnly: (name) => name !== "sgym_log_session",
  tools: async () => [
    {
      type: "function",
      function: { name: "sgym_log_session", parameters: {} },
    },
  ],
  call: async () => {
    writes++
    throw new Error("Question must pause the entire batch")
  },
}
globalThis.fetch = async () => {
  requests++
  return modelResponse([
    ["sgym_log_session", {}],
    ["ask_question", request],
    ["sgym_log_session", {}],
  ])
}
await runAgent({ ...options, mcp, emit: () => {} })
assert.equal(writes, 0, "A question blocks writes listed before and after it")
assert.equal(requests, 1)

const ambiguityEvents = []
requests = 0
globalThis.fetch = async () => {
  requests++
  return modelResponse([
    ["sgym_exercise_progress", { exerciseName: "bench" }],
    ["sgym_log_session", {}],
  ])
}
const ambiguousMcp = {
  ...mcp,
  call: async (name) => {
    assert.equal(
      name,
      "sgym_exercise_progress",
      "Writes after ambiguity must not execute"
    )
    return {
      isError: false,
      text: "ambiguous",
      data: {
        status: "needs_disambiguation",
        candidates: request.questions[0].options.map((exerciseName) => ({
          exerciseName,
        })),
      },
    }
  },
}
await runAgent({
  ...options,
  mcp: ambiguousMcp,
  emit: (e) => ambiguityEvents.push(e),
})
assert.equal(
  requests,
  1,
  "Explicit ambiguity results render without another model turn"
)
assert.equal(ambiguityEvents.filter((e) => e.type === "question").length, 1)
assert.equal(followups, 0)

let invalidTurn = 0
const invalidEvents = []
globalThis.fetch = async () =>
  ++invalidTurn === 1
    ? modelResponse([["ask_question", { questions: [] }]])
    : new Response(
        'data: {"choices":[{"delta":{"content":"Please describe the exercise."}}]}\n\ndata: [DONE]\n\n'
      )
await runAgent({ ...options, mcp: null, emit: (e) => invalidEvents.push(e) })
assert(!invalidEvents.some((e) => e.type === "question"))
assert(
  invalidEvents.some((e) => e.type === "tool" && e.status === "error"),
  "Malformed cards are rejected, not rendered"
)

let body
globalThis.fetch = async (_url, init) => {
  body = JSON.parse(init.body)
  return new Response('data: {"type":"done"}\n\n')
}
await streamChat(
  [
    { role: "user", content: "Show my bench progress" },
    { role: "assistant", content: "", question: { id: "q1", request } },
    { role: "user", content: "Smith Bench Press" },
  ],
  "test",
  () => {},
  new AbortController().signal,
  "chat"
)
assert(body.messages[1].content.includes("Which exercise did you mean?"))
assert(body.messages[1].content.includes("Incline Smith bench press"))
assert.equal(body.messages[2].content, "Smith Bench Press")
assert(
  body.messages.every((m) => m.question === undefined),
  "Only the plain question context reaches the model"
)
globalThis.fetch = realFetch
console.log(
  "Question regression passed: bounded choices, custom/skipped answers, local ask tool, turn pause, write barriers, automatic ambiguity cards, malformed input, and question context on continuation."
)
