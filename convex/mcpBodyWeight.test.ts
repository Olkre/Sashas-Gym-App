/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { describe, expect, it } from "vitest";
import { api } from "./_generated/api";
import { coachToolCatalog } from "./coachTools";
import { preferredWeightUnit } from "./coachAppSettings";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const makeTester = () => convexTest(schema, modules);

async function twoUsers(t: ReturnType<typeof makeTester>) {
  return await t.run(async (ctx) => ({
    a: await ctx.db.insert("users", {}),
    b: await ctx.db.insert("users", {}),
  }));
}

describe("sgym_get_body_weight / sgym_set_body_weight", () => {
  it("reports clearly when no weigh-in exists", async () => {
    const t = makeTester();
    const { a } = await twoUsers(t);
    const result = await t.query(api.mcp.bodyWeight, { caller: { subject: `${a}|mcp` } });
    expect(result.hasEntries).toBe(false);
  });

  it("logs lb and kg weigh-ins that appear in the app's weight progress", async () => {
    const t = makeTester();
    const { a } = await twoUsers(t);
    const caller = { subject: `${a}|mcp` };
    const first = await t.mutation(api.mcp.setBodyWeight, {
      caller, weight: 180, unit: "lb", recordedAt: "2026-12-01T08:00:00.000Z",
    });
    expect(first).toMatchObject({ created: true, entry: { weightLb: 180, unit: "lb", recordedAt: "2026-12-01T08:00:00.000Z" } });
    const second = await t.mutation(api.mcp.setBodyWeight, { caller, weight: 80, unit: "kg" });
    expect(second.entry.weightLb).toBe(176.4);
    expect(second.entry.weightKg).toBe(80);
    expect(second.entry.weight).toBe(80);

    const progress = await t.withIdentity({ subject: `${a}|session` }).query(api.home.weightProgress, {});
    expect(progress.latestWeightLb).toBe(176.4);
    expect(progress.previousWeightLb).toBe(180);
    expect(progress.entries).toHaveLength(2);

    const asKg = await t.query(api.mcp.bodyWeight, { caller, unit: "kg" });
    if (!asKg.hasEntries) throw new Error("expected entries");
    expect(asKg.latest.weight).toBe(80);
    expect(asKg.latest.unit).toBe("kg");
    expect(asKg.previous?.weightLb).toBe(180);
    expect(asKg.changeSincePrevious).toBe(-1.6);
    expect(asKg.entries.map((entry) => entry.weightLb)).toEqual([176.4, 180]);

    const asLb = await t.query(api.mcp.bodyWeight, { caller, limit: 1 });
    if (!asLb.hasEntries) throw new Error("expected entries");
    expect(asLb.unit).toBe("lb");
    expect(asLb.latest.weight).toBe(176.4);
    expect(asLb.entries).toHaveLength(1);
    expect(asLb.changeSinceOldestReturned).toBeNull();
  });

  it("uses the app's range validation and rejects future dates", async () => {
    const t = makeTester();
    const { a } = await twoUsers(t);
    const caller = { subject: `${a}|mcp` };
    await expect(t.mutation(api.mcp.setBodyWeight, { caller, weight: 0 })).rejects.toThrow("greater than 0");
    await expect(t.mutation(api.mcp.setBodyWeight, { caller, weight: -5, unit: "kg" })).rejects.toThrow("greater than 0");
    await expect(t.mutation(api.mcp.setBodyWeight, { caller, weight: 1401 })).rejects.toThrow("outside the allowed range");
    await expect(t.mutation(api.mcp.setBodyWeight, { caller, weight: 700, unit: "kg" })).rejects.toThrow("outside the allowed range");
    await expect(t.mutation(api.mcp.setBodyWeight, { caller, weight: 80, unit: "kg", recordedAt: "tomorrow-ish" })).rejects.toThrow("Could not parse");
    await expect(t.mutation(api.mcp.setBodyWeight, {
      caller, weight: 80, unit: "kg", recordedAt: new Date(Date.now() + 3 * 86_400_000).toISOString(),
    })).rejects.toThrow("future");
    expect(await t.run((ctx) => ctx.db.query("userWeightEntries").collect())).toHaveLength(0);
  });

  it("does not duplicate an identical undated retry", async () => {
    const t = makeTester();
    const { a } = await twoUsers(t);
    const caller = { subject: `${a}|mcp` };
    const first = await t.mutation(api.mcp.setBodyWeight, { caller, weight: 82, unit: "kg" });
    const retry = await t.mutation(api.mcp.setBodyWeight, { caller, weight: 82, unit: "kg" });
    expect(first.created).toBe(true);
    expect(retry.created).toBe(false);
    expect(retry.entry.id).toBe(first.entry.id);
    expect(await t.run((ctx) => ctx.db.query("userWeightEntries").collect())).toHaveLength(1);
  });

  it("only reads and writes the calling user's weigh-ins", async () => {
    const t = makeTester();
    const { a, b } = await twoUsers(t);
    await t.mutation(api.mcp.setBodyWeight, { caller: { subject: `${a}|mcp` }, weight: 200 });
    expect((await t.query(api.mcp.bodyWeight, { caller: { subject: `${b}|mcp` } })).hasEntries).toBe(false);
    await t.mutation(api.mcp.setBodyWeight, { caller: { subject: `${b}|mcp` }, weight: 150 });
    const rows = await t.run((ctx) => ctx.db.query("userWeightEntries").collect());
    expect(rows.filter((row) => row.userId === a).map((row) => row.weightLb)).toEqual([200]);
    expect(rows.filter((row) => row.userId === b).map((row) => row.weightLb)).toEqual([150]);
    await expect(t.mutation(api.mcp.setBodyWeight, { caller: { subject: "not-a-user|mcp" }, weight: 150 })).rejects.toThrow();
  });
});

describe("Coach catalog", () => {
  it("offers the read tool to everyone and the write tool only to signed-in users", () => {
    const readOnly = coachToolCatalog(true).map((tool) => tool.name);
    const full = coachToolCatalog(false).map((tool) => tool.name);
    expect(readOnly).toContain("sgym_get_body_weight");
    expect(readOnly).not.toContain("sgym_set_body_weight");
    expect(full).toEqual(expect.arrayContaining(["sgym_get_body_weight", "sgym_set_body_weight"]));
  });

  it("reads the preferred weight unit from the app settings snapshot", () => {
    expect(preferredWeightUnit(JSON.stringify({ appSettings: { weightUnit: "kg" } }))).toBe("kg");
    expect(preferredWeightUnit(JSON.stringify({ weightUnit: "lb" }))).toBe("lb");
    expect(preferredWeightUnit(JSON.stringify({ weightUnit: "stone" }))).toBeUndefined();
    expect(preferredWeightUnit("not json")).toBeUndefined();
    expect(preferredWeightUnit(undefined)).toBeUndefined();
  });
});
