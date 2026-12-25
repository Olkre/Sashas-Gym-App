import type { WorkoutSession } from "./sse"
import type { ChatTransport } from "./transport"

/*
 * Where the chat runs. Standalone it owns /chat/:id and calls /api/*.
 * The SGym web app embeds it at /app/chat and routes through its own
 * navigation, so it overrides these with configureChatHost().
 */

export type ChatHost = {
  /** URL prefix of chat pages, e.g. "/chat" or "/app/chat". */
  addWorkoutToSession?: (workout: WorkoutSession) => Promise<void>
  basePath: string
  /** Prefix for the Worker API, e.g. "" or "/app". */
  apiBase: string
  navigate: (path: string, options: { replace: boolean }) => void
  /** Extra request headers for the API, e.g. the host's sign-in. */
  headers: () => Record<string, string>
  /** Omit for standalone Worker chat; supply for the authenticated Coach. */
  transport?: ChatTransport
}

let host: ChatHost = {
  basePath: "/chat",
  apiBase: "",
  navigate: (path, { replace }) =>
    window.history[replace ? "replaceState" : "pushState"](null, "", path),
  headers: () => ({}),
}

export function configureChatHost(next: Partial<ChatHost>) {
  host = { ...host, ...next }
}

export function apiUrl(path: string) {
  return `${host.apiBase}${path}`
}

export function apiHeaders() {
  return host.headers()
}

export function chatPath(id?: string) {
  return id ? `${host.basePath}/${encodeURIComponent(id)}` : host.basePath
}

export function goTo(path: string, replace = false) {
  host.navigate(path, { replace })
}

/** True on any chat page, with or without an id. */
export function isChatRoute(pathname = window.location.pathname) {
  return pathname === host.basePath || pathname.startsWith(`${host.basePath}/`)
}

export function chatIdFromPath(pathname = window.location.pathname) {
  if (!pathname.startsWith(`${host.basePath}/`)) return null
  const match = pathname
    .slice(host.basePath.length)
    .match(/^\/([\da-f-]{36})\/?$/i)
  return match ? decodeURIComponent(match[1]) : null
}

/** Read at request time so a host can replace auth/backend on account changes. */
export function chatTransport() {
  return host.transport
}

/** The authenticated host owns session writes and navigation. */
export function workoutSessionAction() {
  return host.addWorkoutToSession
}
