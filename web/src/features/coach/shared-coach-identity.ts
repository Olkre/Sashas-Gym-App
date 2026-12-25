/** UI consistency guard against an old reactive `me` result during an account
 * switch. Decoding is NOT token verification; Convex authorizes every request. */
export function sharedChatScope(siteUrl: string, token: string | null, userId: string | undefined): string | null {
  if (!token || !userId) return null
  try {
    const parts = token.split('.')
    if (parts.length !== 3) return null
    const encoded = parts[1].replace(/-/g, '+').replace(/_/g, '/')
    const claims = JSON.parse(atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, '='))) as { iss?: unknown; sub?: unknown }
    const origin = new URL(siteUrl).origin
    if (claims.iss !== origin || typeof claims.sub !== 'string' || claims.sub.split('|')[0] !== userId) return null
    return `sgym-shared-coach-v1:${encodeURIComponent(origin)}:${encodeURIComponent(userId)}`
  } catch { return null }
}
