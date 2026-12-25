import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { build } from "esbuild";
import { getFunctionName } from "convex/server";

// Exercise the real SDKs and action handler with deterministic provider/data
// fixtures. No credentials, live data, or network calls are used by this check.
const temp = await fs.mkdtemp(path.join(process.cwd(), "node_modules/.agent-lab-regression-"));
const originalFetch = globalThis.fetch;
const originalKey = process.env.OPENROUTER_API_KEY;
const originalPosthog = process.env.POSTHOG_PROJECT_TOKEN;
const piWorkerUrl = process.env.SGYM_PI_TEST_WORKER_URL;
const testedHarnesses = policyHarnesses => policyHarnesses.filter(id => id !== "pi" || piWorkerUrl);
try {
  process.env.OPENROUTER_API_KEY = "test-only-key";
  delete process.env.POSTHOG_PROJECT_TOKEN;
  await build({ entryPoints: ["convex/agentLab.ts", "convex/agentLabPolicy.ts", "convex/mcpCatalog.ts"], outdir: temp, bundle: true, packages: "external", platform: "node", format: "esm", logLevel: "silent" });
  const { run } = await import(pathToFileURL(path.join(temp, "agentLab.js")));
  const policy = await import(pathToFileURL(path.join(temp, "agentLabPolicy.js")));
  const { tools } = await import(pathToFileURL(path.join(temp, "mcpCatalog.js")));
  const labTools = policy.agentLabTools(tools);
  const reads = labTools.filter((tool) => tool.kind === "query");
  assert.equal(reads.length, 16);
  for (const name of ["sgym_get_muscle_activation", "sgym_get_exercise_muscles", "sgym_get_training_comparison"]) assert.ok(reads.some((tool) => tool.name === name));
  assert.ok(reads.some((tool) => tool.name === "sgym_muscle_overview"));
  assert.ok(reads.every((tool) => tool.kind === "query" && tool.annotations.readOnlyHint === true));
  const editTool = labTools.find((tool) => tool.name === "sgym_edit_session_properties");
  assert.equal(editTool?.kind, "mutation");
  assert.ok(!Object.hasOwn(editTool.inputSchema.properties, "exercises"));
  assert.deepEqual(Object.keys(editTool.inputSchema.properties).sort(), ["durationMinutes", "endedAt", "notes", "sessionId", "startedAt", "title"]);
  assert.ok(!labTools.some((tool) => /log_session|plan_workout|whoami/.test(tool.name)));
  assert.ok(!labTools.some((tool) => tool.name === "sgym_edit_session"));
  assert.ok(reads.every((tool) => !Object.hasOwn(tool.inputSchema.properties, "caller")));
  const caller = { subject: "owner|session", claims: { role: "owner" } };
  assert.equal(policy.labToolArguments({ caller: { subject: "victim" }, limit: 1 }, caller).caller, caller);
  assert.throws(() => policy.labSessionEditArguments({ caller: { subject: "victim" }, sessionId: "owner-session", durationMinutes: 56 }, caller), /do not support caller/);
  assert.throws(() => policy.labSessionEditArguments({ sessionId: "owner-session", exercises: [] }, caller), /do not support exercises/);
  assert.throws(() => policy.labSessionEditArguments({ sessionId: "owner-session" }, caller), /at least one/);
  assert.throws(() => policy.labToolArguments([], caller), /object/);
  assert.throws(() => policy.validateLabRequest(" ", "UTC"));
  assert.throws(() => policy.validateLabRequest("x".repeat(4001), "UTC"));
  assert.throws(() => policy.validateLabRequest("hello", "not-a-zone"));
  assert.match(policy.labInstructions("America/New_York", new Date("2026-10-13T01:00:00Z")), /2026-10-12/);

  const base = { message: "Summarize my last completed workout.", model: "fixture/model", timeZone: "America/New_York", maxOutputTokens: 2400, allowSessionEdits: false };
  let requests = [];
  let queries = [];
  let charges = [];
  let remainingTokens = 1_000_000;
  let spoofCaller = false;
  let exhaustSteps = false;
  let outputLimited = false;
  const ctx = {
    auth: { getUserIdentity: async () => caller },
    runQuery: async (fn, args) => {
      const name = getFunctionName(fn);
      if (name === "coachModels:listAllowed") return [{ id: base.model, label: "Fixture" }];
      if (name === "aiUsage:coachWeeklyUsage") return { usedTokens: 0, remainingTokens };
      if (name === "mcp:recentSessions") {
        assert.equal(args.caller.subject, caller.subject);
        queries.push(args);
        return [{ id: "session-owner", title: "Upper body", exercises: [{ name: "Bench Press", sets: [{ reps: 5, weightLb: 135 }] }] }];
      }
      throw new Error(`Unexpected query ${name}`);
    },
    runMutation: async (fn, args) => {
      assert.equal(getFunctionName(fn), "aiUsage:recordCoachUsage", "Lab must never write training data");
      assert.equal(args.userId, "owner");
      charges.push(args);
    },
  };
  globalThis.fetch = async (_url, init) => {
    if (piWorkerUrl && String(_url).startsWith(piWorkerUrl)) return originalFetch(_url, init);
    const request = JSON.parse(init.body);
    requests.push(request);
    const first = exhaustSteps ? Boolean(request.tools) && request.tool_choice !== "none" : requests.length === 1;
    const response = {
      id: `chatcmpl-fixture-${requests.length}`, object: "chat.completion", created: 1,
      model: "fixture/actual-model", usage: { prompt_tokens: 100, completion_tokens: 20, total_tokens: 120 },
      choices: [{ index: 0, finish_reason: first ? "tool_calls" : outputLimited ? "length" : "stop", message: first ? {
        role: "assistant", content: null,
        tool_calls: [{ id: `call_fixture_${requests.length}`, type: "function", function: { name: "sgym_recent_sessions", arguments: spoofCaller ? '{"limit":1,"caller":{"subject":"victim"}}' : '{"limit":1}' } }],
      } : { role: "assistant", content: "Your most recent workout included Bench Press: 135 lb for 5 reps." } }],
    };
    if (request.stream) {
      const delta = first
        ? { role: "assistant", tool_calls: [{ index: 0, id: `call_fixture_${requests.length}`, type: "function", function: { name: "sgym_recent_sessions", arguments: spoofCaller ? '{"limit":1,"caller":{"subject":"victim"}}' : '{"limit":1}' } }] }
        : { role: "assistant", content: "Your most recent workout included Bench Press: 135 lb for 5 reps." };
      const frames = [
        { id: response.id, object: "chat.completion.chunk", created: 1, model: response.model, choices: [{ index: 0, delta, finish_reason: first ? "tool_calls" : outputLimited ? "length" : "stop" }] },
        { id: response.id, object: "chat.completion.chunk", created: 1, model: response.model, choices: [], usage: response.usage },
      ];
      return new Response(`${frames.map((frame) => `data: ${JSON.stringify(frame)}\n\n`).join("")}data: [DONE]\n\n`, { status: 200, headers: { "Content-Type": "text/event-stream" } });
    }
    return new Response(JSON.stringify(response), { status: 200, headers: { "Content-Type": "application/json" } });
  };

  if (piWorkerUrl) assert.ok(policy.HARNESS_IDS.includes("pi"));
  for (const harness of testedHarnesses(policy.HARNESS_IDS)) {
    requests = []; queries = []; charges = [];
    const result = await run._handler(ctx, { ...base, harness });
    assert.equal(result.status, "complete", `${harness}: ${result.error}`);
    assert.equal(result.model, "fixture/actual-model");
    assert.equal(result.steps, 2);
    assert.deepEqual(result.usage, { input: 200, output: 40 });
    assert.equal(charges.length, 2, "Each successful call is metered once");
    assert.equal(queries.length, 1);
    assert.equal(result.traces[0].tool, "sgym_recent_sessions");
    assert.match(result.traces[0].returned, /135/);
    assert.ok(requests.every((request) => request.model === base.model));
    const names = requests[0].tools.map((tool) => tool.function.name);
    assert.equal(names.includes("sgym_edit_session_properties"), false, "Session writes require the explicit comparison confirmation");
    assert.ok(!names.some((name) => /log_session|plan_workout/.test(name)));
    assert.ok(!names.includes("sgym_edit_session"));
    assert.ok(names.includes("sgym_muscle_overview"));
    assert.equal(requests[0].max_tokens, 2400);
    assert.ok(requests[1].messages.some((message) => message.role === "tool" && message.content.includes("135")), "Actual evidence must reach the final model call");
  }
  for (const harness of testedHarnesses(["sgym", "vercel", "openai", "pi"])) {
    requests = []; queries = []; charges = [];
    const result = await run._handler(ctx, { ...base, harness, allowSessionEdits: true });
    assert.equal(result.status, "complete", `${harness} with confirmed edits: ${result.error}`);
    const names = requests[0].tools.map((tool) => tool.function.name);
    assert.ok(names.includes("sgym_edit_session_properties"), `${harness} receives the metadata tool after confirmation`);
    assert.ok(!names.includes("sgym_edit_session"), "The broader exercise-replacement tool remains unavailable");
    assert.ok(!names.some((name) => /log_session|plan_workout/.test(name)));
  }
  requests = []; queries = []; charges = [];
  await run._handler(ctx, { ...base, harness: "shipped", allowSessionEdits: true });
  assert.ok(!requests[0].tools.some((tool) => tool.function.name === "sgym_edit_session_properties"), "The shipped current-coach control remains read-only");
  requests = []; queries = []; charges = []; spoofCaller = true;
  const spoofResult = await run._handler(ctx, { ...base, harness: "shipped" });
  assert.equal(spoofResult.status, "complete");
  assert.equal(queries.length, 0, "Caller spoofing must fail schema validation before dispatch");
  assert.match(spoofResult.traces[0].returned, /Invalid arguments/);
  spoofCaller = false;
  exhaustSteps = true;
  for (const harness of testedHarnesses(["sgym", "vercel", "openai", "pi"])) {
    requests = []; queries = []; charges = [];
    const result = await run._handler(ctx, { ...base, harness });
    assert.equal(result.status, "complete", result.error);
    assert.equal(result.steps, 7);
    assert.equal(result.traces.length, 6);
    assert.match(result.warning, /seven model calls/);
  }
  exhaustSteps = false; outputLimited = true; requests = [];
  assert.match((await run._handler(ctx, { ...base, harness: "vercel" })).warning, /output limit/);
  outputLimited = false;
  requests = [];
  await assert.rejects(() => run._handler({ ...ctx, auth: { getUserIdentity: async () => null } }, { ...base, harness: "vercel" }), /Sign in/);
  await assert.rejects(() => run._handler(ctx, { ...base, harness: "vercel", model: "unapproved" }), /not available/);
  remainingTokens = 0;
  await assert.rejects(() => run._handler(ctx, { ...base, harness: "vercel" }), /limit/);
  assert.equal(requests.length, 0, "Rejected requests must not contact the provider");
  remainingTokens = 1_000_000;
  if (piWorkerUrl) {
    requests = [];
    await assert.rejects(() => run._handler({ ...ctx, auth: { getUserIdentity: async () => null } }, { ...base, harness: "pi" }), /Sign in/);
    await assert.rejects(() => run._handler(ctx, { ...base, harness: "pi", model: "unapproved" }), /not available/);
    remainingTokens = 0;
    await assert.rejects(() => run._handler(ctx, { ...base, harness: "pi" }), /limit/);
    remainingTokens = 1_000_000;
    assert.equal(requests.length, 0, "Pi must obey auth, model, and quota gates before starting");
    spoofCaller = true; queries = []; charges = [];
    const result = await run._handler(ctx, { ...base, harness: "pi" });
    assert.equal(result.status, "complete", result.error);
    assert.equal(queries.length, 0, "Pi must reject caller injection in tool arguments");
    spoofCaller = false;
  }
  for (const harness of testedHarnesses(["sgym", "vercel", "openai", "pi"])) {
    requests = []; charges = [];
    const fixtureFetch = globalThis.fetch;
    globalThis.fetch = async (...args) => piWorkerUrl && String(args[0]).startsWith(piWorkerUrl) ? originalFetch(...args) : requests.length ? new Response('{"error":{"message":"Provider unavailable"}}', { status: 503, headers: { "Content-Type": "application/json" } }) : fixtureFetch(...args);
    const result = await run._handler(ctx, { ...base, harness });
    assert.equal(result.status, "error");
    assert.equal(result.usage.input, 100, "Partial failures retain successful-call usage");
    assert.equal(charges.length, 1);
    globalThis.fetch = fixtureFetch;
  }
  console.log(`Agent lab regression passed: ${piWorkerUrl ? "five" : "four"} real loops, opt-in metadata edits, read-only current-coach control, identity, model/quota gates, and failure accounting.`);
} finally {
  globalThis.fetch = originalFetch;
  if (originalKey === undefined) delete process.env.OPENROUTER_API_KEY; else process.env.OPENROUTER_API_KEY = originalKey;
  if (originalPosthog === undefined) delete process.env.POSTHOG_PROJECT_TOKEN; else process.env.POSTHOG_PROJECT_TOKEN = originalPosthog;
  await fs.rm(temp, { recursive: true, force: true });
}
