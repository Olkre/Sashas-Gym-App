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

const { runToolBatch } = await import(await load("server/tool-batch.ts"))
const { openReferences, sealReferences, rememberExercise } = await import(
  await load("server/exercise-references.ts")
)
const { SgymMcp, sealToolCatalog, openToolCatalog } = await import(await load("server/mcp.ts"))
const { runAgent } = await import(await load("server/agent.ts"))
const { streamChat } = await import(await load("src/lib/chat.ts"))
const { sessionCardFromResult, workoutPlanFromArgs } = await import(
  await load("server/session-card.ts")
)
const worker = (await import(await load("worker.ts"))).default

const ref = { id: "smith-bench", name: "Smith Bench Press" }
const secret = "test-only-credential"
const endpoint = "https://example.invalid/mcp"
const catalogTools = [{ type: "function", readOnly: true, function: { name: "sgym_recent_sessions", parameters: { type: "object" } } }]
const warmTicket = await sealToolCatalog(catalogTools, endpoint, secret)
assert.deepEqual(await openToolCatalog(warmTicket.catalogTicket, endpoint, secret), catalogTools)
for (const [ticket, url, credential] of [
  [warmTicket.catalogTicket, "https://other.invalid/mcp", secret],
  [warmTicket.catalogTicket, endpoint, "other-credential"],
  [`${warmTicket.catalogTicket.slice(0, -4)}AAAA`, endpoint, secret],
  ["x".repeat(300_001), endpoint, secret],
]) assert.equal(await openToolCatalog(ticket, url, credential), null)
const warmNow = Date.now
Date.now = () => warmNow() + 6 * 60 * 1000
assert.equal(await openToolCatalog(warmTicket.catalogTicket, endpoint, secret), null)
Date.now = warmNow
const preloaded = new SgymMcp(endpoint, secret, [], catalogTools)
assert.deepEqual(await preloaded.tools(), catalogTools, "A prefetched catalog avoids a network handshake")
assert.equal(preloaded.isReadOnly("sgym_recent_sessions"), true)
const originalWarmTools = SgymMcp.prototype.tools
const originalWarmClose = SgymMcp.prototype.close
SgymMcp.prototype.tools = async () => catalogTools
SgymMcp.prototype.close = async () => {}
const iconResponse = await worker.fetch(new Request("https://example.invalid/api/exercise-icon?id=example"), { SGYM_MCP_URL: endpoint }, {})
assert.equal(iconResponse.status, 302)
assert.equal(iconResponse.headers.get("location"), "https://example.invalid/exercise-icon?id=example")
assert.equal((await worker.fetch(new Request("https://example.invalid/api/exercise-icon"), { SGYM_MCP_URL: endpoint }, {})).status, 404)
const warmResponse = await worker.fetch(new Request("https://example.invalid/api/chat/warm", { method: "POST" }), { SGYM_MCP_URL: endpoint, SGYM_MCP_TOKEN: secret }, {})
assert.equal(warmResponse.status, 200)
assert.equal(warmResponse.headers.get("cache-control"), "no-store")
assert.deepEqual(await openToolCatalog((await warmResponse.json()).catalogTicket, endpoint, secret), catalogTools)
assert.equal((await worker.fetch(new Request("https://example.invalid/api/chat/warm"), { SGYM_MCP_URL: endpoint, SGYM_MCP_TOKEN: secret }, {})).status, 405)
assert.equal((await worker.fetch(new Request("https://example.invalid/api/chat/warm", { method: "POST" }), { SGYM_MCP_URL: endpoint }, {})).status, 204)
SgymMcp.prototype.tools = async () => { throw new Error("offline") }
assert.equal((await worker.fetch(new Request("https://example.invalid/api/chat/warm", { method: "POST" }), { SGYM_MCP_URL: endpoint, SGYM_MCP_TOKEN: secret }, {})).status, 503)
const originalWarmPreconnect = SgymMcp.prototype.preconnect
const originalFetch = globalThis.fetch
let preconnectStarted = false
let modelSawPreconnect = false
SgymMcp.prototype.tools = async function () {
  assert.deepEqual(this.prefetchedTools, catalogTools)
  return this.prefetchedTools
}
SgymMcp.prototype.preconnect = async () => { preconnectStarted = true }
globalThis.fetch = async (_url, init) => {
  const body = JSON.parse(init.body)
  if (body?.path === "coachModels:listAllowed") {
    return Response.json({
      status: "success",
      value: [{ id: "openai/gpt-6-luna", label: "GPT-6 Luna" }],
    })
  }
  if (!body.stream) return Response.json({ choices: [{ message: { content: "[]" } }] })
  modelSawPreconnect = preconnectStarted
  return new Response(`data: ${JSON.stringify({ choices: [{ delta: { content: "Hello" } }] })}\n\ndata: [DONE]\n\n`)
}
const warmTasks = []
const warmChat = await worker.fetch(new Request("https://example.invalid/api/chat", {
  method: "POST",
  body: JSON.stringify({ messages: [{ role: "user", content: "Hello" }], catalogTicket: warmTicket.catalogTicket }),
}), { OPENROUTER_API_KEY: "test", SGYM_MCP_URL: endpoint, SGYM_MCP_TOKEN: secret }, { waitUntil: (p) => warmTasks.push(p) })
await warmChat.text()
await Promise.all(warmTasks)
assert.equal(modelSawPreconnect, true, "Warm requests start the SGym handshake before the first model turn")
SgymMcp.prototype.preconnect = originalWarmPreconnect
globalThis.fetch = originalFetch
SgymMcp.prototype.tools = originalWarmTools
SgymMcp.prototype.close = originalWarmClose
const token = await sealReferences([ref], "chat-1", endpoint, secret)
assert.deepEqual(await openReferences(token, "chat-1", endpoint, secret), [ref])
for (const [value, chat, url, key] of [
  [token, "other-chat", endpoint, secret],
  [token, "chat-1", endpoint, "other-user"],
  [token, "chat-1", "https://other.invalid/mcp", secret],
  [`${token.slice(0, -4)}AAAA`, "chat-1", endpoint, secret],
  ["garbage", "chat-1", endpoint, secret],
  ["x".repeat(9000), "chat-1", endpoint, secret],
])
  assert.deepEqual(await openReferences(value, chat, url, key), [])
const realNow = Date.now
Date.now = () => realNow() + 25 * 60 * 60 * 1000
assert.deepEqual(
  await openReferences(token, "chat-1", endpoint, secret),
  [],
  "Expired references are rejected"
)
Date.now = realNow
assert.equal(
  rememberExercise(
    Array.from({ length: 20 }, (_, i) => ({ id: `${i}`, name: `${i}` })),
    ref
  ).length,
  12
)

const trace = []
let running = 0
let maxRunning = 0
await runToolBatch(
  ["read-a", "read-b", "write", "read-c", "unknown"],
  (name) => name.startsWith("read"),
  async (name) => {
    trace.push(`start:${name}`)
    running++
    maxRunning = Math.max(maxRunning, running)
    await new Promise((r) => setTimeout(r, name === "read-a" ? 8 : 1))
    running--
    trace.push(`end:${name}`)
    return name
  }
).then((results) =>
  assert.deepEqual(results, ["read-a", "read-b", "write", "read-c", "unknown"])
)
assert.equal(maxRunning, 2)
assert(trace.indexOf("start:write") > trace.indexOf("end:read-a"))
assert(trace.indexOf("start:read-c") > trace.indexOf("end:write"))
assert(trace.indexOf("start:unknown") > trace.indexOf("end:read-c"))
running = maxRunning = 0
await runToolBatch(
  Array.from({ length: 11 }),
  () => true,
  async () => {
    maxRunning = Math.max(maxRunning, ++running)
    await new Promise((r) => setTimeout(r, 1))
    running--
  }
)
assert.equal(maxRunning, 4, "Read concurrency is bounded")

function tool(name, readOnly = true) {
  return {
    name,
    description: name,
    inputSchema: {
      type: "object",
      properties: { exerciseId: { type: "string" } },
    },
    annotations: { readOnlyHint: readOnly },
  }
}
const catalog = [
  tool("sgym_exercises"),
  tool("sgym_exercise_progress"),
  tool("sgym_training_load"),
  tool("sgym_weekly_focus"),
  tool("sgym_log_session", false),
]
function progress(weight = 150, exercise = ref) {
  return {
    exercise,
    history: [
      {
        date: "2026-10-20",
        sets: [{ metrics: { kind: "strength", reps: 8, weightLb: weight } }],
      },
    ],
  }
}
function fakeMcp(
  references = [],
  matches = [{ id: ref.id, exerciseName: ref.name, matchScore: 94 }],
  credential = secret
) {
  const calls = []
  const mcp = new SgymMcp(endpoint, credential, references)
  mcp.client = {
    listTools: async () => ({ tools: catalog }),
    callTool: async ({ name, arguments: args }) => {
      calls.push({ name, args })
      const data =
        name === "sgym_exercises"
          ? matches
          : name === "sgym_exercise_progress"
            ? progress(150 + calls.length, {
                id:
                  args.exerciseId ??
                  matches.find((r) => r.exerciseName === args.exerciseName)
                    ?.id ??
                  ref.id,
                name: args.exerciseName,
              })
            : { ok: true }
      return { content: [{ type: "text", text: JSON.stringify(data) }] }
    },
  }
  return { mcp, calls }
}
const first = fakeMcp()
await first.mcp.tools()
assert(first.mcp.isReadOnly("sgym_training_load"))
assert(!first.mcp.isReadOnly("sgym_log_session"))
assert(!first.mcp.isReadOnly("unknown"))
const result = await first.mcp.call("sgym_exercise_progress", {
  exerciseName: "smith bench",
  days: 365,
  exerciseId: "unverified",
})
assert.equal(result.isError, false)
assert.deepEqual(
  first.calls.map((c) => c.name),
  ["sgym_exercises", "sgym_exercise_progress"]
)
assert.equal(first.calls[1].args.exerciseName, ref.name)
assert.equal(
  first.calls[1].args.exerciseId,
  ref.id,
  "Model-supplied IDs cannot override resolved IDs"
)
assert.deepEqual(first.mcp.references(), [ref])
const saved = await sealReferences(
  first.mcp.references(),
  "chat-1",
  endpoint,
  secret
)
const followup = fakeMcp(
  await openReferences(saved, "chat-1", endpoint, secret)
)
await followup.mcp.tools()
const fresh = await followup.mcp.call("sgym_exercise_progress", {
  exerciseName: ref.name,
  days: 92,
})
assert.deepEqual(
  followup.calls.map((c) => c.name),
  ["sgym_exercise_progress"],
  "Follow-ups reuse resolution, not old workout results"
)
assert.notEqual(
  fresh.data.history[0].sets[0].metrics.weightLb,
  result.data.history[0].sets[0].metrics.weightLb
)
await followup.mcp.call("sgym_log_session", {})
assert.deepEqual(
  followup.mcp.references(),
  [],
  "Writes invalidate saved references"
)
const defaults = fakeMcp(
  [],
  [
    { id: ref.id, exerciseName: ref.name, matchScore: 94, sessionCount: 20 },
    {
      id: "incline",
      exerciseName: "Incline Smith bench press",
      matchScore: 93,
      sessionCount: 10,
    },
  ]
)
const assumed = await defaults.mcp.call("sgym_exercise_progress", {
  exerciseName: "smith bench",
})
assert.equal(assumed.data.exercise.name, ref.name)
assert.equal(
  defaults.calls.length,
  2,
  "The base lift proceeds without a clarification turn"
)
assert(assumed.text.includes("assumption"))
const ambiguous = fakeMcp(
  [],
  [
    {
      id: "barbell",
      exerciseName: "Barbell Bench Press",
      matchScore: 90,
      sessionCount: 10,
    },
    {
      id: "dumbbell",
      exerciseName: "Dumbbell Bench Press",
      matchScore: 89,
      sessionCount: 5,
    },
  ]
)
const choice = await ambiguous.mcp.call("sgym_exercise_progress", {
  exerciseName: "bench",
})
assert.equal(choice.data.status, "multiple_matches")
assert.deepEqual(
  choice.data.results.map((r) => r.exercise.name),
  ["Barbell Bench Press", "Dumbbell Bench Press"]
)
assert.equal(
  ambiguous.calls.length,
  3,
  "Close variants are both fetched automatically"
)
assert.equal(ambiguous.mcp.references().length, 2)
const trained = fakeMcp(
  [],
  [
    {
      id: "unused",
      exerciseName: "Barbell Bench Press",
      matchScore: 90,
      sessionCount: 0,
    },
    {
      id: "used",
      exerciseName: "Dumbbell Bench Press",
      matchScore: 89,
      sessionCount: 5,
    },
  ]
)
assert.equal(
  (await trained.mcp.call("sgym_exercise_progress", { exerciseName: "bench" }))
    .data.exercise.name,
  "Dumbbell Bench Press"
)
const specific = fakeMcp(
  [],
  [
    { id: ref.id, exerciseName: ref.name, matchScore: 100 },
    {
      id: "incline",
      exerciseName: "Incline Smith bench press",
      matchScore: 99,
    },
  ]
)
assert.equal(
  (
    await specific.mcp.call("sgym_exercise_progress", {
      exerciseName: "Incline Smith bench press",
    })
  ).data.exercise.name,
  "Incline Smith bench press"
)
assert.equal(
  specific.calls.length,
  2,
  "Explicit variants override the base-lift default"
)
const qualified = fakeMcp(
  [],
  [
    { id: ref.id, exerciseName: ref.name, matchScore: 95, sessionCount: 20 },
    {
      id: "incline",
      exerciseName: "Incline Smith bench press",
      matchScore: 94,
      sessionCount: 5,
    },
  ]
)
assert.equal(
  (
    await qualified.mcp.call("sgym_exercise_progress", {
      exerciseName: "incline smith bench",
    })
  ).data.exercise.name,
  "Incline Smith bench press",
  "An explicit qualifier must never be replaced with the base exercise"
)
const weak = fakeMcp(
  [],
  [{ id: "unrelated", exerciseName: "Leg Press", matchScore: 40 }]
)
assert.equal(
  (await weak.mcp.call("sgym_exercise_progress", { exerciseName: "bench" }))
    .data.status,
  "not_found"
)
const partial = fakeMcp(
  [],
  [
    { id: "barbell", exerciseName: "Barbell Bench Press", matchScore: 90 },
    { id: "dumbbell", exerciseName: "Dumbbell Bench Press", matchScore: 89 },
  ]
)
const readPartial = partial.mcp.client.callTool
partial.mcp.client.callTool = async (call) => {
  if (
    call.name === "sgym_exercise_progress" &&
    call.arguments.exerciseName === "Dumbbell Bench Press"
  )
    throw new Error("Unavailable")
  return readPartial(call)
}
const partialResult = await partial.mcp.call("sgym_exercise_progress", {
  exerciseName: "bench",
})
assert.equal(partialResult.isError, false)
assert.equal(
  partialResult.data.results.length,
  1,
  "One failed variant must not discard the other chart"
)
assert.equal(
  partialResult.data.unavailable[0].exerciseName,
  "Dumbbell Bench Press"
)
const missing = fakeMcp([], [])
assert.equal(
  (
    await missing.mcp.call("sgym_exercise_progress", {
      exerciseName: "missing",
    })
  ).data.status,
  "not_found"
)

const legacy = fakeMcp([], undefined, "legacy-credential")
legacy.mcp.client.listTools = async () => ({
  tools: catalog.map((t) => ({
    ...t,
    inputSchema: { type: "object", properties: {} },
  })),
})
await legacy.mcp.tools()
await legacy.mcp.call("sgym_exercise_progress", { exerciseName: "smith bench" })
assert.equal(
  legacy.calls.at(-1).args.exerciseId,
  undefined,
  "Older deployments do not receive unsupported ID arguments"
)
assert.equal(legacy.calls.at(-1).args.exerciseName, ref.name)

// The client sends the latest context separately from model-visible messages.
const beforeClientFetch = globalThis.fetch
let submitted
const received = []
globalThis.fetch = async (_url, init) => {
  submitted = JSON.parse(init.body)
  return new Response(
    'data: {"type":"exercise-context","context":"new-context"}\n\ndata: {"type":"done"}\n\n'
  )
}
await streamChat(
  [
    { role: "assistant", content: "First", exerciseContext: "old-context" },
    {
      role: "assistant",
      content: "Second",
      exerciseContext: "latest-context",
      insights: [
        {
          id: "plan-context",
          insight: {
            kind: "session",
            data: {
              id: null,
              title: "Preview plan",
              startedAt: "2026-10-26T14:00:00Z",
              minutes: null,
              live: false,
              planned: true,
              preview: true,
              exercises: [
                {
                  name: "Bench Press",
                  icon: null,
                  exerciseType: null,
                  sets: [{ reps: 8, weightLb: 95, seconds: null, miles: null }],
                },
              ],
            },
          },
        },
      ],
    },
    { role: "user", content: "Show the same exercise" },
  ],
  "test",
  (event) => received.push(event),
  new AbortController().signal,
  "client-chat"
)
assert.equal(submitted.conversationId, "client-chat")
assert.equal(submitted.exerciseContext, "latest-context")
assert(submitted.messages[1].cards[0].includes('"preview":true'))
assert(
  submitted.messages[1].cards[0].includes("Bench Press"),
  "Plan details survive into follow-up requests"
)
assert(
  !submitted.messages[1].content.includes("Bench Press"),
  "Card data stays out of the reply text so the model cannot echo it"
)
assert(
  submitted.messages.every((message) => message.exerciseContext === undefined)
)
assert.equal(received[0].context, "new-context")
globalThis.fetch = beforeClientFetch

// Drive the actual agent loop with deterministic model streams and real MCP adapter logic.
const realFetch = globalThis.fetch
const options = {
  apiKey: "test",
  model: "test",
  messages: [{ role: "user", content: "Show my Smith bench progress" }],
  origin: "https://example.invalid",
  signal: new AbortController().signal,
}
const events = []
const modelBodies = []
const agentMcp = fakeMcp()
const toolTurn = (id, name, args) => ({
  tool_calls: [
    { index: 0, id, function: { name, arguments: JSON.stringify(args) } },
  ],
})
const progressTurn = toolTurn("progress", "sgym_exercise_progress", {
  exerciseName: "smith bench",
  days: 365,
})
// Each model turn plays the next scripted delta; anything after is the answer.
let modelScript = []
globalThis.fetch = async (_url, init) => {
  const body = JSON.parse(init.body)
  if (!body.stream)
    return Response.json({ choices: [{ message: { content: "[]" } }] })
  modelBodies.push(body)
  const delta = modelScript[modelBodies.length - 1] ?? {
    content: "Your chart is ready.",
  }
  return new Response(
    `data: ${JSON.stringify({ choices: [{ delta }] })}\n\ndata: [DONE]\n\n`
  )
}
// SGym is prepared before the model's first turn.
modelScript = [progressTurn]
let saves = 0
await runAgent({
  ...options,
  mcp: agentMcp.mcp,
  emit: (event) => events.push(event),
  saveReferences: async () => {
    saves++
  },
})
assert.equal(
  modelBodies.length,
  2,
  "Progress needs only a read turn and an answer turn"
)
assert(
  !modelBodies[0].tools.some((t) => t.function.name === "sgym_connect"),
  "The model does not need a separate connect step"
)
assert(
  modelBodies[0].tools.some(
    (t) => t.function.name === "sgym_exercise_progress"
  ),
  "The first turn can call SGym tools directly"
)
assert(
  events.some((e) => e.type === "chart"),
  "Combined reads still stream the chart"
)
assert.equal(saves, 1, "References are saved after the read batch")
assert.equal(modelBodies[1].messages.filter((m) => m.role === "tool").length, 1)
assert(
  modelBodies[1].tools.every((t) => t.readOnly === undefined),
  "Scheduler metadata is not sent to the model"
)
assert(
  modelBodies[0].messages[0].content.includes("Do not search first"),
  "SGym instructions are present on the first model turn"
)
assert(
  modelBodies[1].messages.some(
    (m) => m.role === "system" && m.content.includes("Do not search first")
  ),
  "Progress instructions reach the model before it picks a progress call"
)

modelBodies.length = 0
modelScript = [progressTurn]
const bundledEvents = []
const bundled = fakeMcp(
  [],
  [
    { id: "barbell", exerciseName: "Barbell Bench Press", matchScore: 90 },
    { id: "dumbbell", exerciseName: "Dumbbell Bench Press", matchScore: 89 },
  ]
)
await runAgent({
  ...options,
  mcp: bundled.mcp,
  emit: (event) => bundledEvents.push(event),
})
const bundledCharts = bundledEvents.filter((event) => event.type === "chart")
assert.equal(
  bundledCharts.length,
  2,
  "Both variants produce chart cards in the same model turn"
)
assert.notEqual(bundledCharts[0].id, bundledCharts[1].id)
assert.deepEqual(
  bundledCharts.map((event) => event.chart.exercise),
  ["Barbell Bench Press", "Dumbbell Bench Press"]
)
assert.equal(modelBodies.length, 2)
for (const chart of bundledCharts) {
  assert(
    modelBodies[1].messages.some(
      (message) =>
        message.role === "tool" &&
        message.content.includes(`[[card:${chart.id}]]`)
    ),
    "Every variant supplies its own exact placement marker to the model"
  )
}

// Plan previews use the session card without a connection or a write.
const proposedPlan = {
  title: "Upper body",
  comments: "Keep two reps in reserve.",
  exercises: [
    {
      exerciseName: "Bench Press",
      notes: "Rest 2 minutes.",
      sets: [{ reps: 8, weightLb: 95 }],
    },
  ],
}
assert.throws(() => workoutPlanFromArgs({ ...proposedPlan, exercises: [] }))
assert.throws(() =>
  workoutPlanFromArgs({
    ...proposedPlan,
    exercises: [{ exerciseName: "Bench Press", sets: [{}] }],
  })
)
modelBodies.length = 0
modelScript = [toolTurn("plan", "show_workout_plan", proposedPlan)]
const planEvents = []
await runAgent({
  ...options,
  messages: [{ role: "user", content: "Suggest an upper body plan" }],
  mcp: null,
  emit: (e) => planEvents.push(e),
})
const planCard = planEvents.find(
  (e) => e.type === "insight" && e.insight.kind === "session"
)
assert(
  planCard?.insight.data.preview,
  "The displayed plan is explicitly unsaved"
)
assert.equal(planCard.insight.data.exercises[0].notes, "Rest 2 minutes.")
assert(
  modelBodies[0].tools.some((t) => t.function.name === "show_workout_plan")
)
assert(
  modelBodies[1].messages.some(
    (m) => m.role === "tool" && m.content.includes("[[card:plan]]")
  )
)

// Previous-workout summaries resolve to full session details and a real card.
const previousSession = {
  id: "previous-session",
  title: "Monday strength",
  startedAt: "2026-10-19T14:00:00Z",
  endedAt: "2026-10-19T15:00:00Z",
  exercises: proposedPlan.exercises,
}
const summary = [
  { ...previousSession, exercises: [{ name: "Bench Press", setCount: 1 }] },
]
assert.equal(
  sessionCardFromResult("sgym_recent_sessions", summary),
  null,
  "Summaries without sets cannot fabricate a full card"
)
const savedPlan = sessionCardFromResult("sgym_plan_workout", {
  workout: { ...proposedPlan, id: "saved-plan", createdAt: Date.now() },
})
assert(savedPlan.planned && !savedPlan.preview)
assert.equal(savedPlan.notes, proposedPlan.comments)
modelBodies.length = 0
modelScript = [
  toolTurn("recent", "sgym_recent_sessions", { limit: 1 }),
  toolTurn("details", "sgym_session_details", {
    sessionId: previousSession.id,
  }),
]
const sessionCalls = []
const sessionEvents = []
await runAgent({
  ...options,
  messages: [{ role: "user", content: "Show my previous session info" }],
  mcp: {
    references: () => [],
    isReadOnly: () => true,
    tools: async () =>
      ["sgym_recent_sessions", "sgym_session_details"].map((name) => ({
        type: "function",
        function: { name, parameters: { type: "object" } },
      })),
    call: async (name, args) => {
      sessionCalls.push({ name, args })
      const data = name === "sgym_recent_sessions" ? summary : previousSession
      return { data, text: JSON.stringify(data), isError: false }
    },
  },
  emit: (e) => sessionEvents.push(e),
})
assert.deepEqual(
  sessionCalls.map((c) => c.name),
  ["sgym_recent_sessions", "sgym_session_details"]
)
assert.equal(sessionCalls[1].args.sessionId, previousSession.id)
const sessionCard = sessionEvents.find(
  (e) => e.type === "insight" && e.insight.kind === "session"
)
assert.equal(sessionCard.insight.data.exercises[0].sets[0].reps, 8)
assert.equal(sessionCard.insight.data.minutes, 60)
assert(
  modelBodies[0].tools.some((t) => t.function.name === "sgym_session_details")
)
assert(
  modelBodies[2].messages.some(
    (m) => m.role === "tool" && m.content.includes("[[card:details]]")
  )
)

// Exercise worker request/SSE plumbing and cross-request signature validation.
const originalTools = SgymMcp.prototype.tools
const originalCall = SgymMcp.prototype.call
const originalClose = SgymMcp.prototype.close
const workerRefs = []
SgymMcp.prototype.tools = async function () {
  workerRefs.push(this.references())
  return [
    {
      type: "function",
      function: { name: "sgym_exercise_progress", parameters: {} },
    },
  ]
}
SgymMcp.prototype.call = async function () {
  this.exercises = [ref]
  return { text: JSON.stringify(progress()), data: progress(), isError: false }
}
SgymMcp.prototype.close = async () => {}
async function workerRequest(conversationId, context) {
  let turn = 0
  globalThis.fetch = async (_url, init) => {
    const body = JSON.parse(init.body)
    if (body?.path === "coachModels:listAllowed") {
      return Response.json({
        status: "success",
        value: [{ id: "openai/gpt-6-luna", label: "GPT-6 Luna" }],
      })
    }
    if (!body.stream)
      return Response.json({ choices: [{ message: { content: "[]" } }] })
    // Read progress directly, then answer.
    const delta = [
      toolTurn("read", "sgym_exercise_progress", {
        exerciseName: "smith bench",
      }),
    ][turn++] ?? { content: "Done" }
    return new Response(
      `data: ${JSON.stringify({ choices: [{ delta }] })}\n\ndata: [DONE]\n\n`
    )
  }
  const tasks = []
  const response = await worker.fetch(
    new Request("https://example.invalid/api/chat", {
      method: "POST",
      body: JSON.stringify({
        messages: options.messages,
        conversationId,
        exerciseContext: context,
      }),
    }),
    {
      OPENROUTER_API_KEY: "test",
      SGYM_MCP_URL: endpoint,
      SGYM_MCP_TOKEN: secret,
    },
    { waitUntil: (p) => tasks.push(p) }
  )
  const stream = await response.text()
  await Promise.all(tasks)
  return stream
    .split("\n")
    .filter((line) => line.startsWith("data: "))
    .map((line) => JSON.parse(line.slice(6)))
}
const workerEvents = await workerRequest("worker-chat")
// Context is re-sealed after the read; the follow-up sends that context.
const contextEvent = workerEvents.findLast((e) => e.type === "exercise-context")
assert(contextEvent?.context)
await workerRequest("worker-chat", contextEvent.context)
assert.deepEqual(workerRefs.at(-1), [ref])
await workerRequest("different-chat", contextEvent.context)
assert.deepEqual(workerRefs.at(-1), [])
assert(
  workerEvents.findIndex((e) => e.type === "exercise-context") <
    workerEvents.findIndex((e) => e.type === "settled")
)
SgymMcp.prototype.tools = originalTools
SgymMcp.prototype.call = originalCall
SgymMcp.prototype.close = originalClose
let initialized = 0
let called = 0
globalThis.fetch = async (_url, init) => {
  const body = JSON.parse(init.body)
  if (body.method === "initialize") {
    initialized++
    await new Promise((resolve) => setTimeout(resolve, 5))
    return Response.json({
      jsonrpc: "2.0",
      id: body.id,
      result: {
        protocolVersion: "2025-03-26",
        capabilities: { tools: {} },
        serverInfo: { name: "test", version: "1.0" },
      },
    })
  }
  if (!body.id) return new Response(null, { status: 202 })
  called++
  return Response.json({
    jsonrpc: "2.0",
    id: body.id,
    result: { content: [{ type: "text", text: "{}" }] },
  })
}
const concurrent = new SgymMcp(endpoint, "concurrent-test")
await Promise.all([
  concurrent.preconnect(),
  concurrent.call("sgym_training_load", {}),
  concurrent.call("sgym_weekly_focus", {}),
])
assert.equal(initialized, 1, "Concurrent first reads share one MCP handshake")
assert.equal(called, 2)
await concurrent.close()
const closingDuringHandshake = new SgymMcp(endpoint, "closing-test")
const pendingHandshake = closingDuringHandshake.preconnect()
await closingDuringHandshake.close()
await pendingHandshake
assert.equal(closingDuringHandshake.client, null, "Closing waits for an in-flight handshake")
globalThis.fetch = realFetch
console.log(
  "Chat first-pass regression passed: combined progress, ambiguous names, fresh follow-ups, signed context isolation/expiry, bounded parallel reads, ordered writes, chart events, and worker SSE round-trip."
)
