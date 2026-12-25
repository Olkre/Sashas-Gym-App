/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { describe, expect, it } from "vitest";
import { api } from "./_generated/api";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");

async function setup() {
  const t = convexTest(schema, modules);
  const { userId } = await t.run(async (ctx) => {
    const userId = await ctx.db.insert("users", {});
    await ctx.db.insert("exercises", { name: "Weighted Dead Hang", exerciseType: "holds", isArchived: false, createdAt: 1, updatedAt: 1 });
    await ctx.db.insert("exercises", { name: "Bench Press", exerciseType: "barbell", isArchived: false, createdAt: 1, updatedAt: 1 });
    return { userId };
  });
  return { t, userId, caller: { subject: `${userId}|mcp` } };
}

describe("weighted holds", () => {
  it("lets agents add and change the added weight on a hold set in the active workout", async () => {
    const { t, caller } = await setup();
    await t.mutation(api.mcp.startSession, { caller });
    await t.mutation(api.mcp.addExerciseToUnfinishedSession, { caller, exerciseName: "Weighted Dead Hang" });
    const added = await t.mutation(api.mcp.addSetToUnfinishedSession, {
      caller, exerciseName: "Weighted Dead Hang", durationSeconds: 30, weightLb: 25,
    });
    expect(added.set).toMatchObject({ kind: "holds", durationSeconds: 30, weightLb: 25, completed: true });

    const updated = await t.mutation(api.mcp.updateSetInUnfinishedSession, {
      caller, setId: added.set.setId, weightLb: 35,
    });
    expect(updated.set).toMatchObject({ kind: "holds", durationSeconds: 30, weightLb: 35 });

    await expect(t.mutation(api.mcp.addSetToUnfinishedSession, {
      caller, exerciseName: "Weighted Dead Hang", durationSeconds: 30, weightLb: -5,
    })).rejects.toThrow("nonnegative");
    await expect(t.mutation(api.mcp.addSetToUnfinishedSession, {
      caller, exerciseName: "Weighted Dead Hang", durationSeconds: 30, effort: 5,
    })).rejects.toThrow("effort does not apply");
  });

  it("keeps the added weight when a weighted hold is logged to history", async () => {
    const { t, caller, userId } = await setup();
    await t.mutation(api.mcp.logSession, {
      caller,
      description: "Weighted hang 2x30s with 20 lb",
      exercises: [{ exerciseName: "Weighted Dead Hang", sets: [{ durationSeconds: 30, weightLb: 20 }, { durationSeconds: 25 }] }],
    });
    const sets = await t.run(async (ctx) => {
      const session = await ctx.db.query("gymSessions").withIndex("by_user_started_at", (q) => q.eq("userId", userId)).first();
      return await ctx.db.query("exerciseSets").withIndex("by_session_order", (q) => q.eq("sessionId", session!._id)).collect();
    });
    expect(sets.map((set) => set.metrics)).toEqual([
      { kind: "holds", durationSeconds: 30, quality: 100, weightLb: 20 },
      { kind: "holds", durationSeconds: 25, quality: 100 },
    ]);
  });
});
