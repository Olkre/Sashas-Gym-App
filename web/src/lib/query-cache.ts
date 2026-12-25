// A local copy of Convex query results, so screens paint at once from what
// they last showed (stale-while-revalidate) while the live subscription
// catches up. Results are kept in memory for in-app navigation and in
// localStorage across visits, scoped to the signed-in account: the owner is
// read from the stored Convex Auth token, so a different account (or none)
// never sees another's results. Sign-out clears it.
import { getFunctionName, type FunctionReference } from 'convex/server'
import { convexToJson, jsonToConvex, type JSONValue, type Value } from 'convex/values'
import { convexUrl } from './convex-endpoints'
import { isDemo } from '../features/demo/demo'

const STORAGE_KEY = 'sgym-query-cache-v1'
const MAX_ENTRY_CHARS = 400_000
const MAX_TOTAL_CHARS = 2_500_000

type Stored = { owner: string; entries: [key: string, value: JSONValue, usedAt: number][] }

/** Decoded values keep their identity between renders, so effects don't re-run. */
const values = new Map<string, unknown>()
const encoded = new Map<string, { json: JSONValue; usedAt: number }>()
let owner: string | null = null
let loaded = false
let dirty = false
let saveTimer: ReturnType<typeof setTimeout> | undefined

function storedOwner(): string | null {
  // Demo mode's sample account never touches the real account's cache.
  if (isDemo) return null
  try {
    const url = convexUrl
    if (!url) return null
    const jwt = window.localStorage.getItem(`__convexAuthJWT_${url.replace(/[^a-zA-Z0-9]/g, '')}`)
    if (!jwt) return null
    const payload = JSON.parse(atob(jwt.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))) as { sub?: string }
    // Convex Auth subjects are "userId|sessionId"; the account is what matters.
    return payload.sub?.split('|')[0] ?? null
  } catch {
    return null
  }
}

function load() {
  if (loaded) return
  loaded = true
  owner = storedOwner()
  if (!owner) return
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY)
    if (!raw) return
    const stored = JSON.parse(raw) as Stored
    if (stored.owner !== owner) {
      window.localStorage.removeItem(STORAGE_KEY)
      return
    }
    for (const [key, json, usedAt] of stored.entries) encoded.set(key, { json, usedAt })
  } catch {
    window.localStorage.removeItem(STORAGE_KEY)
  }
}

/** Whether a signed-in account's token is stored (the server may still refuse it). */
export function hasStoredSession() {
  return storedOwner() !== null
}

/** True when this visit has a signed-in account with results to show. */
export function hasCachedResults() {
  load()
  return owner !== null && encoded.size > 0
}

export function queryCacheKey(query: FunctionReference<'query'>, args: unknown) {
  try {
    return `${getFunctionName(query)}:${JSON.stringify(convexToJson((args ?? {}) as Value))}`
  } catch {
    return null
  }
}

export function readCached(key: string): unknown {
  load()
  if (!owner) return undefined
  if (values.has(key)) return values.get(key)
  const entry = encoded.get(key)
  if (!entry) return undefined
  try {
    const value = jsonToConvex(entry.json)
    values.set(key, value)
    return value
  } catch {
    encoded.delete(key)
    return undefined
  }
}

export function writeCached(key: string, value: unknown) {
  load()
  if (!owner || values.get(key) === value) return
  let json: JSONValue
  try {
    json = convexToJson(value as Value)
  } catch {
    return
  }
  values.set(key, value)
  encoded.set(key, { json, usedAt: Date.now() })
  scheduleSave()
}

function scheduleSave() {
  dirty = true
  if (saveTimer) return
  saveTimer = setTimeout(save, 1200)
}

function save() {
  saveTimer = undefined
  if (!dirty || !owner) return
  dirty = false
  // Newest first, within the storage budget.
  const entries: Stored['entries'] = []
  let total = 0
  for (const [key, { json, usedAt }] of [...encoded].sort((a, b) => b[1].usedAt - a[1].usedAt)) {
    const size = JSON.stringify(json).length + key.length
    if (size > MAX_ENTRY_CHARS || total + size > MAX_TOTAL_CHARS) continue
    total += size
    entries.push([key, json, usedAt])
  }
  try {
    window.localStorage.setItem(STORAGE_KEY, JSON.stringify({ owner, entries } satisfies Stored))
  } catch {
    // Full storage: keep the in-memory copy only.
  }
}

/** Forget everything (sign-out, or a different account signed in). */
export function clearQueryCache() {
  values.clear()
  encoded.clear()
  dirty = false
  if (saveTimer) clearTimeout(saveTimer)
  saveTimer = undefined
  try { window.localStorage.removeItem(STORAGE_KEY) } catch { /* ignore */ }
}

/** The signed-in account is known: adopt it, dropping another account's results. */
export function setQueryCacheOwner(userId: string | null) {
  load()
  if (isDemo) return
  if (userId === owner) return
  clearQueryCache()
  owner = userId
}

if (typeof window !== 'undefined') {
  const flush = () => { if (dirty) save() }
  window.addEventListener('pagehide', flush)
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'hidden') flush() })
}
