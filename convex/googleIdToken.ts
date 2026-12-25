// Verifies Google ID tokens from Android Credential Manager ("Sign in with
// Google"). Web and iOS use the Google OAuth redirect flow instead; both paths
// store the account under the "google" provider with the Google `sub`, so a
// person lands on the same SGym user whichever app they sign in from.

const GOOGLE_JWKS_URL = "https://www.googleapis.com/oauth2/v3/certs";
const GOOGLE_ISSUERS = ["https://accounts.google.com", "accounts.google.com"];
const CLOCK_SKEW_SECONDS = 60;

export type GoogleIdTokenClaims = {
  sub: string;
  email?: string;
  emailVerified: boolean;
  name?: string;
  picture?: string;
};

type Jwk = JsonWebKey & { kid?: string };

let cachedKeys: { keys: Jwk[]; expiresAt: number } | null = null;

function base64UrlDecode(input: string): Uint8Array<ArrayBuffer> {
  const base64 = input.replace(/-/g, "+").replace(/_/g, "/");
  const padded = base64 + "=".repeat((4 - (base64.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function decodeJsonSegment(segment: string): Record<string, unknown> {
  const parsed: unknown = JSON.parse(new TextDecoder().decode(base64UrlDecode(segment)));
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
    throw new Error("Malformed Google ID token");
  }
  return parsed as Record<string, unknown>;
}

async function googleSigningKeys(forceRefresh: boolean): Promise<Jwk[]> {
  if (!forceRefresh && cachedKeys && cachedKeys.expiresAt > Date.now()) {
    return cachedKeys.keys;
  }
  const response = await fetch(GOOGLE_JWKS_URL);
  if (!response.ok) {
    throw new Error(`Could not load Google signing keys (HTTP ${response.status})`);
  }
  const body = (await response.json()) as { keys?: Jwk[] };
  const maxAge = /max-age=(\d+)/.exec(response.headers.get("cache-control") ?? "");
  const ttlMs = Math.min(Number(maxAge?.[1] ?? 3600), 24 * 3600) * 1000;
  cachedKeys = { keys: body.keys ?? [], expiresAt: Date.now() + ttlMs };
  return cachedKeys.keys;
}

/**
 * Checks the claims of an already signature-verified token. Exported for the
 * regression script.
 */
export function validateGoogleClaims(
  payload: Record<string, unknown>,
  audiences: string[],
  nowSeconds: number,
): GoogleIdTokenClaims {
  if (typeof payload.iss !== "string" || !GOOGLE_ISSUERS.includes(payload.iss)) {
    throw new Error("Google ID token has the wrong issuer");
  }
  const tokenAudiences = Array.isArray(payload.aud) ? payload.aud : [payload.aud];
  if (!tokenAudiences.some((aud) => typeof aud === "string" && audiences.includes(aud))) {
    throw new Error("Google ID token was issued for a different app");
  }
  if (typeof payload.exp !== "number" || payload.exp + CLOCK_SKEW_SECONDS < nowSeconds) {
    throw new Error("Google ID token has expired");
  }
  if (typeof payload.iat === "number" && payload.iat - CLOCK_SKEW_SECONDS > nowSeconds) {
    throw new Error("Google ID token is not valid yet");
  }
  if (typeof payload.sub !== "string" || payload.sub.length === 0) {
    throw new Error("Google ID token has no subject");
  }
  const emailVerified = payload.email_verified === true || payload.email_verified === "true";
  return {
    sub: payload.sub,
    email: typeof payload.email === "string" ? payload.email : undefined,
    emailVerified,
    name: typeof payload.name === "string" ? payload.name : undefined,
    picture: typeof payload.picture === "string" ? payload.picture : undefined,
  };
}

/**
 * Accepted `aud` values: the Google web client ID that Convex Auth already
 * uses (`AUTH_GOOGLE_ID`, also passed as `serverClientId` by Android), plus any
 * extra comma-separated IDs in `AUTH_GOOGLE_ID_TOKEN_AUDIENCES`.
 */
export function googleIdTokenAudiences(): string[] {
  return [process.env.AUTH_GOOGLE_ID, ...(process.env.AUTH_GOOGLE_ID_TOKEN_AUDIENCES ?? "").split(",")]
    .map((value) => value?.trim() ?? "")
    .filter((value) => value.length > 0);
}

export async function verifyGoogleIdToken(idToken: string): Promise<GoogleIdTokenClaims> {
  const audiences = googleIdTokenAudiences();
  if (audiences.length === 0) {
    throw new Error("AUTH_GOOGLE_ID is not configured");
  }
  const parts = idToken.split(".");
  if (parts.length !== 3) {
    throw new Error("Malformed Google ID token");
  }
  const [headerSegment, payloadSegment, signatureSegment] = parts;
  const header = decodeJsonSegment(headerSegment);
  if (header.alg !== "RS256" || typeof header.kid !== "string") {
    throw new Error("Unsupported Google ID token signature");
  }

  let jwk = (await googleSigningKeys(false)).find((key) => key.kid === header.kid);
  if (!jwk) {
    // Google rotates keys; refetch once before giving up.
    jwk = (await googleSigningKeys(true)).find((key) => key.kid === header.kid);
  }
  if (!jwk) {
    throw new Error("Google ID token was signed with an unknown key");
  }

  const key = await crypto.subtle.importKey(
    "jwk",
    { kty: jwk.kty, n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"],
  );
  const signedData = new TextEncoder().encode(`${headerSegment}.${payloadSegment}`);
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    base64UrlDecode(signatureSegment),
    signedData,
  );
  if (!valid) {
    throw new Error("Google ID token signature is invalid");
  }

  return validateGoogleClaims(decodeJsonSegment(payloadSegment), audiences, Math.floor(Date.now() / 1000));
}
