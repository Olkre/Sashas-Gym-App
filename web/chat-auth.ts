/**
 * Gate for /app/api/chat. The Coach handler answers with the owner's SGym data
 * and OpenRouter key, so only the owner's Convex sign-in may use it.
 *
 * Convex Auth issues RS256 JWTs: iss = the deployment's site URL,
 * aud = "convex", sub = "<userId>|<sessionId>".
 */

type Jwk = JsonWebKey & { kid?: string }
let jwksCache: { url: string; keys: Jwk[]; at: number } | null = null

async function signingKeys(issuer: string, refresh = false): Promise<Jwk[]> {
  const url = `${issuer}/.well-known/jwks.json`
  if (!refresh && jwksCache?.url === url && Date.now() - jwksCache.at < 3_600_000) return jwksCache.keys
  const response = await fetch(url)
  if (!response.ok) throw new Error(`JWKS ${response.status}`)
  const { keys } = await response.json() as { keys: Jwk[] }
  jwksCache = { url, keys, at: Date.now() }
  return keys
}

function base64UrlBytes(value: string) {
  const base64 = value.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(value.length / 4) * 4, '=')
  return Uint8Array.from(atob(base64), (char) => char.charCodeAt(0))
}

function decodePart<T>(value: string): T {
  return JSON.parse(new TextDecoder().decode(base64UrlBytes(value))) as T
}

/** The signed-in Convex user id, or null when the token is missing or invalid. */
export async function verifiedUserId(request: Request, issuer: string): Promise<string | null> {
  const token = request.headers.get('Authorization')?.match(/^Bearer (.+)$/)?.[1]
  const parts = token?.split('.')
  if (!parts || parts.length !== 3) return null
  try {
    const header = decodePart<{ alg?: string; kid?: string }>(parts[0])
    const claims = decodePart<{ iss?: string; aud?: string | string[]; sub?: string; exp?: number; nbf?: number }>(parts[1])
    if (header.alg !== 'RS256') return null
    if (claims.iss !== issuer) return null
    if (!(Array.isArray(claims.aud) ? claims.aud.includes('convex') : claims.aud === 'convex')) return null
    const now = Date.now() / 1000
    if (!claims.exp || claims.exp < now || (claims.nbf && claims.nbf > now + 60)) return null

    let jwk = (await signingKeys(issuer)).find((key) => !header.kid || key.kid === header.kid)
    // A rotated key: refetch once.
    if (!jwk) jwk = (await signingKeys(issuer, true)).find((key) => !header.kid || key.kid === header.kid)
    if (!jwk) return null
    const key = await crypto.subtle.importKey('jwk', jwk, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify'])
    const valid = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, base64UrlBytes(parts[2]), new TextEncoder().encode(`${parts[0]}.${parts[1]}`))
    return valid ? claims.sub?.split('|')[0] ?? null : null
  } catch {
    return null
  }
}
