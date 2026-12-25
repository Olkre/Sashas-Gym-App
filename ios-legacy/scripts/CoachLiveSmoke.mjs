// Optional real-provider smoke test with synthetic workouts and mocked writes.
// OPENROUTER_API_KEY must be in the environment. No user training data is read
// or modified; requests incur the selected model's normal API cost.
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { build } from "esbuild";
import { getFunctionName } from "convex/server";

if (!process.env.OPENROUTER_API_KEY) throw new Error("Set OPENROUTER_API_KEY before running the live smoke test.");
delete process.env.POSTHOG_PROJECT_TOKEN;
const model = process.env.COACH_LIVE_MODEL ?? "openai/gpt-6-luna";
const temp = await fs.mkdtemp(path.join(process.cwd(), "node_modules/.coach-live-smoke-"));
try {
  await build({ entryPoints: ["convex/coach.ts"], outdir: temp, bundle: true, packages: "external", platform: "node", format: "esm", logLevel: "silent" });
  const { runCoachChat } = await import(pathToFileURL(path.join(temp, "coach.js")));
  const caller = { subject: "fixture-owner|test" };
  const exercises = [
    { id: "fixture-bench", name: "Flat Bench Press (Barbell)", exerciseType: "barbell", icon: "ExerciseIcons/benchpress", sets: [{ order: 1, metrics: { kind: "strength", reps: 6, weightLb: 155 } }] },
    { id: "fixture-triceps", name: "Triceps Pushdown (Cable)", exerciseType: "cable", icon: "ExerciseIcons/triceppushdown", sets: [{ order: 1, metrics: { kind: "strength", reps: 12, weightLb: 40 } }] },
  ];
  const session = { id: "fixture-session", title: "Push", startedAt: Date.parse("2026-10-16T17:00:00.000Z"), endedAt: Date.parse("2026-10-16T18:00:00.000Z"), durationMinutes: 60, exercises };
  const scenarios = [
    { name: "editing", message: "Change only my last completed workout's start date to one day earlier. Preserve its time of day and leave its end timestamp unchanged.", check: (writes) => {
      const write = writes.find((write) => write.name === "mcp:editSession");
      assert.ok(write, "Coach must perform the requested edit");
      assert.equal(write.input.sessionId, session.id);
      assert.equal(Date.parse(write.input.startedAt), Date.parse("2026-10-15T17:00:00Z"));
      assert.equal(write.input.endedAt, undefined);
    } },
    { name: "planning", message: "Plan and save a 30-minute push workout for me with bench press and cable triceps work. Use my history for weights and include rest guidance.", check: (writes, result) => {
      const write = writes.find((write) => write.name === "mcp:planWorkout");
      assert.ok(write, "Coach must save the requested plan");
      assert.ok(write.input.exercises.length >= 2);
      assert.match(result.content, /:::sgym-ui workout-plan/);
      assert.match(result.content, /rest|recover|seconds|minutes/i);
      assert.ok(!writes.some((write) => write.name === "mcp:logSession"));
    } },
    { name: "PR progress", message: "Show my bench press PR progress over the past year, and explain what changed.", check: (writes, result, events) => {
      assert.equal(writes.length, 0);
      const chart = events.find((event) => event.type === "ui")?.chart;
      assert.equal(chart?.chartType, "prs");
      assert.deepEqual(chart.points.map((point) => point.value), [135, 155]);
      assert.match(result.content, /135/);
      assert.match(result.content, /155/);
    } },
  ];
  for (const scenario of scenarios.filter((scenario) => !process.env.COACH_LIVE_SCENARIO || scenario.name === process.env.COACH_LIVE_SCENARIO)) {
    const writes = [], events = [];
    const ctx = {
      auth: { getUserIdentity: async () => caller },
      runQuery: async (fn, input) => {
        const name = getFunctionName(fn);
        if (name === "coachModels:listAllowed") return [{ id: model, label: "Smoke-test model" }];
        if (name === "aiUsage:coachWeeklyUsage") return { remainingTokens: 1000000 };
        if (name === "coachContext:load") return [];
        assert.equal(input.caller.subject, caller.subject);
        if (name === "mcp:recentSessions") return [session];
        if (name === "mcp:sessionDetails") return { ...session, startedAt: new Date(session.startedAt).toISOString(), endedAt: new Date(session.endedAt).toISOString() };
        if (name === "mcp:exercises") return exercises;
        if (name === "mcp:exerciseDetails") return exercises.find((exercise) => exercise.name.toLowerCase().includes(input.exerciseName.toLowerCase())) ?? exercises[0];
        if (name === "mcp:unfinishedSession") return { hasUnfinished: false };
        if (name === "mcp:workoutRecommendation") return { windowDays: 7, focus: [{ name: "Chest", remainingSets: 6 }, { name: "Triceps", remainingSets: 4 }], plan: exercises.map((exercise, index) => ({ exerciseId: exercise.id, exerciseName: exercise.name, suggestedSets: 3, suggestedReps: index ? 12 : 6, suggestedWeightLb: index ? 40 : 155, lastSets: index ? "12@40lb" : "6@155lb" })) };
        if (name === "mcp:weeklyFocus") return { days: 7, groups: [{ name: "Chest", currentSets: 6, targetSets: 12 }, { name: "Triceps", currentSets: 4, targetSets: 8 }] };
        if (name === "mcp:exerciseProgress") return { exercise: exercises[0], summary: { totalSessions: 2 }, bestStrengthSet: { weightLb: 155, reps: 6 }, coverage: { truncated: false, returnedSessions: 2 }, history: [155, 135].map((weightLb, index) => ({ date: `2026-10-${16 - index}T17:00:00Z`, sets: [{ metrics: { kind: "strength", weightLb, reps: 6 } }] })) };
        throw new Error(`Fixture does not implement ${name}. Choose the relevant history or planning tools.`);
      },
      runMutation: async (fn, input) => {
        const name = getFunctionName(fn);
        if (name === "aiUsage:recordCoachUsage" || name === "coachContext:remember") return null;
        assert.equal(input.caller.subject, caller.subject);
        writes.push({ name, input });
        if (name === "mcp:editSession") return { sessionId: input.sessionId, title: session.title, startedAt: input.startedAt ?? session.startedAt, endedAt: input.endedAt ?? session.endedAt, status: "completed" };
        if (name === "mcp:planWorkout") return { planId: "fixture-plan", title: input.title, workout: { ...input, caller: undefined, id: "fixture-plan" }, link: "https://sgym.fyi/planned-workouts/fixture-plan", status: "saved_for_coach_chat" };
        throw new Error(`Unexpected training mutation: ${name}`);
      },
    };
    const result = await runCoachChat(ctx, { message: scenario.message, model, history: [], timeZone: "America/New_York", conversationId: `fixture-${scenario.name}` }, () => {}, (event) => { events.push(event); if (event.type === "tool_start") console.log(`live ${scenario.name}: ${event.tool}`); });
    if (process.env.COACH_LIVE_DEBUG) console.log(JSON.stringify({ scenario: scenario.name, answer: result.content, traces: result.traces }));
    scenario.check(writes, result, events);
    assert.ok(result.traces.every((trace) => !JSON.parse(trace.returned)?.error), "The real model must call the tools with valid arguments");
    console.log(`PASS live ${scenario.name}: ${result.traces.map((trace) => trace.tool).join(" → ")}; ${result.usage.input + result.usage.output} tokens`);
  }
} catch (error) {
  const message = error instanceof Error ? error.message : String(error);
  throw new Error(message.replaceAll(process.env.OPENROUTER_API_KEY, "[redacted]"));
} finally {
  await fs.rm(temp, { recursive: true, force: true });
}
