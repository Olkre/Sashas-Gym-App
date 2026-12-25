/**
 * Decisions for keeping a Convex Auth session alive in the browser, kept free of
 * React and the network so they can be tested alone (`tests/auth-session.test.ts`).
 *
 * The rule the app follows: a session ends only when the server refuses the refresh
 * token. A failure to reach the server, or a server error, is never a reason to sign
 * out, because the refresh token is still good and the next attempt may work.
 */

/** Renew this long before the access token (JWT) expires, so requests never meet an expired one. */
export const PROACTIVE_REFRESH_WINDOW_MS = 10 * 60 * 1000

/** Waits between attempts after a transient failure. The last value repeats. */
export const RETRY_DELAYS_MS = [1_000, 2_000, 5_000, 15_000, 30_000, 60_000] as const

/** Attempts in one round before waiting for the next trigger (timer, focus or reconnect). */
export const ATTEMPTS_PER_ROUND = 5

export type RefreshFailureKind = 'refused' | 'transient'

export type RefreshOutcome<T> =
  | { kind: 'renewed'; value: T }
  | { kind: 'refused'; error: unknown }
  | { kind: 'gave-up'; error: unknown; attempts: number }
  | { kind: 'cancelled' }

const REFUSAL_PATTERN = /invalid refresh token|expired refresh token|can'?t parse refresh token/i

/**
 * Convex Auth answers a refused refresh token with `tokens: null`, which the library
 * turns into a sign-out by itself. Older deployments and malformed tokens raise an
 * error that says so instead. Anything else (offline, timeouts, 5xx, a deploy in
 * progress, OCC conflicts) is transient.
 */
export function classifyRefreshError(error: unknown): RefreshFailureKind {
  const message = error instanceof Error ? error.message : typeof error === 'string' ? error : ''
  return REFUSAL_PATTERN.test(message) ? 'refused' : 'transient'
}

/** Delay before retry number `attempt` (0 is the first retry). `random` adds up to 20% jitter. */
export function retryDelayMs(attempt: number, random: () => number = Math.random): number {
  const base = RETRY_DELAYS_MS[Math.min(Math.max(attempt, 0), RETRY_DELAYS_MS.length - 1)]
  return Math.round(base * (1 + 0.2 * random()))
}

type RefreshOptions = {
  sleep?: (ms: number) => Promise<void>
  random?: () => number
  maxAttempts?: number
  isCancelled?: () => boolean
  onRetry?: (attempt: number, delayMs: number, error: unknown) => void
}

/**
 * Runs a refresh, retrying transient failures with backoff. Stops at once, without
 * retrying, when the refresh token is refused.
 */
export async function refreshWithRetry<T>(run: () => Promise<T>, options: RefreshOptions = {}): Promise<RefreshOutcome<T>> {
  const sleep = options.sleep ?? ((ms: number) => new Promise<void>(resolve => setTimeout(resolve, ms)))
  const maxAttempts = options.maxAttempts ?? ATTEMPTS_PER_ROUND
  let lastError: unknown
  for (let attempt = 0; attempt < maxAttempts; attempt += 1) {
    if (options.isCancelled?.()) return { kind: 'cancelled' }
    try {
      return { kind: 'renewed', value: await run() }
    } catch (error) {
      lastError = error
      if (classifyRefreshError(error) === 'refused') return { kind: 'refused', error }
    }
    if (attempt === maxAttempts - 1) break
    const delay = retryDelayMs(attempt, options.random)
    options.onRetry?.(attempt + 1, delay, lastError)
    await sleep(delay)
  }
  return { kind: 'gave-up', error: lastError, attempts: maxAttempts }
}

/**
 * Shares one in-flight call between concurrent callers. A refresh token is single-use
 * and the server only tolerates a replay for a few seconds, so two overlapping
 * renewals from the same page must never both go out.
 */
export function singleFlight<T>(run: () => Promise<T>): () => Promise<T> {
  let inFlight: Promise<T> | null = null
  return () => {
    if (inFlight) return inFlight
    const current = run().finally(() => {
      if (inFlight === current) inFlight = null
    })
    inFlight = current
    return current
  }
}

type TokenFetcher = (args: { forceRefreshToken: boolean }) => Promise<string | null | undefined>

export function sessionTokenFetcher(
  fetchToken: TokenFetcher,
  signal: AbortSignal,
  sleep: (ms: number) => Promise<void> = ms => new Promise(resolve => setTimeout(resolve, ms)),
): TokenFetcher {
  const renew = singleFlight(async () => {
    while (!signal.aborted) {
      const outcome = await refreshWithRetry(() => fetchToken({ forceRefreshToken: true }), {
        sleep,
        isCancelled: () => signal.aborted,
      })
      if (signal.aborted || outcome.kind === 'cancelled' || outcome.kind === 'refused') return null
      if (outcome.kind === 'renewed') return outcome.value
      await sleep(RETRY_DELAYS_MS[RETRY_DELAYS_MS.length - 1])
    }
    return null
  })
  return args => args.forceRefreshToken ? renew() : fetchToken(args)
}
