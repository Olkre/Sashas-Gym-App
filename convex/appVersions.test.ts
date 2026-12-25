/// <reference types="vite/client" />
import { readdirSync, readFileSync } from "node:fs";
import { convexTest } from "convex-test";
import { afterEach, describe, expect, it, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { APP_VERSION_REFRESH_MS } from "./appVersions";
import { coachToolCatalog } from "./coachTools";
import { readOnlyLabTools } from "./agentLabPolicy";
import { tools as mcpTools } from "./mcpCatalog";

const modules = import.meta.glob("./**/*.ts");
const ownerEmail = "owner@example.com";

const fastGym = { platform: "ios", app: "fastgym", appVersion: "3.0.1", buildNumber: "46", osVersion: "iOS 19.1" } as const;

async function seed() {
  const t = convexTest(schema, modules);
  const ids = await t.run(async (ctx) => ({
    owner: await ctx.db.insert("users", { email: ownerEmail, name: "Owner" }),
    lifter: await ctx.db.insert("users", { email: "lifter@example.com", name: "Lifter" }),
    other: await ctx.db.insert("users", { email: "other@example.com", name: "Other" }),
    oldClient: await ctx.db.insert("users", { email: "old@example.com", name: "Old Client" }),
  }));
  vi.stubEnv("DASHBOARD_OWNER_ID", ids.owner);
  const as = (userId: string) => t.withIdentity({ subject: `${userId}|session` });
  return { t, ids, as };
}

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllEnvs();
});

describe("app version reporting", () => {
  it("records a build once and skips unchanged reports inside a day", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-12-01T10:00:00Z"));
    const { t, ids, as } = await seed();
    const lifter = as(ids.lifter);

    expect(await lifter.mutation(api.appVersions.report, fastGym)).toEqual({ written: true });
    vi.setSystemTime(new Date("2026-12-01T12:00:00Z"));
    expect(await lifter.mutation(api.appVersions.report, fastGym)).toEqual({ written: false });
    const [row] = await t.run((ctx) => ctx.db.query("userAppVersions").collect());
    expect(row).toMatchObject({ userId: ids.lifter, appVersion: "3.0.1", buildNumber: "46", lastSeenAt: Date.parse("2026-12-01T10:00:00Z") });

    expect(await lifter.mutation(api.appVersions.report, { ...fastGym, buildNumber: "47" })).toEqual({ written: true });
    vi.setSystemTime(Date.parse("2026-12-01T12:00:00Z") + APP_VERSION_REFRESH_MS - 60_000);
    expect(await lifter.mutation(api.appVersions.report, { ...fastGym, buildNumber: "47" })).toEqual({ written: false });
    vi.setSystemTime(Date.parse("2026-12-01T12:00:00Z") + APP_VERSION_REFRESH_MS + 1000);
    expect(await lifter.mutation(api.appVersions.report, { ...fastGym, buildNumber: "47" })).toEqual({ written: true });
    expect(await t.run((ctx) => ctx.db.query("userAppVersions").collect())).toHaveLength(1);
  });

  it("keeps one row per user and app, rejects signed-out callers, and cleans input", async () => {
    const { t, ids, as } = await seed();
    await expect(t.mutation(api.appVersions.report, fastGym)).rejects.toThrow("Unauthorized");
    expect(await t.run((ctx) => ctx.db.query("userAppVersions").collect())).toHaveLength(0);
    expect(await as(ids.lifter).mutation(api.appVersions.report, { ...fastGym, appVersion: "   " })).toEqual({ written: false });
    await expect(as(ids.lifter).mutation(api.appVersions.report, { ...fastGym, platform: "android" })).rejects.toThrow();

    await as(ids.lifter).mutation(api.appVersions.report, { ...fastGym, osVersion: `iOS\n19${"x".repeat(200)}` });
    await as(ids.lifter).mutation(api.appVersions.report, { platform: "web", app: "web", appVersion: "2026.12.1" });
    const rows = await t.run((ctx) => ctx.db.query("userAppVersions").collect());
    expect(rows).toHaveLength(2);
    const ios = rows.find((row) => row.app === "fastgym")!;
    expect(ios.osVersion).not.toContain("\n");
    expect(ios.osVersion.length).toBe(64);
    expect(rows.find((row) => row.app === "web")).toMatchObject({ buildNumber: "", osVersion: "" });
  });

  it("cannot create a report for a deleted account", async () => {
    const { t, ids, as } = await seed();
    await t.run((ctx) => ctx.db.delete(ids.lifter));
    await expect(as(ids.lifter).mutation(api.appVersions.report, fastGym)).rejects.toThrow("Unauthorized");
    expect(await t.run((ctx) => ctx.db.query("userAppVersions").collect())).toHaveLength(0);
  });
});

describe("app version overview access", () => {
  it("refuses everyone except the owner", async () => {
    const { t, ids, as } = await seed();
    await as(ids.lifter).mutation(api.appVersions.report, fastGym);

    await expect(t.query(api.appVersions.adminOverview, {})).rejects.toThrow("Forbidden");
    await expect(as(ids.lifter).query(api.appVersions.adminOverview, {})).rejects.toThrow("Forbidden");
    expect(await t.query(api.appVersions.canViewOverview, {})).toBe(false);
    expect(await as(ids.lifter).query(api.appVersions.canViewOverview, {})).toBe(false);

    expect(await as(ids.owner).query(api.appVersions.canViewOverview, {})).toBe(true);
    const overview = await as(ids.owner).query(api.appVersions.adminOverview, {});
    expect(overview.rows.some((row) => row.email === "lifter@example.com")).toBe(true);
  });

  it("requires the configured account regardless of the profile email", async () => {
    const { t, ids, as } = await seed();
    const other = await t.run((ctx) => ctx.db.insert("users", { email: ownerEmail }));
    expect(await as(other).query(api.appVersions.canViewOverview, {})).toBe(false);
    await expect(as(other).query(api.appVersions.adminOverview, {})).rejects.toThrow("Forbidden");
    await expect(t.query(internal.mcp.appVersions, { caller: { subject: `${other}|mcp` } })).rejects.toThrow("Forbidden");
    vi.stubEnv("DASHBOARD_OWNER_ID", "");
    expect(await as(ids.owner).query(api.appVersions.canViewOverview, {})).toBe(false);
  });

  it("lists every user, counts per platform and version, and marks older clients unknown", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-12-01T10:00:00Z"));
    const { ids, as } = await seed();
    await as(ids.lifter).mutation(api.appVersions.report, fastGym);
    await as(ids.lifter).mutation(api.appVersions.report, { platform: "web", app: "web", appVersion: "2026.12.1" });
    vi.setSystemTime(new Date("2026-12-02T10:00:00Z"));
    await as(ids.other).mutation(api.appVersions.report, fastGym);
    await as(ids.owner).mutation(api.appVersions.report, { platform: "android", app: "android", appVersion: "0.1.2", buildNumber: "3", osVersion: "Android 15" });

    const overview = await as(ids.owner).query(api.appVersions.adminOverview, {});
    expect(overview).toMatchObject({ totalUsers: 4, trackedUsers: 3, unknownUsers: 1, truncated: false });
    expect(overview.summary).toEqual(expect.arrayContaining([
      expect.objectContaining({ platform: "ios", app: "fastgym", appVersion: "3.0.1", users: 2 }),
      expect.objectContaining({ platform: "android", appVersion: "0.1.2", users: 1 }),
      expect.objectContaining({ platform: "web", appVersion: "2026.12.1", users: 1 }),
    ]));
    expect(overview.platforms).toEqual(expect.arrayContaining([
      { platform: "ios", users: 2 }, { platform: "android", users: 1 }, { platform: "web", users: 1 },
    ]));

    const old = overview.rows.find((row) => row.userId === ids.oldClient)!;
    expect(old).toMatchObject({ platform: null, app: null, appVersion: null, buildNumber: null, osVersion: null, lastSeenAt: null });
    expect(overview.rows.at(-1)!.userId).toBe(ids.oldClient);
    const newest = overview.rows[0];
    expect(newest.lastSeenAt).toBe(Date.parse("2026-12-02T10:00:00Z"));
  });

  it("gates the MCP tool on the same owner check and never trusts a client-supplied caller", async () => {
    const { t, ids } = await seed();
    await expect(t.query(internal.mcp.appVersions, { caller: { subject: `${ids.lifter}|mcp` } })).rejects.toThrow("Forbidden");
    await expect(t.query(internal.mcp.appVersions, { caller: { subject: "" } })).rejects.toThrow("Forbidden");
    const overview = await t.query(internal.mcp.appVersions, { caller: { subject: `${ids.owner}|mcp` } });
    expect(overview.totalUsers).toBe(4);
  });
});

describe("app version data boundary", () => {
  const sources = Object.fromEntries(
    readdirSync("convex").filter((file) => file.endsWith(".ts") && !file.endsWith(".test.ts"))
      .map((file) => [file, readFileSync(`convex/${file}`, "utf8")]),
  );

  it("is read only by the owner-gated overview and erased with the account", () => {
    const readers = Object.keys(sources).filter((file) => sources[file].includes('"userAppVersions"')).sort();
    expect(readers).toEqual(["appVersions.ts", "users.ts"]);
    expect(sources["users.ts"]).toMatch(/deleteAccountAndRelatedData[\s\S]*"userAppVersions"/);
    expect(sources["appVersions.ts"]).toMatch(/adminOverview = query\([\s\S]*?requireOwnerUserId\(ctx\)/);
  });

  it("keeps the owner-only tool out of Coach and Agent Lab model tool lists", () => {
    expect(mcpTools.some((tool) => tool.name === "sgym_app_versions")).toBe(true);
    expect(coachToolCatalog(true).some((tool) => tool.name === "sgym_app_versions")).toBe(false);
    expect(coachToolCatalog(false).some((tool) => tool.name === "sgym_app_versions")).toBe(false);
    expect(readOnlyLabTools(mcpTools).some((tool) => tool.name === "sgym_app_versions")).toBe(false);
  });

  it("registers the MCP tool on the internal, owner-checked handler", () => {
    expect(sources["mcpCatalog.ts"]).toMatch(/name: "sgym_app_versions"[\s\S]*?fn: internal\.mcp\.appVersions[\s\S]*?identityArg: "caller"/);
    expect(sources["mcp.ts"]).toMatch(/appVersions = internalQuery\([\s\S]*?isOwnerUser\(ctx, userId\)/);
  });
});
