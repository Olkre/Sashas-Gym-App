/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { describe, expect, it } from "vitest";
import { api } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const makeTester = () => convexTest(schema, modules);

const NO_ACTIVE_WORKOUT = "No active workout. Call sgym_start_session first.";

describe("sgym_start_session", () => {
  it("creates an active workout and returns it unchanged on the next call", async () => {
    const t = makeTester();
    const userId = await t.run(async (ctx) => ctx.db.insert("users", {}));
    const caller = { subject: `${userId}|mcp` };
    const startedAt = Date.now() - 60_000;
    const started = await t.mutation(api.mcp.startSession, {
      caller,
      title: "  Easy run  ",
      notes: "  5K in 26:08  ",
      startedAt,
    });
    expect(started).toMatchObject({
      created: true,
      status: "active",
      startedAt,
      title: "Easy run",
      notes: "5K in 26:08",
      link: `https://sgym.fyi/app/sessions/${started.sessionId}`,
    });

    const again = await t.mutation(api.mcp.startSession, {
      caller,
      title: "Other",
      notes: "changed",
      startedAt: Date.now(),
    });
    expect(again).toMatchObject({
      created: false,
      sessionId: started.sessionId,
      startedAt,
      title: "Easy run",
      notes: "5K in 26:08",
    });
    const sessions = await t.run(async (ctx) => ctx.db.query("gymSessions").collect());
    expect(sessions).toHaveLength(1);

    const appSession = await t.withIdentity({ subject: `${userId}|session` }).mutation(api.home.createSession, { startedAt: 1 });
    expect(appSession?._id).toBe(started.sessionId);
    expect(appSession?.title).toBe("Easy run");
    expect(await t.run(async (ctx) => ctx.db.query("gymSessions").collect())).toHaveLength(1);
  });

  it("keeps a linked partner workout on the existing session", async () => {
    const t = makeTester();
    const now = Date.now();
    const { userId, sessionId, partnerSessionId } = await t.run(async (ctx) => {
      const userId = await ctx.db.insert("users", {});
      const partnerId = await ctx.db.insert("users", {});
      const open = (owner: Id<"users">, title: string) => ctx.db.insert("gymSessions", {
        userId: owner, status: "active", startedAt: now - 60_000, createdAt: now, updatedAt: now, totalSets: 0, title,
      });
      const sessionId = await open(userId, "Together");
      const partnerSessionId = await open(partnerId, "Partner");
      await ctx.db.insert("sessionInvites", {
        hostUserId: userId, friendUserId: partnerId, hostSessionId: sessionId, friendSessionId: partnerSessionId,
        status: "accepted", createdAt: now,
      });
      return { userId, sessionId, partnerSessionId };
    });

    const result = await t.mutation(api.mcp.startSession, {
      caller: { subject: `${userId}|mcp` },
      title: "Alone",
    });
    expect(result.created).toBe(false);
    expect(result.sessionId).toBe(sessionId);
    expect(result.title).toBe("Together");
    expect(result.link).toBe(`https://sgym.fyi/app/sessions/${sessionId}`);

    const invites = await t.run(async (ctx) => ctx.db.query("sessionInvites").collect());
    expect(invites).toEqual([expect.objectContaining({ hostSessionId: sessionId, friendSessionId: partnerSessionId })]);
    expect(await t.run(async (ctx) => ctx.db.query("gymSessions").collect())).toHaveLength(2);
  });

  it("tells active-workout tools to call sgym_start_session when nothing is open", async () => {
    const t = makeTester();
    const userId = await t.run(async (ctx) => ctx.db.insert("users", {}));
    const caller = { subject: `${userId}|mcp` };
    await expect(t.mutation(api.mcp.addExerciseToUnfinishedSession, { caller, exerciseName: "Running" }))
      .rejects.toThrow(NO_ACTIVE_WORKOUT);
    await expect(t.mutation(api.mcp.addSetToUnfinishedSession, { caller, exerciseName: "Running", reps: 1 }))
      .rejects.toThrow(NO_ACTIVE_WORKOUT);
    await expect(t.mutation(api.mcp.finishUnfinishedSession, { caller })).rejects.toThrow(NO_ACTIVE_WORKOUT);
  });
});
