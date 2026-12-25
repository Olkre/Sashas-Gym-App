/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { describe, expect, it } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const makeTester = () => convexTest(schema, modules);
type Tester = ReturnType<typeof makeTester>;

async function seed(t: Tester) {
  return await t.run(async (ctx) => {
    const now = Date.now();
    const userId = await ctx.db.insert("users", {});
    const partnerId = await ctx.db.insert("users", {});
    const exercise = (name: string) =>
      ctx.db.insert("exercises", { name, exerciseType: "barbell", isArchived: false, createdAt: now, updatedAt: now });
    const bench = await exercise("Bench Press");
    const row = await exercise("T-bar Row");
    const curl = await exercise("Hammer Curl");
    const session = (owner: typeof userId) =>
      ctx.db.insert("gymSessions", { userId: owner, status: "active", startedAt: now - 60_000, createdAt: now, updatedAt: now, totalSets: 0 });
    return { userId, partnerId, bench, row, curl, sessionId: await session(userId), partnerSessionId: await session(partnerId) };
  });
}

async function addRow(
  t: Tester,
  sessionId: Id<"gymSessions">,
  exerciseId: Id<"exercises">,
  order: number,
  sets: Array<{ reps: number; weightLb: number }>,
) {
  return await t.run(async (ctx) => {
    const now = Date.now();
    const id = await ctx.db.insert("sessionExercises", { sessionId, exerciseId, order, createdAt: now, updatedAt: now });
    for (const [index, set] of sets.entries()) {
      await ctx.db.insert("exerciseSets", {
        sessionId, sessionExerciseId: id, order: index + 1, metrics: { kind: "strength", ...set }, createdAt: now, updatedAt: now,
      });
    }
    return id;
  });
}

const names = (t: Tester, sessionId: Id<"gymSessions">) =>
  t.run(async (ctx) => {
    const rows = await ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).collect();
    return Promise.all(rows.map(async (row) => (await ctx.db.get(row.exerciseId))!.name));
  });

// What the iOS end-of-workout flow sends: no exercises and no pruning.
const iosFinish = (sessionId: Id<"gymSessions">) => ({
  sessionId, endedAt: Date.now(), complete: true, pruneMissingExercises: false, removedSessionExerciseIds: [], exercises: [],
});

describe("live set suggestions", () => {
  it("queues sets privately, accepts them once, and drops dismissed and unfinished suggestions", async () => {
    const t = makeTester();
    const { userId, partnerId, sessionId, partnerSessionId, bench } = await seed(t);
    const sessionExerciseId = await addRow(t, sessionId, bench, 1, [{ reps: 0, weightLb: 0 }]);
    const partnerRow = await addRow(t, partnerSessionId, bench, 1, []);
    const owner = t.withIdentity({ subject: `${userId}|session` });
    const partner = t.withIdentity({ subject: `${partnerId}|session` });
    const caller = { subject: `${userId}|mcp` };

    const { suggestions } = await t.mutation(internal.mcp.suggestSetsInUnfinishedSession, {
      caller, sessionExerciseId,
      sets: [{ role: "warmup", reps: 8, weightLb: 95 }, { reps: 5, weightLb: 135 }, { reps: 5, weightLb: 135 }],
    });
    expect(new Set(suggestions.map((set) => set.suggestionId)).size).toBe(3);
    const read = () => owner.query(api.sessions.getMineByIdWithSets, { sessionId });
    const draft = (await read())!.exercises[0];
    expect(draft.setSuggestions).toEqual(suggestions);
    expect(draft.sets.map((set: { metrics: unknown }) => set.metrics)).toEqual([{ kind: "strength", reps: 0, weightLb: 0 }]);
    expect(await partner.query(api.sessions.getMineByIdWithSets, { sessionId })).toBeNull();
    const unfinished = await t.query(internal.home.unfinishedSessionForUser, { userId });
    expect(unfinished.hasUnfinished && unfinished.session.exercises[0].setSuggestions).toEqual(suggestions);
    expect(await t.run(async (ctx) => (await ctx.db.get(partnerRow))?.setSuggestions === undefined)).toBe(true);

    const accept = {
      sessionExerciseId, suggestionId: suggestions[0].suggestionId,
      accept: { clientSetId: "device-set-1", metrics: { kind: "strength" as const, reps: 9, weightLb: 95 } },
    };
    await expect(partner.mutation(api.sessions.resolveSetSuggestion, accept)).rejects.toThrow("Exercise not found");
    await expect(t.mutation(api.sessions.resolveSetSuggestion, accept)).rejects.toThrow("Unauthorized");
    const accepted = await owner.mutation(api.sessions.resolveSetSuggestion, accept);
    expect(accepted.setId).toBe(draft.sets[0]._id);
    expect(await owner.mutation(api.sessions.resolveSetSuggestion, accept)).toEqual(accepted);
    await expect(owner.mutation(api.sessions.resolveSetSuggestion, {
      ...accept, accept: { ...accept.accept, clientSetId: "other-device-set" },
    })).rejects.toThrow("no longer pending");

    const dismiss = { sessionExerciseId, suggestionId: suggestions[1].suggestionId };
    await owner.mutation(api.sessions.resolveSetSuggestion, dismiss);
    await owner.mutation(api.sessions.resolveSetSuggestion, dismiss);
    const updated = (await read())!.exercises[0];
    expect(updated.setSuggestions).toEqual([suggestions[2]]);
    expect(updated.sets.map((set: { metrics: unknown }) => set.metrics)).toEqual([
      { kind: "strength", reps: 9, weightLb: 95 }, { kind: "strength", reps: 0, weightLb: 0 },
    ]);

    await owner.mutation(api.sessions.commitWorkoutSnapshot, iosFinish(sessionId));
    expect((await read())!.exercises[0].setSuggestions).toBeUndefined();
    expect(await t.run(async (ctx) => (await ctx.db.get(sessionId))?.totalSets)).toBe(1);
    await expect(t.mutation(internal.mcp.suggestSetsInUnfinishedSession, {
      caller, sessionExerciseId, sets: [{ reps: 5 }],
    })).rejects.toThrow("No active workout. Call sgym_start_session first.");
  });

  it("rejects other users' exercises and invalid metric batches without creating suggestions", async () => {
    const t = makeTester();
    const { userId, sessionId, partnerSessionId, bench } = await seed(t);
    const row = await addRow(t, sessionId, bench, 1, []);
    const partnerRow = await addRow(t, partnerSessionId, bench, 1, []);
    const caller = { subject: `${userId}|mcp` };
    await expect(t.mutation(internal.mcp.suggestSetsInUnfinishedSession, {
      caller, sessionExerciseId: partnerRow, sets: [{ reps: 5 }],
    })).rejects.toThrow("Exercise not found in the active workout");
    await expect(t.mutation(internal.mcp.suggestSetsInUnfinishedSession, {
      caller, sessionExerciseId: row, sets: [{ reps: 5 }, { durationMinutes: 5 }],
    })).rejects.toThrow("does not apply");
    expect(await t.run(async (ctx) => (await ctx.db.get(row))?.setSuggestions === undefined)).toBe(true);
  });
});

describe("finishing a workout drops exercises without sets", () => {
  it("removes planned and blank-only exercises but keeps logged ones", async () => {
    const t = makeTester();
    const { userId, bench, row, curl, sessionId } = await seed(t);
    await addRow(t, sessionId, bench, 1, [{ reps: 6, weightLb: 135 }, { reps: 4, weightLb: 205 }]);
    await addRow(t, sessionId, row, 2, []);
    await addRow(t, sessionId, curl, 3, [{ reps: 0, weightLb: 0 }]);
    const asUser = t.withIdentity({ subject: `${userId}|session` });

    await asUser.mutation(api.sessions.commitWorkoutSnapshot, iosFinish(sessionId));

    expect(await names(t, sessionId)).toEqual(["Bench Press"]);
    const finished = await t.run(async (ctx) => ctx.db.get(sessionId));
    expect(finished?.status).toBe("completed");
    expect(finished?.totalSets).toBe(2);
    const sets = await t.run(async (ctx) => ctx.db.query("exerciseSets").withIndex("by_session", (q) => q.eq("sessionId", sessionId)).collect());
    expect(sets).toHaveLength(2);
  });

  it("keeps planned exercises while the workout is still in progress", async () => {
    const t = makeTester();
    const { userId, bench, row, sessionId } = await seed(t);
    await addRow(t, sessionId, bench, 1, [{ reps: 6, weightLb: 135 }]);
    await addRow(t, sessionId, row, 2, []);
    const asUser = t.withIdentity({ subject: `${userId}|session` });

    await asUser.mutation(api.sessions.commitWorkoutSnapshot, { ...iosFinish(sessionId), complete: false });

    expect(await names(t, sessionId)).toEqual(["Bench Press", "T-bar Row"]);
  });

  it("only looks at the finishing session in a shared workout", async () => {
    const t = makeTester();
    const { userId, partnerId, bench, row, sessionId, partnerSessionId } = await seed(t);
    await t.run(async (ctx) => {
      await ctx.db.insert("sessionInvites", {
        hostUserId: userId, friendUserId: partnerId, hostSessionId: sessionId, friendSessionId: partnerSessionId,
        status: "accepted", createdAt: Date.now(),
      });
    });
    // Both phones have both exercises; each person only lifted one of them.
    await addRow(t, sessionId, bench, 1, [{ reps: 5, weightLb: 225 }]);
    await addRow(t, sessionId, row, 2, []);
    await addRow(t, partnerSessionId, bench, 1, []);
    await addRow(t, partnerSessionId, row, 2, [{ reps: 8, weightLb: 100 }]);

    await t.withIdentity({ subject: `${userId}|session` }).mutation(api.sessions.commitWorkoutSnapshot, iosFinish(sessionId));

    expect(await names(t, sessionId)).toEqual(["Bench Press"]);
    // The partner is still training: their rows, including the one empty for now, are untouched.
    expect(await names(t, partnerSessionId)).toEqual(["Bench Press", "T-bar Row"]);
    const partnerSets = await t.run(async (ctx) => ctx.db.query("exerciseSets").withIndex("by_session", (q) => q.eq("sessionId", partnerSessionId)).collect());
    expect(partnerSets).toHaveLength(1);
  });

  it("hides empty rows of an already finished workout without deleting them", async () => {
    const t = makeTester();
    const { userId, bench, row, sessionId } = await seed(t);
    await addRow(t, sessionId, bench, 1, [{ reps: 6, weightLb: 135 }]);
    await addRow(t, sessionId, row, 2, []);
    await t.run(async (ctx) => ctx.db.patch(sessionId, { status: "completed", endedAt: Date.now() }));
    const asUser = t.withIdentity({ subject: `${userId}|session` });

    const detail = await asUser.query(api.sessions.getByIdWithSets, { sessionId });

    expect(detail?.exercises.map((exercise: { exerciseName: string }) => exercise.exerciseName)).toEqual(["Bench Press"]);
    expect(await names(t, sessionId)).toEqual(["Bench Press", "T-bar Row"]);
  });

  it("drops them when the workout is ended through endSession", async () => {
    const t = makeTester();
    const { userId, bench, row, sessionId } = await seed(t);
    await addRow(t, sessionId, bench, 1, [{ reps: 6, weightLb: 135 }]);
    await addRow(t, sessionId, row, 2, []);

    await t.withIdentity({ subject: `${userId}|session` }).mutation(api.home.endSession, { sessionId });

    expect(await names(t, sessionId)).toEqual(["Bench Press"]);
  });

  it("leaves empty rows of old finished workouts out of the history list", async () => {
    const t = makeTester();
    const { userId, bench, row, sessionId } = await seed(t);
    await addRow(t, sessionId, bench, 1, [{ reps: 6, weightLb: 135 }]);
    await addRow(t, sessionId, row, 2, []);
    await t.run(async (ctx) => ctx.db.patch(sessionId, { status: "completed", endedAt: Date.now(), totalSets: 1 }));

    const list = await t.withIdentity({ subject: `${userId}|session` })
      .query(api.sessions.listMineSummaries, { paginationOpts: { numItems: 10, cursor: null } });

    expect(list.page[0].exercises.map((exercise) => exercise.exerciseName)).toEqual(["Bench Press"]);
    expect(await names(t, sessionId)).toEqual(["Bench Press", "T-bar Row"]);
  });
});
