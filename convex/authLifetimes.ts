const DAY_MS = 24 * 60 * 60 * 1000;

/**
 * Convex Auth lifetimes (https://labs.convex.dev/auth/config).
 *
 * - `jwtDurationMs`: how long an access token (JWT) is valid. Clients renew it
 *   silently with their refresh token, so this stays at the library default of
 *   one hour; a longer value would only widen the window a leaked JWT works.
 * - `sessionInactiveDurationMs`: how long a refresh token stays usable. Each
 *   renewal issues a new refresh token with a fresh window, so this is "how
 *   long the app may stay closed before the person has to sign in again".
 * - `sessionTotalDurationMs`: hard cap on a session from the moment of sign-in,
 *   no matter how often it is renewed. The library default is 30 days, which
 *   signs out even daily users once a month.
 *
 * The expiry is stamped when the session and each refresh token are created, so
 * new sessions get the new hard cap. Existing sessions retain their original
 * hard cap, including when a refresh switches them to the new inactivity window.
 */
export const AUTH_LIFETIMES = {
  jwtDurationMs: 60 * 60 * 1000,
  sessionInactiveDurationMs: 180 * DAY_MS,
  sessionTotalDurationMs: 365 * DAY_MS,
} as const;

export const convexAuthLifetimes = {
  jwt: { durationMs: AUTH_LIFETIMES.jwtDurationMs },
  session: {
    inactiveDurationMs: AUTH_LIFETIMES.sessionInactiveDurationMs,
    totalDurationMs: AUTH_LIFETIMES.sessionTotalDurationMs,
  },
};
