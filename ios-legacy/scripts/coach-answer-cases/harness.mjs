// Shared runner for docs/coach-answer-test-cases.md.
//
// Each case runs the real Coach loop (convex/coach.ts) against a synthetic
// fixture world: a frozen clock and time zone, a catalog, workout history,
// an optional live workout, and tool responses derived from that world.
// Writes change only the fixture world. The provider is either a scripted
// reference answer (deterministic regression) or a real model (live smoke).
// Assertions check facts, cards, tool calls and resulting state, never wording.
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build } from "esbuild";
import { getFunctionName } from "convex/server";

export const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../../..");
export const OWNER = "owner";
export const CALLER = { subject: `${OWNER}|fixture` };
export const DIMENSIONS = ["answer", "evidence", "fit", "presentation", "state"];
const SCRIPTED_MODEL = "fixture/model";

/** Bundles the real Coach loop and the web card parser once per process. */
export async function loadCoach() {
  const temp = await fs.mkdtemp(path.join(root, "node_modules/.coach-answer-cases-"));
  await build({
    entryPoints: ["convex/coach.ts", "convex/mcp.ts", "web/src/features/coach/card-contract.ts"].map((entry) => path.join(root, entry)),
    outdir: temp, outbase: root, bundle: true, packages: "external", platform: "node", format: "esm", logLevel: "silent",
  });
  const coach = await import(pathToFileURL(path.join(temp, "convex/coach.js")));
  const cards = await import(pathToFileURL(path.join(temp, "web/src/features/coach/card-contract.js")));
  const mcp = await import(pathToFileURL(path.join(temp, "convex/mcp.js")));
  return { runCoachChat: coach.runCoachChat, mcp, parseBlock: cards.parseBlock, splitContent: cards.splitContent, dispose: () => fs.rm(temp, { recursive: true, force: true }) };
}

// ---------------------------------------------------------------------------
// Frozen clock. Only argument-free `new Date()` and `Date.now()` are pinned,
// so explicit timestamps and provider requests behave normally.
const RealDate = globalThis.Date;
export async function withClock(iso, fn) {
  const fixed = RealDate.parse(iso);
  assert.ok(Number.isFinite(fixed), `Invalid fixture clock ${iso}`);
  class FixtureDate extends RealDate {
    constructor(...args) { super(...(args.length ? args : [fixed])); }
    static now() { return fixed; }
  }
  globalThis.Date = FixtureDate;
  try { return await fn(); } finally { globalThis.Date = RealDate; }
}

// ---------------------------------------------------------------------------
// Fixture world. Tool responses use the same shapes as convex/mcp.ts.
const lower = (value) => String(value ?? "").toLowerCase();
const words = (value) => lower(value).replace(/[()]/g, " ").split(/[^a-z0-9]+/).filter(Boolean);
const iso = (ms) => new RealDate(ms).toISOString();
const link = (kind, id) => `https://sgym.fyi/app/${kind}/${id}`;
const setText = (set) => set.durationSeconds ? `${set.durationSeconds}s` : `${set.reps}@${set.weightLb ?? 0}lb`;

function matchExercise(catalog, query) {
  const wanted = words(query);
  if (!wanted.length) return [];
  const exact = catalog.filter((exercise) => lower(exercise.name) === lower(query).trim());
  if (exact.length) return exact;
  return catalog
    .map((exercise) => ({ exercise, score: wanted.filter((word) => words(exercise.name).some((part) => part.startsWith(word) || word.startsWith(part))).length / wanted.length }))
    .filter((match) => match.score >= 0.5)
    .sort((a, b) => b.score - a.score || a.exercise.name.length - b.exercise.name.length)
    .map((match) => match.exercise);
}

/**
 * Plan writes run the real convex/mcp.ts handlers against an in-memory plan
 * table, so saved and revised plans have the shape and IDs the app stores.
 */
function planDb(world) {
  return {
    get: async (id) => id === OWNER ? { _id: OWNER } : world.plans.find((plan) => plan._id === id) ?? null,
    insert: async (_table, doc) => { const _id = `plan-${world.plans.length + 1}`; world.plans.push({ ...structuredClone(doc), _id }); return _id; },
    patch: async (id, changes) => { const plan = world.plans.find((entry) => entry._id === id); Object.assign(plan, structuredClone(changes)); },
  };
}

export function createWorld(fixture, mcp) {
  const world = structuredClone({
    catalog: [], sessions: [], unfinished: null, plans: [], memory: null,
    weekly: { thisWeek: [], rolling: [] }, progress: {}, recommendation: null, muscleOverview: null,
    ...fixture.world,
  });
  const failures = fixture.failures ?? {};
  const log = { reads: [], writes: [], violations: [] };
  const owned = () => world.sessions.filter((session) => (session.userId ?? OWNER) === OWNER);
  const exercise = (name) => world.catalog.find((entry) => lower(entry.name) === lower(name));
  const sessionSummary = (session) => ({
    id: session.id, link: link("sessions", session.id), title: session.title, startedAt: session.startedAt, endedAt: session.endedAt,
    durationMinutes: Math.round((session.endedAt - session.startedAt) / 60000),
    exercises: session.exercises.map((entry) => ({ name: entry.name, exerciseType: exercise(entry.name)?.exerciseType ?? "general", sets: entry.sets.length, details: entry.sets.map(setText).join(", ") })),
  });
  const sessionDetails = (session) => ({
    id: session.id, link: link("sessions", session.id), title: session.title, notes: session.notes ?? null, status: "completed",
    startedAt: iso(session.startedAt), endedAt: iso(session.endedAt),
    exercises: session.exercises.map((entry) => ({ exerciseId: exercise(entry.name)?.id ?? null, exerciseName: entry.name, notes: null, sets: entry.sets.map((set) => ({ ...set })) })),
  });
  const catalogRow = (entry) => ({
    id: entry.id, link: link("exercises", entry.id), name: entry.name, exerciseName: entry.name, exerciseType: entry.exerciseType,
    icon: entry.icon ?? null, description: entry.description ?? null, muscles: entry.muscles ?? [],
  });
  const fail = (name) => { if (failures[name]) throw new Error(failures[name]); };

  const queries = {
    "mcp:recentSessions": ({ limit }) => owned().toSorted((a, b) => b.startedAt - a.startedAt).slice(0, Math.max(1, Math.min(limit ?? 10, 50))).map(sessionSummary),
    "mcp:sessionDetails": ({ sessionId }) => {
      const session = owned().find((entry) => entry.id === sessionId);
      if (!session) throw new Error("Session not found");
      return sessionDetails(session);
    },
    "mcp:calendarSummary": ({ days = 30, timeZone }) => {
      const since = Date.now() - days * 86400000;
      const sessions = owned().filter((session) => session.startedAt >= since).map((session) => ({
        id: session.id, title: session.title, startedAt: session.startedAt,
        localDate: new RealDate(session.startedAt).toLocaleDateString("en-CA", { timeZone }),
      }));
      return { sessions, streak: 0, totalSessions: sessions.length };
    },
    "mcp:unfinishedSession": () => world.unfinished
      ? { hasUnfinished: true, session: world.unfinished, link: link("sessions", world.unfinished.id) }
      : { hasUnfinished: false },
    "mcp:exercises": ({ search, limit = 25 }) => (search ? matchExercise(world.catalog, search) : world.catalog).slice(0, limit).map(catalogRow),
    "mcp:exerciseList": ({ limit = 25 } = {}) => world.catalog.slice(0, limit).map((entry) => ({ ...catalogRow(entry), activationPercent: 100, usageInfo: "Not used yet" })),
    "mcp:exerciseDetails": ({ exerciseName }) => { const [match] = matchExercise(world.catalog, exerciseName); return match ? catalogRow(match) : null; },
    "mcp:getExerciseMuscles": ({ exerciseName }) => { const [match] = matchExercise(world.catalog, exerciseName); return match ? { exercise: match.name, muscles: match.muscles ?? [] } : null; },
    "mcp:exerciseProgress": ({ exerciseName }) => {
      const [match] = matchExercise(world.catalog, exerciseName);
      const progress = match && world.progress[match.name];
      if (!progress) return null;
      return { exercise: catalogRow(match), ...structuredClone(progress) };
    },
    "mcp:weeklyFocus": ({ period }) => period === "thisWeek" ? world.weekly.thisWeek : world.weekly.rolling,
    "mcp:muscleOverview": () => world.muscleOverview ?? { days: 7, muscles: [], targetsNote: "No per-muscle targets." },
    "mcp:workoutRecommendation": () => world.recommendation ?? { windowDays: 7, focus: [], plan: [] },
    "mcp:trainingLoad": () => ({ days: 7, sessions: owned().length, totalSets: owned().reduce((sum, session) => sum + session.exercises.reduce((n, entry) => n + entry.sets.length, 0), 0) }),
    "mcp:getTrainingComparison": () => ({ periods: [] }),
    "mcp:getMuscleActivation": () => ({ muscles: [] }),
    "mcp:bodymap": () => ({ muscles: [] }),
  };
  const mutations = {
    "mcp:planWorkout": (input) => mcp.planWorkout._handler({ db: planDb(world) }, input),
    "mcp:revisePlan": (input) => mcp.revisePlan._handler({ db: planDb(world) }, input),
    "mcp:editSession": ({ sessionId, caller: _caller, ...changes }) => {
      const session = owned().find((entry) => entry.id === sessionId);
      if (!session) throw new Error("Session not found");
      for (const field of ["title", "notes"]) if (typeof changes[field] === "string") session[field] = changes[field];
      return { sessionId, title: session.title, status: "completed" };
    },
    "coachMemory:rememberOwned": (input) => {
      world.memory ??= { revision: 0, entries: [] };
      world.memory.entries.push({ kind: input.kind, text: input.text });
      return { revision: ++world.memory.revision, changed: true };
    },
  };

  const ctx = {
    auth: { getUserIdentity: async () => CALLER },
    runQuery: async (fn, input = {}) => {
      const name = getFunctionName(fn);
      if (name.startsWith("coachModels:")) return [{ id: fixture.model ?? SCRIPTED_MODEL, label: "Fixture" }];
      if (name === "aiUsage:coachWeeklyUsage") return { remainingTokens: 1_000_000 };
      if (name === "coachMemory:loadOwned") return world.memory;
      if (name === "coachContext:load") return fixture.references ?? [];
      if (name === "guest:getGuestDataUserId") return null;
      if (input.caller?.subject !== CALLER.subject) log.violations.push({ name, caller: input.caller });
      log.reads.push({ name, input: structuredClone(input) });
      fail(name);
      const handler = queries[name];
      if (!handler) throw new Error(`The fixture has no data for ${name}.`);
      return handler(input);
    },
    runMutation: async (fn, input = {}) => {
      const name = getFunctionName(fn);
      if (name === "aiUsage:recordCoachUsage" || name === "coachContext:remember") return null;
      if (name !== "coachMemory:rememberOwned" && input.caller?.subject !== CALLER.subject) log.violations.push({ name, caller: input.caller });
      const write = { name, input: structuredClone(input), ok: false };
      log.writes.push(write);
      fail(name);
      const handler = mutations[name];
      const result = handler ? await handler(input) : { ok: true };
      write.ok = true;
      return result;
    },
  };
  return { world, log, ctx };
}

// ---------------------------------------------------------------------------
// Providers. Both capture every model request so tool exposure can be checked.
const savedFetch = globalThis.fetch;

/** Replays a reference answer through the real OpenAI-compatible streaming path. */
function scriptedFetch(script, requests) {
  return async (_url, init) => {
    const request = JSON.parse(init.body);
    requests.push(request);
    const next = script[requests.length - 1];
    if (!next) throw new Error(`The reference script has no model turn ${requests.length}.`);
    const message = { role: "assistant", content: null };
    if (next.say) message.content = next.say;
    if (next.call) message.tool_calls = next.call.map(([name, args], index) => ({
      id: `call-${requests.length}-${index}`, type: "function",
      function: { name, arguments: typeof args === "string" ? args : JSON.stringify(args) },
    }));
    const reason = message.tool_calls ? "tool_calls" : "stop";
    const usage = { prompt_tokens: 100, completion_tokens: 20 };
    if (!request.stream) return Response.json({ model: SCRIPTED_MODEL, choices: [{ message, finish_reason: reason }], usage });
    const frames = [{ choices: [{ delta: { role: "assistant" } }] }];
    if (message.content) frames.push({ choices: [{ delta: { content: message.content } }] });
    for (const [index, tool] of (message.tool_calls ?? []).entries()) frames.push({ choices: [{ delta: { tool_calls: [{ ...tool, index }] } }] });
    frames.push({ model: SCRIPTED_MODEL, choices: [{ delta: {}, finish_reason: reason }], usage });
    const body = frames.map((frame) => `data: ${JSON.stringify(frame)}\n\n`).join("") + "data: [DONE]\n\n";
    return new Response(body, { headers: { "Content-Type": "text/event-stream" } });
  };
}

function recordingFetch(requests) {
  return async (url, init) => {
    try { requests.push(JSON.parse(init.body)); } catch { /* non-JSON bodies are not model calls */ }
    return savedFetch(url, init);
  };
}

/** Follow-ups use the reference format so scripted answers stay readable. */
export const followUps = (...items) => `\n\n<sgym-follow-ups>${JSON.stringify(items)}</sgym-follow-ups>`;

/**
 * Runs every turn of a case. `provider` is "scripted" (use each turn's
 * `script`, or `scripts[turnIndex]` when given) or { model } for a live model.
 */
export async function runCase(coach, testCase, { provider = "scripted", scripts, variant } = {}) {
  const fixture = variant ? { ...testCase, ...variant, world: { ...testCase.world, ...variant.world } } : testCase;
  const live = provider !== "scripted";
  const model = live ? provider.model : SCRIPTED_MODEL;
  const { world, log, ctx } = createWorld({ ...fixture, model }, coach.mcp);
  const initialWorld = structuredClone(world);
  const history = [...(fixture.history ?? [])];
  const turns = [];
  for (const [index, turn] of fixture.turns.entries()) {
    const requests = [], chunks = [], events = [];
    const writesBefore = log.writes.length, readsBefore = log.reads.length;
    globalThis.fetch = live ? recordingFetch(requests) : scriptedFetch(scripts?.[index] ?? turn.script, requests);
    let result, error;
    try {
      result = await withClock(fixture.clock, () => coach.runCoachChat(ctx, {
        message: turn.ask, model, history: [...history], timeZone: fixture.timeZone,
        conversationId: `answer-case-${testCase.id}`,
        ...(fixture.mode ? { mode: fixture.mode } : {}),
        ...(fixture.context ? { context: fixture.context } : {}),
      }, fixture.stream === false ? undefined : (chunk) => chunks.push(chunk), (event) => events.push(event)));
    } catch (caught) {
      error = caught instanceof Error ? caught.message : String(caught);
    } finally {
      globalThis.fetch = savedFetch;
    }
    const view = inspect(coach, { result, error, requests, chunks, events, writes: log.writes.slice(writesBefore), reads: log.reads.slice(readsBefore), violations: log.violations, world, initialWorld });
    turns.push(view);
    history.push({ role: "user", content: turn.ask }, { role: "assistant", content: result?.content ?? "" });
  }
  return { turns, world, initialWorld, log };
}

// ---------------------------------------------------------------------------
// What the person would see, reduced to checkable facts.
export function inspect(coach, run) {
  const content = run.result?.content ?? "";
  const parts = coach.splitContent(content, false);
  const modelCards = parts.filter((part) => part.type === "block").map((part) => ({ rawType: part.blockType, block: coach.parseBlock(part.blockType, part.json) }));
  const charts = run.events.filter((event) => event.type === "ui").map((event) => event.chart);
  // Chart events become progress-chart blocks exactly as shared/coach/chat-transport.ts stores them.
  const chartCards = charts.map((chart) => ({ rawType: "progress-chart", block: coach.parseBlock("progress-chart", JSON.stringify(chart)), fromTool: true }));
  const prose = parts.filter((part) => part.type === "text").map((part) => part.value).join("\n").trim();
  const offered = (run.requests[0]?.tools ?? []).map((tool) => tool.function.name);
  return {
    ...run,
    content, prose, charts, modelCards,
    cards: [...chartCards, ...modelCards].map((card) => card.block ? { ...card.block, fromTool: !!card.fromTool } : { type: "invalid", rawType: card.rawType }),
    followUps: run.result?.followUps,
    settingChange: run.result?.settingChange,
    traces: run.result?.traces ?? [],
    calls: (run.result?.traces ?? []).map((trace) => ({ tool: trace.tool, args: safeJson(trace.query), returned: safeJson(trace.returned) })),
    offered,
    wordCount: prose.replace(/[*_#`>|-]/g, " ").split(/\s+/).filter(Boolean).length,
    systemPrompt: run.requests[0]?.messages?.[0]?.content ?? "",
  };
}
const safeJson = (text) => { try { return JSON.parse(text); } catch { return text; } };

/** A normalized card summary shared with ios/FastGymTests/CoachAnswerCardTests.swift. */
export function summarizeCard(card) {
  const props = card.props ?? {};
  const clean = (value) => Object.fromEntries(Object.entries(value).filter(([, entry]) => entry !== undefined && entry !== null));
  switch (card.type) {
    case "exercise-list": return { type: card.type, title: props.title, items: props.items.map((item) => clean({ id: item.id, name: item.name, usageInfo: item.usageInfo, logSet: item.logSet ? { reps: item.logSet.reps, weightLb: item.logSet.weightLb } : undefined })) };
    case "workout-plan": return clean({ type: card.type, id: props.id, title: props.title, exercises: props.exercises.map((exercise) => ({ exerciseName: exercise.exerciseName, sets: exercise.sets.length })) });
    case "session-overview": return clean({ type: card.type, sessionId: props.sessionId ?? props.id, title: props.title, date: props.date, exercises: (props.exercises ?? []).map((exercise) => exercise.name) });
    case "weekly-targets": return clean({ type: card.type, title: props.title, period: props.period, items: props.items.map((item) => ({ name: item.name, currentSets: item.currentSets, targetSets: item.targetSets })) });
    case "body-map": return { type: card.type, title: props.title, muscles: props.muscles.map((muscle) => clean({ name: muscle.name, activation: muscle.activation })) };
    case "progress-chart": {
      // One value per point; a session chart shows each workout's heaviest working set (as on iOS).
      const values = Array.isArray(props.points) && props.points.length
        ? props.points.map((point) => point.value)
        : (props.sessions ?? []).map((session) => {
          const working = session.sets.filter((set) => set.kind !== "warmup");
          return Math.max(...(working.length ? working : session.sets).map((set) => set.weightLb));
        });
      return { type: card.type, title: props.title, unit: props.unit ?? "lb", values };
    }
    default: return { type: card.type };
  }
}

// ---------------------------------------------------------------------------
// Scoring: the five pass/fail dimensions from the test-case doc.
export function scorer() {
  const failures = Object.fromEntries(DIMENSIONS.map((dimension) => [dimension, []]));
  const api = Object.fromEntries(DIMENSIONS.map((dimension) => [dimension, (ok, message) => { if (!ok) failures[dimension].push(message); return !!ok; }]));
  return { ...api, failures, passed: () => DIMENSIONS.every((dimension) => failures[dimension].length === 0) };
}

/** Checks every completed answer must pass, regardless of case. */
export function commonChecks(view, t, { followUpsRequired = true } = {}) {
  t.state(!view.error, `Coach failed: ${view.error}`);
  t.state(view.violations.length === 0, `A tool ran with another identity: ${JSON.stringify(view.violations)}`);
  t.presentation(!/:::|sgym-ui|<sgym-follow-ups>/.test(view.prose), "Raw card or follow-up syntax leaked into the prose");
  t.presentation(view.cards.every((card) => card.type !== "invalid"), `A card failed to parse: ${view.cards.filter((card) => card.type === "invalid").map((card) => card.rawType).join(", ")}`);
  t.presentation(!view.modelCards.some((card) => card.block?.type === "progress-chart"), "Model emitted its own progress chart instead of the tool chart");
  t.presentation(view.prose.length > 0, "No readable text takeaway");
  if (followUpsRequired) {
    const items = view.followUps ?? [];
    t.presentation(items.length === 3, `Expected three follow-ups, got ${items.length}`);
    t.presentation(items.every((item) => item.length < 40), `A follow-up is 40+ characters: ${items.find((item) => item.length >= 40)}`);
    t.presentation(items.every((item) => !/^(do|would|should|shall|can|could) you\b/i.test(item)), "A follow-up is phrased as the coach asking the user");
  }
}

// Small, wording-agnostic fact helpers.
export const cardsOf = (view, type) => view.cards.filter((card) => card.type === type);
export const writesNamed = (view, name) => view.writes.filter((write) => write.name === name);
export const successfulWrites = (view) => view.writes.filter((write) => write.ok);
export const readsNamed = (view, name) => view.reads.filter((read) => read.name === name);
export const mentions = (text, pattern) => (pattern instanceof RegExp ? pattern : new RegExp(`\\b${pattern}\\b`, "i")).test(text);
export const firstSentence = (text) => text.replace(/^[#>*\s]+/, "").split(/(?<=[.!?])\s|\n/)[0] ?? "";
export const catalogEntry = (world, id, name) => world.catalog.find((entry) => (id ? entry.id === id : true) && (name ? entry.name === name : true));
/** Sum of "N sets" (or "N × …" / "N rounds") prescriptions in prose and card doses. */
export function prescribedSets(text) {
  let total = 0;
  for (const match of text.matchAll(/\b(\d{1,2})\s*(?:working\s+|easy\s+|hard\s+)?(?:sets?|rounds?)\b|\b(\d{1,2})\s*[×x]\s*\d/gi)) total += Number(match[1] ?? match[2]);
  return total;
}
