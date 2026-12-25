import { convexTest } from "convex-test";
import { expect, test } from "vitest";
import { api, internal } from "../convex/_generated/api";
import schema from "../convex/schema";

const modules = import.meta.glob("../convex/**/*.ts");

async function fixture() {
  const t = convexTest(schema, modules);
  const users = await t.run(async ctx => {
    const owner = await ctx.db.insert("users", { name: "New athlete" });
    const existing = await ctx.db.insert("users", { name: "Existing athlete" });
    const guest = await ctx.db.insert("users", { email: "test@gmail.com" });
    await ctx.db.insert("coachMemories", {
      userId: owner, revision: 0, entries: [], trainingSetupPending: true,
    });
    return { owner, existing, guest };
  });
  return {
    t, users,
    athlete: t.withIdentity({ subject: `${users.owner}|session` }),
    existing: t.withIdentity({ subject: `${users.existing}|session` }),
    guest: t.withIdentity({ subject: `${users.guest}|session` }),
  };
}

test("skip is account-wide and older accounts can start setup in settings", async () => {
  const { t, users, athlete, existing } = await fixture();
  expect(await athlete.query(api.coachMemory.trainingSetup)).toEqual({ pending: true, answers: {} });
  expect(await existing.query(api.coachMemory.trainingSetup)).toEqual({ pending: false, answers: {} });
  await athlete.mutation(api.coachMemory.skipTrainingSetup);
  expect(await t.withIdentity({ subject: `${users.owner}|new-session` }).query(api.coachMemory.trainingSetup))
    .toEqual({ pending: false, answers: {} });
  await existing.mutation(api.coachMemory.saveTrainingSetup, { answers: { goal: "Build strength" } });
  expect(await existing.query(api.coachMemory.trainingSetup)).toEqual({
    pending: false, answers: { goal: "Build strength" },
  });
  expect(await athlete.query(api.coachMemory.list)).toEqual({ revision: 0, entries: [] });
});

test("setup saves private Coach context, replaces its own answers, and respects memory deletion", async () => {
  const { t, users, athlete, existing } = await fixture();
  await athlete.mutation(api.coachMemory.save, { kind: "preference", text: "Trains in the morning" });
  const answers = {
    goal: "  Get   stronger ", experience: "Less than a year", days: "3",
    equipment: "Dumbbells", favorites: "Rows", weightLb: "175.5", heightCm: "178",
  };
  await athlete.mutation(api.coachMemory.saveTrainingSetup, { answers });
  expect(await athlete.query(api.coachMemory.trainingSetup)).toEqual({
    pending: false, answers: { ...answers, goal: "Get stronger" },
  });
  const memory = await t.query(internal.coachMemory.loadOwned, { userId: users.owner });
  expect(memory?.entries.map(entry => entry.text)).toEqual([
    "Trains in the morning", "Training goal: Get stronger", "Training experience: Less than a year",
    "Preferred training days per week: 3", "Available equipment: Dumbbells", "Favorite exercises: Rows",
    "Body weight reported at setup: 175.5 lb", "Height: 178 cm",
  ]);
  expect(memory?.entries.every(entry => !("setup" in entry))).toBe(true);
  expect(await existing.query(api.coachMemory.list)).toEqual({ revision: 0, entries: [] });
  await athlete.mutation(api.coachMemory.saveTrainingSetup, { answers });
  expect(await athlete.query(api.coachMemory.list)).toEqual(memory);

  await athlete.mutation(api.coachMemory.saveTrainingSetup, { answers: { goal: "Build muscle", days: "4" } });
  const updated = await athlete.query(api.coachMemory.list);
  expect(updated.entries.map(entry => entry.text)).toEqual([
    "Trains in the morning", "Training goal: Build muscle", "Preferred training days per week: 4",
  ]);
  await athlete.mutation(api.coachMemory.remove, { id: updated.entries[1].id });
  expect((await athlete.query(api.coachMemory.trainingSetup)).answers).toEqual({ days: "4" });
  await athlete.mutation(api.coachMemory.clear);
  expect(await athlete.query(api.coachMemory.trainingSetup)).toEqual({ pending: false, answers: {} });
  expect((await t.query(internal.coachMemory.loadOwned, { userId: users.owner }))?.entries).toEqual([]);
});

test("guests cannot read or write and invalid submissions leave the setup pending", async () => {
  const { t, athlete, guest } = await fixture();
  expect(await guest.query(api.coachMemory.trainingSetup)).toBeNull();
  expect(await t.query(api.coachMemory.trainingSetup)).toBeNull();
  await expect(guest.mutation(api.coachMemory.saveTrainingSetup, { answers: { days: "3" } })).rejects.toThrow("personal account");
  await expect(t.mutation(api.coachMemory.skipTrainingSetup)).rejects.toThrow("personal account");
  for (const answers of [{ days: "8" }, { heightCm: "Infinity" }, { weightLb: "-1" }, { goal: " " }]) {
    await expect(athlete.mutation(api.coachMemory.saveTrainingSetup, { answers })).rejects.toThrow();
  }
  expect(await athlete.query(api.coachMemory.trainingSetup)).toEqual({ pending: true, answers: {} });
});
