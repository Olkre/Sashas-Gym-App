import { describe, expect, it, vi } from "vitest";
import {
  ATTEMPTS_PER_ROUND,
  RETRY_DELAYS_MS,
  classifyRefreshError,
  refreshWithRetry,
  retryDelayMs,
  singleFlight,
  sessionTokenFetcher,
} from "../web/src/features/auth/session-policy";
import {
  LAST_SIGN_IN_KEY,
  readLastSignIn,
  recordLastSignIn,
  signInMethodFor,
} from "../web/src/features/auth/last-sign-in";

const noWait = async () => {};

describe("refresh failure classification", () => {
  it("only a refused refresh token ends the session", () => {
    expect(classifyRefreshError(new Error("Invalid refresh token"))).toBe("refused");
    expect(classifyRefreshError(new Error("[Request ID: x] Server Error\nUncaught Error: Expired refresh token"))).toBe("refused");
    expect(classifyRefreshError(new Error("Can't parse refresh token: abc"))).toBe("refused");
  });

  it("network errors and server errors are transient", () => {
    expect(classifyRefreshError(new TypeError("Failed to fetch"))).toBe("transient");
    expect(classifyRefreshError(new Error("[Request ID: x] Server Error"))).toBe("transient");
    expect(classifyRefreshError(new Error("Documents read from or written to the table changed while this mutation was being run"))).toBe("transient");
    expect(classifyRefreshError("timeout")).toBe("transient");
    expect(classifyRefreshError(undefined)).toBe("transient");
  });
});

describe("retry with backoff", () => {
  it("grows then holds the last delay, with bounded jitter", () => {
    expect([0, 1, 2, 3, 4, 5, 6, 40].map(attempt => retryDelayMs(attempt, () => 0))).toEqual([1000, 2000, 5000, 15000, 30000, 60000, 60000, 60000]);
    expect(retryDelayMs(0, () => 1)).toBe(1200);
    expect(retryDelayMs(-3, () => 0)).toBe(RETRY_DELAYS_MS[0]);
  });

  it("returns the first success without waiting", async () => {
    const sleep = vi.fn(noWait);
    const outcome = await refreshWithRetry(async () => "tokens", { sleep });
    expect(outcome).toEqual({ kind: "renewed", value: "tokens" });
    expect(sleep).not.toHaveBeenCalled();
  });

  it("retries transient failures with increasing waits, then succeeds", async () => {
    const waits: number[] = [];
    let calls = 0;
    const outcome = await refreshWithRetry(
      async () => {
        calls += 1;
        if (calls < 3) throw new TypeError("Failed to fetch");
        return "tokens";
      },
      { sleep: async ms => void waits.push(ms), random: () => 0 },
    );
    expect(outcome).toEqual({ kind: "renewed", value: "tokens" });
    expect(waits).toEqual([1000, 2000]);
  });

  it("does not retry a refused refresh token", async () => {
    const run = vi.fn(async () => {
      throw new Error("Invalid refresh token");
    });
    const outcome = await refreshWithRetry(run, { sleep: noWait });
    expect(outcome.kind).toBe("refused");
    expect(run).toHaveBeenCalledTimes(1);
  });

  it("gives up after a round of transient failures without signing out", async () => {
    const run = vi.fn(async () => {
      throw new Error("Server Error");
    });
    const outcome = await refreshWithRetry(run, { sleep: noWait });
    expect(outcome).toMatchObject({ kind: "gave-up", attempts: ATTEMPTS_PER_ROUND });
    expect(run).toHaveBeenCalledTimes(ATTEMPTS_PER_ROUND);
  });

  it("stops when cancelled between attempts", async () => {
    let cancelled = false;
    const run = vi.fn(async () => {
      cancelled = true;
      throw new TypeError("Failed to fetch");
    });
    const outcome = await refreshWithRetry(run, { sleep: noWait, isCancelled: () => cancelled });
    expect(outcome.kind).toBe("cancelled");
    expect(run).toHaveBeenCalledTimes(1);
  });


});

describe("single-flight refresh", () => {
  it("sends one request for concurrent callers and shares its result", async () => {
    let release!: (value: string) => void;
    const run = vi.fn(() => new Promise<string>(resolve => { release = resolve; }));
    const renew = singleFlight(run);
    const results = [renew(), renew(), renew()];
    expect(run).toHaveBeenCalledTimes(1);
    release("tokens");
    expect(await Promise.all(results)).toEqual(["tokens", "tokens", "tokens"]);
  });

  it("starts a new request once the first finished, including after a failure", async () => {
    const run = vi.fn<() => Promise<string>>()
      .mockRejectedValueOnce(new TypeError("Failed to fetch"))
      .mockResolvedValueOnce("tokens");
    const renew = singleFlight(run);
    await expect(renew()).rejects.toThrow("Failed to fetch");
    await expect(renew()).resolves.toBe("tokens");
    expect(run).toHaveBeenCalledTimes(2);
  });

  it("a late caller never clears a newer in-flight request", async () => {
    const releases: Array<(value: string) => void> = [];
    const run = vi.fn(() => new Promise<string>(resolve => { releases.push(resolve); }));
    const renew = singleFlight(run);
    const first = renew();
    releases[0]("one");
    await first;
    const second = renew();
    const third = renew();
    expect(run).toHaveBeenCalledTimes(2);
    releases[1]("two");
    expect(await Promise.all([second, third])).toEqual(["two", "two"]);
  });
});

describe("Convex session token fetcher", () => {
  it("hands one replacement token to the connection after a full failure round", async () => {
    let attempts = 0;
    const fetch = vi.fn(async ({ forceRefreshToken }: { forceRefreshToken: boolean }) => {
      if (!forceRefreshToken) return "cached";
      if (++attempts <= ATTEMPTS_PER_ROUND) throw new Error("Server Error");
      return "replacement";
    });
    const fetcher = sessionTokenFetcher(fetch, new AbortController().signal, noWait);
    await expect(fetcher({ forceRefreshToken: false })).resolves.toBe("cached");
    await expect(Promise.all([
      fetcher({ forceRefreshToken: true }), fetcher({ forceRefreshToken: true }),
    ])).resolves.toEqual(["replacement", "replacement"]);
    expect(attempts).toBe(ATTEMPTS_PER_ROUND + 1);
  });

  it("stops trying when the connection clears its auth", async () => {
    const controller = new AbortController();
    const fetch = vi.fn(async () => { throw new Error("Server Error"); });
    const fetcher = sessionTokenFetcher(fetch, controller.signal, async () => controller.abort());
    await expect(fetcher({ forceRefreshToken: true })).resolves.toBeNull();
    expect(fetch).toHaveBeenCalledTimes(1);
  });
});

function memoryStorage(initial: Record<string, string> = {}) {
  const values = new Map(Object.entries(initial));
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => void values.set(key, value),
  };
}

describe("last sign-in method", () => {
  it("maps analytics sign-in names to the button they came from", () => {
    expect(signInMethodFor("google")).toBe("google");
    expect(signInMethodFor("apple")).toBe("apple");
    expect(signInMethodFor("email")).toBe("email");
    expect(signInMethodFor("signup")).toBe("email");
    expect(signInMethodFor("guest")).toBeNull();
    expect(signInMethodFor(null)).toBeNull();
  });

  it("remembers the newest method and survives a new reader of the same storage", () => {
    const storage = memoryStorage();
    expect(readLastSignIn(storage)).toBeNull();
    recordLastSignIn("google", storage);
    expect(readLastSignIn(storage)).toBe("google");
    recordLastSignIn("signup", storage);
    expect(readLastSignIn(storage)).toBe("email");
    expect(storage.getItem(LAST_SIGN_IN_KEY)).toBe("email");
  });

  it("ignores unknown names and unusable storage", () => {
    const storage = memoryStorage({ [LAST_SIGN_IN_KEY]: "myspace" });
    expect(readLastSignIn(storage)).toBeNull();
    recordLastSignIn("guest", storage);
    expect(storage.getItem(LAST_SIGN_IN_KEY)).toBe("myspace");
    const broken = { getItem: () => { throw new Error("denied"); }, setItem: () => { throw new Error("denied"); } };
    expect(readLastSignIn(broken)).toBeNull();
    expect(() => recordLastSignIn("google", broken)).not.toThrow();
    expect(readLastSignIn(null)).toBeNull();
  });
});
