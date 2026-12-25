import { Client } from "@modelcontextprotocol/sdk/client/index.js"
import { StreamableHTTPClientTransport } from "@modelcontextprotocol/sdk/client/streamableHttp.js"
import type { Tool } from "@modelcontextprotocol/sdk/types.js"
import { CfWorkerJsonSchemaValidator } from "@modelcontextprotocol/sdk/validation/cfworker-provider.js"

import {
  exerciseKey,
  rememberExercise,
  type ExerciseReference,
} from "./exercise-references"

const MAX_RESULT_CHARS = 24_000
const TOOLS_TTL_MS = 5 * 60 * 1000
const MAX_CATALOG_TICKET_CHARS = 300_000
const encoder = new TextEncoder()

/** OpenAI-style function tool, which is what OpenRouter takes. */
export type FunctionTool = {
  type: "function"
  function: { name: string; description?: string; parameters: unknown }
  /** Scheduling metadata; never sent as part of the model tool schema. */
  readOnly?: boolean
}

// The tool list rarely changes, so keep it across requests on the same
// isolate and only connect when a tool is actually called.
let cachedTools: { tools: FunctionTool[]; at: number; scope: string } | null =
  null

function encodeTicket(bytes: Uint8Array) {
  let binary = ""
  for (let i = 0; i < bytes.length; i += 8192)
    binary += String.fromCharCode(...bytes.subarray(i, i + 8192))
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
}

function decodeTicket(value: string) {
  return Uint8Array.from(
    atob(value.replace(/-/g, "+").replace(/_/g, "/")),
    (c) => c.charCodeAt(0)
  )
}

function catalogSigningKey(secret: string) {
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(`sgym-chat/tool-catalog/v1\0${secret}`),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  )
}

/** The browser can carry catalog metadata between Worker instances, never credentials or workout data. */
export async function sealToolCatalog(
  tools: FunctionTool[],
  url: string,
  secret: string
) {
  const expiresAt = Math.min(
    Date.now() + TOOLS_TTL_MS,
    cachedTools?.tools === tools ? cachedTools.at + TOOLS_TTL_MS : Infinity
  )
  const payload = encodeTicket(
    encoder.encode(JSON.stringify({ v: 1, url, expiresAt, tools }))
  )
  if (payload.length + 90 > MAX_CATALOG_TICKET_CHARS)
    throw new Error("Tool catalog is too large to prefetch")
  const signature = await crypto.subtle.sign(
    "HMAC",
    await catalogSigningKey(secret),
    encoder.encode(payload)
  )
  return {
    catalogTicket: `${payload}.${encodeTicket(new Uint8Array(signature))}`,
    expiresAt,
  }
}

/** Reject altered, expired, cross-deployment, or cross-credential catalogs. */
export async function openToolCatalog(
  ticket: unknown,
  url: string,
  secret: string
): Promise<FunctionTool[] | null> {
  if (typeof ticket !== "string" || ticket.length > MAX_CATALOG_TICKET_CHARS)
    return null
  try {
    const [payload, signature, extra] = ticket.split(".")
    if (
      !payload ||
      !signature ||
      extra !== undefined ||
      !(await crypto.subtle.verify(
        "HMAC",
        await catalogSigningKey(secret),
        decodeTicket(signature),
        encoder.encode(payload)
      ))
    )
      return null
    const parsed = JSON.parse(new TextDecoder().decode(decodeTicket(payload)))
    if (
      parsed.v !== 1 ||
      parsed.url !== url ||
      !Number.isFinite(parsed.expiresAt) ||
      parsed.expiresAt <= Date.now() ||
      parsed.expiresAt > Date.now() + TOOLS_TTL_MS ||
      !Array.isArray(parsed.tools) ||
      !parsed.tools.every(
        (tool: FunctionTool) =>
          tool?.type === "function" && typeof tool.function?.name === "string"
      )
    )
      return null
    return parsed.tools
  } catch {
    return null
  }
}

/** One SGym MCP connection for the length of a chat request. */
export class SgymMcp {
  private client: Client | null = null
  private connecting: Promise<Client> | null = null
  private readTools = new Set<string>()
  private resolvedNames = new Map<string, ExerciseReference>()
  private supportsProgressId = false
  private exercises: ExerciseReference[]

  constructor(
    private url: string,
    private token: string,
    references: ExerciseReference[] = [],
    private prefetchedTools: FunctionTool[] | null = null
  ) {
    this.exercises = references
  }

  /** Names from prior successful progress reads, in chronological order. */
  references() {
    return this.exercises
  }

  /** Only catalog-declared read tools may run concurrently. Unknown tools serialize. */
  isReadOnly(name: string) {
    return this.readTools.has(name)
  }

  private async connect(): Promise<Client> {
    if (this.client) return this.client
    if (this.connecting) return this.connecting
    this.connecting = this.openConnection()
    try {
      return await this.connecting
    } finally {
      this.connecting = null
    }
  }

  private async openConnection(): Promise<Client> {
    // The default validator (Ajv) compiles schemas with `new Function`,
    // which Workers don't allow.
    const client = new Client(
      { name: "sgym-chat", version: "0.1.0" },
      { jsonSchemaValidator: new CfWorkerJsonSchemaValidator() }
    )
    try {
      await client.connect(
        new StreamableHTTPClientTransport(new URL(this.url), {
          requestInit: { headers: { Authorization: `Bearer ${this.token}` } },
        })
      )
    } catch (err) {
      await client.close().catch(() => {})
      throw err
    }
    this.client = client
    return client
  }

  async tools(minValidityMs = 0): Promise<FunctionTool[]> {
    if (this.prefetchedTools) {
      this.configureTools(this.prefetchedTools)
      return this.prefetchedTools
    }
    const digest = await crypto.subtle.digest(
      "SHA-256",
      new TextEncoder().encode(`${this.url}\0${this.token}`)
    )
    const scope = Array.from(new Uint8Array(digest), (b) =>
      b.toString(16).padStart(2, "0")
    ).join("")
    if (
      cachedTools?.scope === scope &&
      Date.now() - cachedTools.at < TOOLS_TTL_MS - minValidityMs
    ) {
      this.configureTools(cachedTools.tools)
      return cachedTools.tools
    }
    const client = await this.connect()
    const { tools } = await client.listTools()
    const converted = tools.map(toFunctionTool)
    this.configureTools(converted)
    cachedTools = { tools: converted, at: Date.now(), scope }
    return converted
  }

  /** Start the request-local handshake while the model decides whether to use a tool. */
  async preconnect() {
    await this.connect()
  }

  private configureTools(tools: FunctionTool[]) {
    this.readTools = new Set(
      tools.filter((t) => t.readOnly).map((t) => t.function.name)
    )
    const progress = tools.find(
      (t) => t.function.name === "sgym_exercise_progress"
    )
    const schema = progress?.function.parameters as
      { properties?: Record<string, unknown> } | undefined
    this.supportsProgressId = schema?.properties?.exerciseId !== undefined
  }

  /** Runs a tool and returns its result as text for the model. */
  async call(
    name: string,
    args: Record<string, unknown>
  ): Promise<{ text: string; isError: boolean; data: unknown }> {
    if (name === "sgym_exercise_progress") return this.progress(args)
    const result = await this.rawCall(name, args)
    if (!result.isError && name === "sgym_exercises")
      this.captureNames(result.data)
    if (!result.isError && !this.isReadOnly(name)) {
      this.exercises = []
      this.resolvedNames.clear()
    }
    return result
  }

  private captureNames(data: unknown) {
    if (!Array.isArray(data)) return
    const counts = new Map<string, number>()
    for (const row of data) {
      if (typeof row?.exerciseName !== "string" || typeof row.id !== "string")
        continue
      const key = exerciseKey(row.exerciseName)
      counts.set(key, (counts.get(key) ?? 0) + 1)
      if (counts.get(key) === 1)
        this.resolvedNames.set(key, { id: row.id, name: row.exerciseName })
      else this.resolvedNames.delete(key)
    }
  }

  private async progress(args: Record<string, unknown>) {
    const requested =
      typeof args.exerciseName === "string" ? args.exerciseName.trim() : ""
    if (!requested)
      return {
        text: "Error: exerciseName is required.",
        isError: true,
        data: null,
      }
    const key = exerciseKey(requested)
    const known = this.exercises.filter((ref) => exerciseKey(ref.name) === key)
    let reference =
      known.find((ref) => ref.id === args.exerciseId) ??
      (known.length === 1 ? known[0] : this.resolvedNames.get(key))
    if (!reference) {
      const matches = await this.rawCall("sgym_exercises", {
        search: requested,
        limit: 5,
      })
      if (matches.isError) return matches
      const rows = Array.isArray(matches.data)
        ? matches.data.filter((r) => typeof r?.exerciseName === "string")
        : []
      const exact = rows.filter((r) => exerciseKey(r.exerciseName) === key)
      const topScore = Number(rows[0]?.matchScore ?? 0)
      let candidates = exact.length
        ? exact
        : rows.filter(
            (r) =>
              Number(r.matchScore) >= 75 &&
              topScore - Number(r.matchScore) <= 12
          )
      if (!exact.length) {
        const requestedWords = key.split(" ")
        const covering = candidates.filter((candidate) => {
          const words = new Set(exerciseKey(candidate.exerciseName).split(" "))
          return requestedWords.every((word) => words.has(word))
        })
        if (covering.length) candidates = covering
      }
      const trained = candidates.filter((r) => Number(r.sessionCount) > 0)
      if (!exact.length && trained.length) candidates = trained
      // A base lift such as "Smith Bench Press" is a clearer default than
      // its qualified variants when the user hasn't supplied a qualifier.
      const base =
        !exact.length &&
        candidates.find((candidate) => {
          const words = exerciseKey(candidate.exerciseName).split(" ")
          return (
            Number(candidate.matchScore) >= 85 &&
            candidates.every((other) => {
              const otherWords = new Set(
                exerciseKey(other.exerciseName).split(" ")
              )
              return words.every((word) => otherWords.has(word))
            })
          )
        })
      const selected = (base ? [base] : candidates)
        .slice(0, 2)
        .filter((r) => typeof r.id === "string")
        .map((r) => ({ id: r.id, name: r.exerciseName as string }))
      if (!selected.length) {
        const data = {
          status: "not_found",
          requestedExercise: requested,
          candidates: rows.map((r) => ({
            exerciseName: r.exerciseName,
            matchScore: r.matchScore,
          })),
          instruction:
            "No close exercise match was found. Explain that no matching history could be retrieved; do not invent progress.",
        }
        return { text: JSON.stringify(data), isError: false, data }
      }
      if (selected.length > 1) {
        const reads = await Promise.all(
          selected.map(async (ref) => {
            try {
              return await this.readProgress(ref, args)
            } catch (error) {
              return {
                text:
                  error instanceof Error
                    ? error.message
                    : "Could not load progress",
                isError: true,
                data: null,
              }
            }
          })
        )
        const data = {
          status: "multiple_matches",
          requestedExercise: requested,
          results: reads
            .filter((read) => !read.isError && read.data != null)
            .map((read) => read.data),
          unavailable: reads.flatMap((read, i) =>
            read.isError || read.data == null
              ? [
                  {
                    exerciseName: selected[i].name,
                    reason: read.isError ? read.text : "No progress available",
                  },
                ]
              : []
          ),
          instruction:
            "The app renders available histories as separate progress charts. Briefly identify the variants shown and give a takeaway; mention any unavailable variant. Do not ask the user to choose before showing available progress.",
        }
        const text = JSON.stringify(data)
        return {
          text:
            text.length > MAX_RESULT_CHARS
              ? `${text.slice(0, MAX_RESULT_CHARS)}\n[truncated]`
              : text,
          isError: reads.every((read) => read.isError),
          data,
        }
      }
      reference = selected[0]
      const result = await this.readProgress(reference, args)
      if (!result.isError && exerciseKey(reference.name) !== key) {
        result.text += `\n\n(Resolved the request to ${JSON.stringify(reference.name)}. Use this exercise as the assumption and proceed with the available history; do not stop to ask for confirmation.)`
      }
      return result
    }
    return this.readProgress(reference, args)
  }

  private async readProgress(
    reference: ExerciseReference,
    args: Record<string, unknown>
  ) {
    // Only use IDs returned by tools or verified context, never an unverified model hint.
    const rest = { ...args }
    delete rest.exerciseId
    const result = await this.rawCall("sgym_exercise_progress", {
      ...rest,
      exerciseName: reference.name,
      ...(this.supportsProgressId ? { exerciseId: reference.id } : {}),
    })
    if (!result.isError && result.data && typeof result.data === "object") {
      const exercise = (result.data as { exercise?: ExerciseReference })
        .exercise
      if (exercise) this.exercises = rememberExercise(this.exercises, exercise)
    } else if (!result.isError && result.data === null) {
      this.exercises = this.exercises.filter((ref) => ref.id !== reference.id)
      this.resolvedNames.delete(exerciseKey(reference.name))
    }
    return result
  }

  private async rawCall(name: string, args: Record<string, unknown>) {
    const client = await this.connect()
    const result = await client.callTool({ name, arguments: args })
    const parts = Array.isArray(result.content) ? result.content : []
    let text = parts
      .map((part) =>
        part && typeof part === "object" && part.type === "text"
          ? String(part.text)
          : ""
      )
      .filter(Boolean)
      .join("\n")
    if (!text && result.structuredContent !== undefined) {
      text = JSON.stringify(result.structuredContent)
    }
    // Parse before cutting the text short: charts need the whole result.
    const data = result.structuredContent ?? parseJson(text)
    if (text.length > MAX_RESULT_CHARS) {
      text = `${text.slice(0, MAX_RESULT_CHARS)}\n[truncated]`
    }
    return {
      text: text || "(no output)",
      isError: result.isError === true,
      data,
    }
  }

  /**
   * Runs a tool and returns its full parsed result, for code that reads the
   * data itself. Throws when the tool reports an error.
   */
  async data(name: string, args: Record<string, unknown>): Promise<unknown> {
    const client = await this.connect()
    const result = await client.callTool({ name, arguments: args })
    const parts = Array.isArray(result.content) ? result.content : []
    const text = parts
      .map((part) =>
        part && typeof part === "object" && part.type === "text"
          ? String(part.text)
          : ""
      )
      .join("")
    if (result.isError === true) {
      throw new Error(text.slice(0, 200) || `${name} failed`)
    }
    return result.structuredContent ?? parseJson(text)
  }

  async close() {
    if (this.connecting) await this.connecting.catch(() => {})
    await this.client?.close().catch(() => {})
    this.client = null
  }
}

function toFunctionTool(tool: Tool): FunctionTool {
  return {
    type: "function",
    readOnly: tool.annotations?.readOnlyHint === true,
    function: {
      name: tool.name,
      description:
        tool.name === "sgym_exercise_progress"
          ? `${tool.description ?? ""} Pass the user's exercise wording directly; this tool resolves names and fetches progress together. Do not call sgym_exercises first. For close variants, prefer a clear base exercise or return progress for both; do not block on a clarification question.`
          : tool.description,
      parameters: tool.inputSchema,
    },
  }
}

function parseJson(text: string): unknown {
  try {
    return JSON.parse(text)
  } catch {
    return undefined
  }
}
