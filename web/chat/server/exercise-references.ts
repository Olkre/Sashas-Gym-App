export type ExerciseReference = { id: string; name: string }

const MAX_REFERENCES = 12
const MAX_CONTEXT_CHARS = 8_192
const CONTEXT_TTL_MS = 24 * 60 * 60 * 1000
const encoder = new TextEncoder()

/** Normalizes exercise labels for reference matching, without inventing aliases. */
export function exerciseKey(name: string) {
  return name
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim()
}

function validReference(value: unknown): value is ExerciseReference {
  if (!value || typeof value !== "object") return false
  const ref = value as Partial<ExerciseReference>
  return (
    typeof ref.id === "string" &&
    ref.id.length > 0 &&
    ref.id.length <= 128 &&
    typeof ref.name === "string" &&
    ref.name.length > 0 &&
    ref.name.length <= 160
  )
}

function encode(bytes: Uint8Array) {
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "")
}

function decode(value: string) {
  return Uint8Array.from(
    atob(value.replace(/-/g, "+").replace(/_/g, "/")),
    (c) => c.charCodeAt(0)
  )
}

function signingKey(secret: string) {
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(`sgym-chat/exercise-references/v1\0${secret}`),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  )
}

/** Keeps recent server-resolved exercises; this never caches their workout data. */
export function rememberExercise(
  refs: ExerciseReference[],
  ref: ExerciseReference
) {
  if (!validReference(ref)) return refs
  return [...refs.filter((r) => r.id !== ref.id), ref].slice(-MAX_REFERENCES)
}

/** Signs reference hints for one conversation and MCP credential/deployment. */
export async function sealReferences(
  exercises: ExerciseReference[],
  conversationId: string,
  url: string,
  secret: string
) {
  const kept = exercises.filter(validReference).slice(-MAX_REFERENCES)
  const expiresAt = Date.now() + CONTEXT_TTL_MS
  let payload: string
  do {
    payload = encode(
      encoder.encode(
        JSON.stringify({
          v: 1,
          conversationId,
          url,
          expiresAt,
          exercises: kept,
        })
      )
    )
    if (payload.length + 90 <= MAX_CONTEXT_CHARS) break
    kept.shift()
  } while (kept.length)

  const signature = await crypto.subtle.sign(
    "HMAC",
    await signingKey(secret),
    encoder.encode(payload)
  )
  return `${payload}.${encode(new Uint8Array(signature))}`
}

/** Rejects tampered, expired, cross-chat, or cross-credential reference hints. */
export async function openReferences(
  token: unknown,
  conversationId: string,
  url: string,
  secret: string
): Promise<ExerciseReference[]> {
  if (typeof token !== "string" || token.length > MAX_CONTEXT_CHARS) return []
  try {
    const [payload, signature, extra] = token.split(".")
    if (!payload || !signature || extra !== undefined) return []
    if (
      !(await crypto.subtle.verify(
        "HMAC",
        await signingKey(secret),
        decode(signature),
        encoder.encode(payload)
      ))
    )
      return []
    const parsed = JSON.parse(new TextDecoder().decode(decode(payload)))
    if (
      parsed.v !== 1 ||
      parsed.conversationId !== conversationId ||
      parsed.url !== url ||
      !Number.isFinite(parsed.expiresAt) ||
      parsed.expiresAt <= Date.now() ||
      parsed.expiresAt > Date.now() + CONTEXT_TTL_MS ||
      !Array.isArray(parsed.exercises) ||
      parsed.exercises.length > MAX_REFERENCES ||
      !parsed.exercises.every(validReference)
    )
      return []
    return parsed.exercises
  } catch {
    return []
  }
}
