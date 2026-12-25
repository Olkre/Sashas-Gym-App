/** Shared by navigation and the edge router; the landing page owns the root. */
export const APP_BASE = '/app'

export function isAppPath(pathname: string) {
  return pathname === APP_BASE || pathname.startsWith(`${APP_BASE}/`)
}

export function appHref(href: string): string {
  if (!href.startsWith('/') || href.startsWith('//')) return href
  const pathname = href.split(/[?#]/, 1)[0]
  return isAppPath(pathname) ? href : `${APP_BASE}${href}`
}

export function appPathname(pathname: string): string {
  const path = isAppPath(pathname) ? pathname.slice(APP_BASE.length) || '/' : pathname
  return path.replace(/(.)\/$/, '$1')
}

/** The embedded Coach UI (web/chat) owns /app/chat and /app/chat/:id. */
export function isChatPath(path: string) {
  return path === '/chat' || path.startsWith('/chat/') || isEmbeddedChatPath(path)
}

/** Explicit native-host preview route; access checks remain identical to chat. */
export function isEmbeddedChatPath(path: string) {
  return path === '/coach-embed' || path.startsWith('/coach-embed/')
}
