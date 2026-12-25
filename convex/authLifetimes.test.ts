import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { AUTH_LIFETIMES, convexAuthLifetimes } from "./authLifetimes";

const DAY_MS = 24 * 60 * 60 * 1000;
// Defaults of @convex-dev/auth 0.0.95 (dist/server/implementation/{sessions,refreshTokens,tokens}.js).
const LIBRARY_DEFAULT = { jwtMs: 60 * 60 * 1000, sessionTotalMs: 30 * DAY_MS, sessionInactiveMs: 30 * DAY_MS };

describe("auth lifetimes", () => {
  it("keeps people signed in longer than the library defaults", () => {
    expect(AUTH_LIFETIMES.sessionTotalDurationMs).toBeGreaterThan(LIBRARY_DEFAULT.sessionTotalMs);
    expect(AUTH_LIFETIMES.sessionInactiveDurationMs).toBeGreaterThan(LIBRARY_DEFAULT.sessionInactiveMs);
  });

  it("never lets a refresh token outlive its session", () => {
    expect(AUTH_LIFETIMES.sessionInactiveDurationMs).toBeLessThanOrEqual(AUTH_LIFETIMES.sessionTotalDurationMs);
  });

  it("leaves the access token short, since clients renew it silently", () => {
    expect(AUTH_LIFETIMES.jwtDurationMs).toBe(LIBRARY_DEFAULT.jwtMs);
  });

  it("is passed to convexAuth in the shape the library reads", () => {
    expect(convexAuthLifetimes).toEqual({
      jwt: { durationMs: AUTH_LIFETIMES.jwtDurationMs },
      session: {
        inactiveDurationMs: AUTH_LIFETIMES.sessionInactiveDurationMs,
        totalDurationMs: AUTH_LIFETIMES.sessionTotalDurationMs,
      },
    });
    expect(readFileSync(new URL("./auth.ts", import.meta.url), "utf8")).toContain("...convexAuthLifetimes,");
  });
});
