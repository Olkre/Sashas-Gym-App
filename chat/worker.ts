// Serves the built app and handles /api/chat: it calls OpenRouter with the
// key and runs SGym MCP tools, so neither secret reaches the browser.

import { runAgent, UpstreamError } from "./server/agent"
import { openToolCatalog, sealToolCatalog, SgymMcp } from "./server/mcp"
import { openReferences, sealReferences } from "./server/exercise-references"
import type { ChatEvent } from "./src/lib/sse"
import { isCustomModelId, type ChatModelOption } from "./src/lib/models"

const MAX_MESSAGES = 50
const MAX_CHARS = 32_000

interface Env {
  ASSETS: Fetcher
  OPENROUTER_API_KEY?: string
  /** Personal access token from the SGym app. Without it, chat has no tools. */
  SGYM_MCP_TOKEN?: string
  SGYM_MCP_URL: string
  /** Optional account allowed to use model IDs outside the catalog. */
  SGYM_CUSTOM_MODEL_EMAIL?: string
}

async function loadModels(env: Env): Promise<ChatModelOption[]> {
  const deployment = new URL(env.SGYM_MCP_URL)
  deployment.hostname = deployment.hostname.replace(/\.convex\.site$/, ".convex.cloud")
  deployment.pathname = "/api/query"
  deployment.search = ""
  const response = await fetch(deployment.toString(), {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ path: "coachModels:listAllowed", args: {}, format: "json" }),
    signal: AbortSignal.timeout(10000),
  })
  if (!response.ok) throw new Error("Model catalog unavailable")
  const result = await response.json() as { status?: string; value?: unknown }
  if (result.status !== "success" || !Array.isArray(result.value) ||
      !result.value.every((item: unknown) => item && typeof item === "object" &&
        typeof (item as ChatModelOption).id === "string" && typeof (item as ChatModelOption).label === "string")) {
    throw new Error("Invalid model catalog")
  }
  return result.value as ChatModelOption[]
}

const ownerCache = new Map<string, { allowed: boolean; expires: number }>()

/** Asks SGym who the configured token belongs to, cached briefly per isolate. */
async function canUseCustomModels(env: Env): Promise<boolean> {
  const token = env.SGYM_MCP_TOKEN
  const ownerEmail = env.SGYM_CUSTOM_MODEL_EMAIL?.trim().toLowerCase()
  if (!token || !ownerEmail) return false
  const cacheKey = `${ownerEmail}:${token}`
  const cached = ownerCache.get(cacheKey)
  if (cached && cached.expires > Date.now()) return cached.allowed
  const mcp = new SgymMcp(env.SGYM_MCP_URL, token, [])
  try {
    const result = (await mcp.data("sgym_whoami", {})) as {
      claims?: { email?: unknown }
    } | null
    const email = result?.claims?.email
    const allowed =
      typeof email === "string" &&
      email.trim().toLowerCase() === ownerEmail
    ownerCache.set(cacheKey, { allowed, expires: Date.now() + 5 * 60_000 })
    return allowed
  } catch {
    return false
  } finally {
    await mcp.close()
  }
}

type ChatMessage = {
  role: "user" | "assistant"
  content: string
  image?: string
  cards?: string[]
}

function isChatMessage(value: unknown): value is ChatMessage {
  if (!value || typeof value !== "object") return false
  const m = value as Record<string, unknown>
  return (
    (m.role === "user" || m.role === "assistant") &&
    typeof m.content === "string" &&
    (m.image === undefined ||
      (m.role === "user" &&
        typeof m.image === "string" &&
        /^data:image\/(?:png|jpeg|webp|gif);base64,/.test(m.image) &&
        m.image.length <= 7_000_000)) &&
    (m.cards === undefined ||
      (m.role === "assistant" &&
        Array.isArray(m.cards) &&
        m.cards.length <= 4 &&
        m.cards.every((c) => typeof c === "string" && c.length <= 20_000)))
  )
}

async function handleChat(
  request: Request,
  env: Env,
  ctx: ExecutionContext
): Promise<Response> {
  if (request.method !== "POST")
    return new Response("Method not allowed", { status: 405 })
  if (!env.OPENROUTER_API_KEY) {
    return Response.json(
      { error: "OPENROUTER_API_KEY is not set" },
      { status: 500 }
    )
  }

  let messages: ChatMessage[]
  let model: string
  let allowedModels: ChatModelOption[]
  try {
    allowedModels = await loadModels(env)
  } catch {
    return Response.json({ error: "Model catalog unavailable. Please try again." }, { status: 503 })
  }
  if (!allowedModels.length) return Response.json({ error: "No models are enabled." }, { status: 503 })
  model = allowedModels[0].id
  let timeZone: string | undefined
  let conversationId: string | undefined
  let exerciseContext: unknown
  let catalogTicket: unknown
  try {
    const body = (await request.json()) as {
      messages?: unknown
      model?: unknown
      timeZone?: unknown
      conversationId?: unknown
      exerciseContext?: unknown
      catalogTicket?: unknown
    }
    if (!Array.isArray(body.messages) || !body.messages.every(isChatMessage))
      throw new Error()
    messages = body.messages
      .slice(-MAX_MESSAGES)
      .map(({ role, content, image, cards }) => ({
        role,
        content,
        ...(image ? { image } : {}),
        ...(cards?.length ? { cards } : {}),
      }))
    if (body.model !== undefined) {
      if (typeof body.model !== "string") throw new Error()
      if (!allowedModels.some((item) => item.id === body.model)) {
        if (!isCustomModelId(body.model) || !(await canUseCustomModels(env))) {
          return Response.json(
            { error: "That model isn't available." },
            { status: 403 }
          )
        }
      }
      model = body.model
    }
    if (body.conversationId !== undefined) {
      if (
        typeof body.conversationId !== "string" ||
        !/^[\w-]{1,100}$/.test(body.conversationId)
      )
        throw new Error()
      conversationId = body.conversationId
    }
    exerciseContext = body.exerciseContext
    catalogTicket = body.catalogTicket
    if (typeof body.timeZone === "string" && body.timeZone.length <= 64) {
      timeZone = body.timeZone
    }
  } catch {
    return Response.json(
      {
        error: "Expected { messages: [{ role, content }], model?, timeZone? }",
      },
      { status: 400 }
    )
  }
  if (
    messages.reduce(
      (n, m) =>
        n +
        m.content.length +
        (m.cards ?? []).reduce((c, x) => c + x.length, 0),
      0
    ) > MAX_CHARS
  ) {
    return Response.json({ error: "Conversation is too long" }, { status: 413 })
  }

  const apiKey = env.OPENROUTER_API_KEY
  const prefetchedTools = env.SGYM_MCP_TOKEN
    ? await openToolCatalog(catalogTicket, env.SGYM_MCP_URL, env.SGYM_MCP_TOKEN)
    : null
  const mcp = env.SGYM_MCP_TOKEN
    ? new SgymMcp(
        env.SGYM_MCP_URL,
        env.SGYM_MCP_TOKEN,
        conversationId
          ? await openReferences(
              exerciseContext,
              conversationId,
              env.SGYM_MCP_URL,
              env.SGYM_MCP_TOKEN
            )
          : [],
        prefetchedTools
      )
    : null
  const { readable, writable } = new TransformStream<Uint8Array>()
  const writer = writable.getWriter()
  const encoder = new TextEncoder()
  const emit = (event: ChatEvent) => {
    writer
      .write(encoder.encode(`data: ${JSON.stringify(event)}\n\n`))
      .catch(() => {})
  }

  // Stream events to the page as the reply is produced.
  const run = async () => {
    try {
      if (mcp && prefetchedTools) void mcp.preconnect().catch(() => {})
      await runAgent({
        apiKey,
        model,
        messages,
        timeZone,
        mcp,
        origin: new URL(request.url).origin,
        signal: request.signal,
        emit,
        saveReferences: async () => {
          if (!mcp || !conversationId || !env.SGYM_MCP_TOKEN) return
          const context = await sealReferences(
            mcp.references(),
            conversationId,
            env.SGYM_MCP_URL,
            env.SGYM_MCP_TOKEN
          )
          emit({ type: "exercise-context", context })
        },
      })
    } catch (err) {
      if (!request.signal.aborted) {
        emit({ type: "error", message: errorMessage(err) })
      }
    } finally {
      emit({ type: "done" })
      await mcp?.close()
      await writer.close().catch(() => {})
    }
  }
  ctx.waitUntil(run())

  return new Response(readable, {
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
    },
  })
}

/** Prepares only the tool schema, without fetching personal workout data. */
async function handleWarm(request: Request, env: Env): Promise<Response> {
  if (request.method !== "POST")
    return new Response("Method not allowed", { status: 405 })
  if (!env.SGYM_MCP_TOKEN) return new Response(null, { status: 204 })
  const mcp = new SgymMcp(env.SGYM_MCP_URL, env.SGYM_MCP_TOKEN)
  try {
    const tools = await mcp.tools(60_000)
    return Response.json(
      await sealToolCatalog(tools, env.SGYM_MCP_URL, env.SGYM_MCP_TOKEN),
      { headers: { "Cache-Control": "no-store" } }
    )
  } catch {
    return Response.json(
      { error: "SGym is temporarily unavailable" },
      { status: 503, headers: { "Cache-Control": "no-store" } }
    )
  } finally {
    await mcp.close()
  }
}

function errorMessage(err: unknown) {
  if (err instanceof UpstreamError) {
    try {
      const body = JSON.parse(err.detail) as { error?: { message?: string } }
      if (body.error?.message) return `${err.message}: ${body.error.message}`
    } catch {
      // Not JSON; fall through.
    }
    return err.message
  }
  if (err instanceof TypeError) return "Could not reach OpenRouter"
  return err instanceof Error ? err.message : String(err)
}

type ExerciseHit = { name: string; exerciseType: string | null }

/** Exercise names for the plan editor's picker. Names and types only. */
async function handleExercises(request: Request, env: Env): Promise<Response> {
  if (request.method !== "GET")
    return new Response("Method not allowed", { status: 405 })
  if (!env.SGYM_MCP_TOKEN) return Response.json([], { status: 200 })
  const q = (new URL(request.url).searchParams.get("q") ?? "").slice(0, 80)
  const mcp = new SgymMcp(env.SGYM_MCP_URL, env.SGYM_MCP_TOKEN)
  try {
    const raw = await mcp.data("sgym_exercises", {
      ...(q.trim() ? { search: q.trim() } : {}),
      limit: 8,
    })
    const hits: ExerciseHit[] = (Array.isArray(raw) ? raw : []).flatMap(
      (e: unknown) => {
        const x = e as { exerciseName?: unknown; name?: unknown; exerciseType?: unknown }
        const name = typeof x.exerciseName === "string" ? x.exerciseName : x.name
        return typeof name === "string" && name.trim()
          ? [{ name, exerciseType: typeof x.exerciseType === "string" ? x.exerciseType : null }]
          : []
      }
    )
    return Response.json(hits, { headers: { "Cache-Control": "no-store" } })
  } catch {
    return Response.json(
      { error: "SGym is temporarily unavailable" },
      { status: 503, headers: { "Cache-Control": "no-store" } }
    )
  } finally {
    await mcp.close()
  }
}

function handleExerciseIcon(request: Request, env: Env): Response {
  if (request.method !== "GET")
    return new Response("Method not allowed", { status: 405 })
  const id = new URL(request.url).searchParams.get("id")
  if (!id || id.length > 128) return new Response("Not found", { status: 404 })

  const endpoint = new URL(env.SGYM_MCP_URL)
  endpoint.pathname = "/exercise-icon"
  endpoint.search = new URLSearchParams({ id }).toString()
  return Response.redirect(endpoint.toString(), 302)
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url)
    if (url.pathname === "/api/models") {
      if (request.method !== "GET") return new Response("Method not allowed", { status: 405 })
      try {
        const [models, custom] = await Promise.all([loadModels(env), canUseCustomModels(env)])
        return Response.json(models, {
          headers: {
            "Cache-Control": "no-store",
            ...(custom ? { "X-Custom-Models": "allowed" } : {}),
          },
        })
      }
      catch { return Response.json({ error: "Model catalog unavailable" }, { status: 503 }) }
    }
    if (url.pathname === "/api/chat") return handleChat(request, env, ctx)
    if (url.pathname === "/api/chat/warm") return handleWarm(request, env)
    if (url.pathname === "/api/exercise-icon")
      return handleExerciseIcon(request, env)
    if (url.pathname === "/api/chat/exercises")
      return handleExercises(request, env)
    return env.ASSETS.fetch(request)
  },
} satisfies ExportedHandler<Env>
