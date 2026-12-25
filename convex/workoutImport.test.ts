/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { describe, expect, it } from "vitest";
import { api } from "./_generated/api";
import schema from "./schema";
import { parseWorkoutExport } from "./workoutImport";

const modules = import.meta.glob("./**/*.ts");
const start = "2025-01-17T21:30:01.523Z";

function json(name = "Plank", id?: string) {
  return JSON.stringify({
    app: "SGym", version: 1, weightUnit: "lb",
    workouts: [{
      id, title: "Evening session", startedAt: start, endedAt: "2025-01-17T22:02:00Z",
      notes: "Session note",
      exercises: [{ name, type: "holds", notes: "Exercise note", sets: [{ kind: "holds", durationSeconds: 30, quality: 90, restSeconds: 20, notes: "Set note" }] }],
    }],
  });
}

async function setup() {
  const t = convexTest(schema, modules);
  const [user, other, exercise] = await t.run(async ({ db }) => [
    await db.insert("users", { name: "Importer" }),
    await db.insert("users", { name: "Other" }),
    await db.insert("exercises", { name: "Plank", exerciseType: "holds", isArchived: false, createdAt: 1, updatedAt: 1 }),
  ] as const);
  return { t, user, other, exercise, account: t.withIdentity({ subject: `${user}|session` }) };
}

describe("SGym workout export import", () => {
  it("parses multiline CSV, local timestamps, separate sessions, repeated rows and kg-only loads", () => {
    const header = "date,workout,workout_notes,duration_minutes,exercise,exercise_type,set,reps,weight_kg,set_notes";
    const { workouts, unit } = parseWorkoutExport(
      header + '\r\n2025-01-17 16:30:01,Lift,"first\r\nsecond",25,Bench Press,barbell,1,5,60,"felt ""good"""' +
      '\r\n2025-01-17 16:30:01,Lift,"first\r\nsecond",25,Bench Press,barbell,1,8,55,' +
      '\r\n2025-01-17 18:30:01,Lift,,22,Bench Press,barbell,1,5,60,',
      "America/New_York",
    );
    expect(unit).toMatch(/^kg/);
    expect(workouts).toHaveLength(2);
    expect(workouts[0]).toMatchObject({
      startedAt: Date.parse(start.slice(0, 19) + "Z"), notes: "first\r\nsecond",
      exercises: [{ sets: [{ reps: 5, notes: 'felt "good"' }] }, { sets: [{ reps: 8 }] }],
    });
    expect(workouts[0].exercises[0].sets[0].weightLb).toBeCloseTo(132.277, 3);
  });

  it("previews without writes, preserves hold metrics and notes, and deduplicates concurrent retries within the account", async () => {
    const { t, user, other, account, exercise } = await setup();
    const args = { text: json(), csvTimeZone: "UTC" };
    await expect(t.query(api.workoutImport.preview, args)).rejects.toThrow("Sign in");
    const { workouts: [preview] } = await account.query(api.workoutImport.preview, args);
    expect(preview).toMatchObject({ duplicate: false, exercises: [{ name: "Plank", match: "Plank" }] });
    expect(await t.run(({ db }) => db.query("gymSessions").collect())).toEqual([]);
    const payload = preview.payload!;
    await expect(t.mutation(api.workoutImport.save, { payload })).rejects.toThrow("Sign in");
    const results = await Promise.all([
      account.mutation(api.workoutImport.save, { payload }),
      account.mutation(api.workoutImport.save, { payload }),
    ]);
    expect(results.sort()).toEqual([false, true]);
    const { session, row, set } = await t.run(async ({ db }) => ({
      session: await db.query("gymSessions").unique(),
      row: await db.query("sessionExercises").unique(),
      set: await db.query("exerciseSets").unique(),
    }));
    expect(session).toMatchObject({ userId: user, status: "completed", startedAt: Date.parse(start), notes: "Session note" });
    expect(row).toMatchObject({ exerciseId: exercise, notes: "Exercise note" });
    expect(await account.query(api.home.recommendationHistory, {})).toEqual([{ sessionId: session!._id, startedAt: Date.parse(start), exerciseIds: [exercise] }]);
    expect(set).toMatchObject({ metrics: { kind: "holds", durationSeconds: 30, quality: 90 }, restSeconds: 20, notes: "Set note" });
    expect((await account.query(api.workoutImport.preview, args)).workouts[0]).toMatchObject({ duplicate: true, payload: null });
    const asOther = t.withIdentity({ subject: `${other}|session` });
    await expect(asOther.mutation(api.workoutImport.save, { payload })).rejects.toThrow("current account");
    expect((await asOther.query(api.workoutImport.preview, { ...args, text: json("Plank", session!._id) })).workouts[0].duplicate).toBe(false);
  });

  it("flags a missing match and keeps review actionable for other workouts", async () => {
    const { t, account } = await setup();
    const result = await account.query(api.workoutImport.preview, { text: json("Missing"), csvTimeZone: "UTC" });
    expect(result.workouts[0]).toMatchObject({ duplicate: false, payload: null, exercises: [{ name: "Missing", match: null }] });
    expect(await t.run(({ db }) => db.query("gymSessions").collect())).toEqual([]);
  });
});
