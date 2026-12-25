import { describe, expect, it } from "vitest";
import {
  REPORT_INTERVAL_MS,
  describeBrowser,
  reportAppVersionIfDue,
  reportIsDue,
  reportSignature,
  type AppVersionReport,
} from "../web/src/features/settings/app-version-report";

const report: AppVersionReport = { platform: "web", app: "web", appVersion: "0.1.0", buildNumber: "abc1234", osVersion: "Chrome 131 on macOS" };

function memoryStorage() {
  const values = new Map<string, string>();
  return { getItem: (key: string) => values.get(key) ?? null, setItem: (key: string, value: string) => void values.set(key, value) };
}

describe("web app version reporting", () => {
  it("describes browsers compactly", () => {
    expect(describeBrowser("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")).toBe("Chrome 131 on macOS");
    expect(describeBrowser("Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1")).toBe("Safari 18 on iOS");
    expect(describeBrowser("curl/8")).toBe("Browser on Unknown OS");
  });

  it("reports for a new build or account, or after a day, but not otherwise", () => {
    const signature = reportSignature("user1", report);
    expect(reportIsDue(null, signature, 1000)).toBe(true);
    expect(reportIsDue({ signature, at: 1000 }, signature, 2000)).toBe(false);
    expect(reportIsDue({ signature, at: 1000 }, signature, 1000 + REPORT_INTERVAL_MS)).toBe(true);
    expect(reportIsDue({ signature, at: 1000 }, reportSignature("user2", report), 2000)).toBe(true);
    expect(reportIsDue({ signature, at: 1000 }, reportSignature("user1", { ...report, buildNumber: "def5678" }), 2000)).toBe(true);
    expect(reportIsDue({ signature, at: 5000 }, signature, 1000)).toBe(true);
  });

  it("sends once, remembers it, and retries after a failure", async () => {
    const storage = memoryStorage();
    const sent: AppVersionReport[] = [];
    const send = async (value: AppVersionReport) => void sent.push(value);
    expect(await reportAppVersionIfDue("user1", send, { storage, now: 1000, report })).toBe(true);
    expect(await reportAppVersionIfDue("user1", send, { storage, now: 2000, report })).toBe(false);
    expect(sent).toEqual([report]);

    const failing = memoryStorage();
    let failedAttempts = 0;
    const fail = async () => { failedAttempts++; throw new Error("offline"); };
    expect(await reportAppVersionIfDue("user2", fail, { storage: failing, now: 1000, report })).toBe(false);
    expect(await reportAppVersionIfDue("user2", fail, { storage: failing, now: 2000, report })).toBe(false);
    expect(failedAttempts).toBe(1);
    expect(await reportAppVersionIfDue("user2", send, { storage: failing, now: 121000, report })).toBe(true);
  });
});
