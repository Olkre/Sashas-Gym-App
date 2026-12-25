/// <reference types="vite/client" />
import type { FunctionReturnType } from "convex/server";
import type { QueryCtx } from "./_generated/server";
import { convexTest } from "convex-test";
import { describe, expect, it, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { list } from "./communityFeed";

const modules = import.meta.glob("./**/*.ts");
const firstPage = { paginationOpts: { cursor: null, numItems: 6 } };
type FeedQuery = {
  _handler: (ctx: QueryCtx, args: typeof firstPage) => Promise<FunctionReturnType<typeof api.communityFeed.list>>;
};

async function setup() {
  const t = convexTest(schema, modules);
  const fixture = await t.run(async (ctx) => {
    const owner = await ctx.db.insert("users", { email: "owner@example.invalid" });
    const viewer = await ctx.db.insert("users", { name: "Viewer" });
    const other = await ctx.db.insert("users", { name: "Other" });
    const profile = await ctx.db.insert("profiles", {
      userId: owner, role: "user", canManageUsers: false, canViewAnalytics: false,
      canManageContent: false, createdAt: 1, updatedAt: 1,
    });
    const exerciseId = await ctx.db.insert("exercises", {
      name: "Bench Press", exerciseType: "barbell", isArchived: false, createdAt: 1, updatedAt: 1,
    });
    const session = async (startedAt: number, weightLb: number, reps: number, status: "completed" | "active" | "cancelled" = "completed") => {
      const sessionId = await ctx.db.insert("gymSessions", {
        userId: owner, status, startedAt, endedAt: startedAt + 1_800_000, title: "Push day",
        notes: "Private note", createdAt: 1, updatedAt: 1,
      });
      const sessionExerciseId = await ctx.db.insert("sessionExercises", {
        sessionId, exerciseId, order: 1, createdAt: 1, updatedAt: 1,
      });
      await ctx.db.insert("exerciseSets", {
        sessionId, sessionExerciseId, order: 1, metrics: { kind: "strength", weightLb, reps },
        createdAt: 1, updatedAt: 1,
      });
      return sessionId;
    };
    return {
      owner, viewer, other, profile,
      earlier: await session(2_000_000, 100, 5),
      weightRecord: await session(4_000_000, 120, 4),
      repRecord: await session(6_000_000, 120, 5),
      active: await session(8_000_000, 500, 20, "active"),
      cancelled: await session(10_000_000, 500, 20, "cancelled"),
    };
  });
  return {
    t, ...fixture,
    asViewer: t.withIdentity({ subject: `${fixture.viewer}|session` }),
    asOther: t.withIdentity({ subject: `${fixture.other}|session` }),
    asOwner: t.withIdentity({ subject: `${fixture.owner}|session` }),
  };
}

describe("community workout feed", () => {
  it("paginates completed workouts and uses only earlier completed sessions for PRs", async () => {
    const { t, asViewer, earlier, weightRecord, repRecord } = await setup();
    expect((await t.query(api.communityFeed.list, firstPage)).page).toEqual([]);
    const result = await asViewer.query(api.communityFeed.list, { paginationOpts: { cursor: null, numItems: 2 } });
    expect(result.page.map((post) => post.id)).toEqual([repRecord, weightRecord]);
    expect(result.page[0]).toMatchObject({
      title: "Push day", userName: "Member", durationMinutes: 30, setsCount: 1,
      exerciseNames: ["Bench Press"], recentRecords: false,
      records: [{ exerciseName: "Bench Press", weightLb: 120, reps: 5, kind: "reps" }],
    });
    expect(result.page[0]).not.toHaveProperty("notes");
    expect(JSON.stringify(result.page)).not.toContain("owner@example.invalid");
    expect(result.page[1].records).toEqual([{ exerciseName: "Bench Press", weightLb: 120, reps: 4, kind: "weight" }]);
    const next = await asViewer.query(api.communityFeed.list, { paginationOpts: { cursor: result.continueCursor, numItems: 2 } });
    expect(next.page.map((post) => post.id)).toEqual([earlier]);
    expect(next.page[0].records).toEqual([]);
  });

  it("reads each overlapping workout once per feed page and reflects historical edits", async () => {
    const { t, owner, viewer, repRecord, earlier } = await setup();
    await t.run(async ({ db }) => {
      const originalExercise = await db.query("exercises").first();
      for (let index = 0; index < 27; index++) {
        const sessionId = await db.insert("gymSessions", {
          userId: owner, status: "completed", startedAt: index + 1, createdAt: 1, updatedAt: 1,
        });
        const sessionExerciseId = await db.insert("sessionExercises", {
          sessionId, exerciseId: originalExercise!._id, order: 1, createdAt: 1, updatedAt: 1,
        });
        await db.insert("exerciseSets", {
          sessionId, sessionExerciseId, order: 1, metrics: { kind: "strength", weightLb: 50, reps: 5 },
          createdAt: 1, updatedAt: 1,
        });
      }
    });

    const measure = () => t.run(async (ctx) => {
      let rowReads = 0;
      const db = Object.create(ctx.db) as typeof ctx.db;
      db.query = (table) => {
        const query = ctx.db.query(table);
        if (table === "sessionExercises" || table === "exerciseSets") {
          const withIndex = query.withIndex.bind(query);
          query.withIndex = (...args) => {
            const indexed = withIndex(...args);
            const take = indexed.take.bind(indexed);
            indexed.take = async (count) => {
              const rows = await take(count);
              rowReads += rows.length;
              return rows;
            };
            return indexed;
          };
        }
        return query;
      };
      const result = await (list as unknown as FeedQuery)._handler({
        ...ctx, db, auth: { getUserIdentity: async () => ({ subject: `${viewer}|session`, issuer: "test", tokenIdentifier: "viewer" }) },
      }, firstPage);
      return { result, rowReads };
    });

    const beforeEdit = await measure();
    expect(beforeEdit.rowReads).toBe(60);
    expect(beforeEdit.result.page[0]).toMatchObject({ id: repRecord, records: [{ kind: "reps" }] });
    await t.run(async ({ db }) => {
      const previous = await db.query("exerciseSets").withIndex("by_session", (q) => q.eq("sessionId", earlier)).unique();
      await db.patch(previous!._id, { metrics: { kind: "strength", weightLb: 200, reps: 5 } });
    });
    expect((await measure()).result.page[0].records).toEqual([]);
  });

  it("labels records against the comparison window as recent bests", async () => {
    const { t, asViewer, owner, earlier, repRecord } = await setup();
    await t.run(async (ctx) => {
      for (let index = 0; index < 24; index += 1) {
        await ctx.db.insert("gymSessions", {
          userId: owner, status: "completed", startedAt: index + 1, createdAt: 1, updatedAt: 1,
        });
      }
      expect(await ctx.db.get(earlier)).not.toBeNull();
    });
    const newest = (await asViewer.query(api.communityFeed.list, firstPage)).page[0];
    expect(newest).toMatchObject({ id: repRecord, recentRecords: true, records: [{ kind: "reps" }] });
  });

  it("sets, changes, and removes one reaction per viewer and purges deleted reactions", async () => {
    const { t, asOwner, asViewer, asOther, viewer, weightRecord: sessionId } = await setup();
    const like = { sessionId, reaction: "like" as const };
    await expect(t.mutation(api.communityFeed.setReaction, like)).rejects.toThrow("Sign in");
    await expect(asOwner.mutation(api.communityFeed.setReaction, like)).rejects.toThrow("Workout unavailable");
    expect(await asViewer.mutation(api.communityFeed.setReaction, like)).toEqual({ myReaction: "like", counts: { like: 1, strong: 0, fire: 0 } });
    await asViewer.mutation(api.communityFeed.setReaction, like);
    await asOther.mutation(api.communityFeed.setReaction, like);
    expect(await asViewer.mutation(api.communityFeed.setReaction, { sessionId, reaction: "fire" })).toEqual({
      myReaction: "fire", counts: { like: 1, strong: 0, fire: 1 },
    });
    expect(await asViewer.mutation(api.communityFeed.setReaction, { sessionId })).toEqual({
      myReaction: null, counts: { like: 1, strong: 0, fire: 0 },
    });
    await asViewer.mutation(api.communityFeed.setReaction, { sessionId, reaction: "strong" });
    await t.mutation(internal.communityFeed.purgeReactions, { target: { userId: viewer } });
    const ownerPost = (await asOwner.query(api.communityFeed.list, firstPage)).page.find((post) => post.id === sessionId);
    expect(ownerPost).toMatchObject({ canReact: false, myReaction: null, counts: { like: 1, strong: 0, fire: 0 } });
    vi.useFakeTimers();
    try {
      await asOwner.mutation(api.sessions.deleteSession, { sessionId });
      expect((await asOther.query(api.communityFeed.list, firstPage)).page.some((post) => post.id === sessionId)).toBe(false);
      await expect(asOther.mutation(api.communityFeed.setReaction, like)).rejects.toThrow("Workout unavailable");
      await t.finishAllScheduledFunctions(vi.runAllTimers);
    } finally {
      vi.useRealTimers();
    }
    expect(await t.run((ctx) => ctx.db.query("workoutReactions").take(1))).toEqual([]);
  });

  it("enforces private profiles and blocks in either direction on reads and writes", async () => {
    const { t, asViewer, asOwner, profile, owner, viewer, active, cancelled, weightRecord: sessionId } = await setup();
    const react = (id = sessionId) => asViewer.mutation(api.communityFeed.setReaction, { sessionId: id, reaction: "like" });
    for (const unavailable of [active, cancelled]) {
      await expect(react(unavailable)).rejects.toThrow("Workout unavailable");
    }
    await t.run((ctx) => ctx.db.patch(profile, { isPrivate: true }));
    expect((await asOwner.query(api.communityFeed.list, firstPage)).page).toEqual([]);
    expect((await asViewer.query(api.communityFeed.list, firstPage)).page).toEqual([]);
    await expect(react()).rejects.toThrow("Workout unavailable");
    await t.run((ctx) => ctx.db.patch(profile, { isPrivate: false }));
    for (const [userId, blockedUserId] of [[owner, viewer], [viewer, owner]]) {
      const block = await t.run((ctx) => ctx.db.insert("userBlocks", { userId, blockedUserId, createdAt: 1 }));
      expect((await asViewer.query(api.communityFeed.list, firstPage)).page).toEqual([]);
      await expect(react()).rejects.toThrow("Workout unavailable");
      await t.run((ctx) => ctx.db.delete(block));
    }
    await expect(react()).resolves.toMatchObject({ myReaction: "like" });
  });
});
