/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { afterEach, describe, expect, it, vi } from "vitest";
import { internal } from "./_generated/api";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
afterEach(() => vi.unstubAllEnvs());

describe("private test-account copy helpers", () => {
  it("rejects copies when no source owner is configured", async () => {
    vi.stubEnv("SGYM_TEST_COPY_SOURCE_EMAIL", "");
    const t = convexTest(schema, modules);
    const args = { sourceEmail: "owner@example.com", targetEmail: "test@gmail.com" };
    const sessionId = await t.run(async ctx => {
      const userId = await ctx.db.insert("users", { email: args.sourceEmail });
      return ctx.db.insert("gymSessions", { userId, status: "completed", startedAt: 1, createdAt: 1, updatedAt: 1 });
    });
    await expect(t.mutation(internal.users.copyWorkoutDataForTestUser, args)).rejects.toThrow("only enabled for the test user");
    await expect(t.mutation(internal.users.copyWorkoutSessionToTestUser, { ...args, sessionId })).rejects.toThrow("only enabled for the test user");
    await expect(t.mutation(internal.users.copyWorkoutSessionsToTestUser, { ...args, sessionIds: [sessionId] })).rejects.toThrow("only enabled for the test user");
    vi.stubEnv("SGYM_TEST_COPY_SOURCE_EMAIL", "other@example.com");
    await expect(t.mutation(internal.users.copyWorkoutDataForTestUser, args)).rejects.toThrow("only enabled for the test user");
  });
});
