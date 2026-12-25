// Layers 1 and 2 of docs/coach-answer-test-cases.md, deterministic.
//
// For each case: replay the reference answer through the real Coach loop with
// the case's frozen clock, time zone and fixture world, and require every
// scoring dimension to pass. Then replay each mutant (a plausible bad answer)
// and require its named dimension to fail. Finally, export every reference
// answer's cards to ios/FastGymTests/Fixtures/CoachAnswerCards.json, parse
// them with the web card parser, and check the shared summaries.
//
//   node scripts/regression/CoachAnswerCasesRegression.mjs           # check
//   node scripts/regression/CoachAnswerCasesRegression.mjs --write   # refresh card fixture
//   COACH_CASE=W1 node scripts/regression/CoachAnswerCasesRegression.mjs
//
// No live model is called and no real workout is read or changed.
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import path from "node:path";
import { CASES } from "./coach-answer-cases/cases.mjs";
import { DIMENSIONS, loadCoach, root, runCase, scorer, summarizeCard } from "./coach-answer-cases/harness.mjs";

const CARD_FIXTURE = path.join(root, "ios/FastGymTests/Fixtures/CoachAnswerCards.json");
const write = process.argv.includes("--write");
const only = process.env.COACH_CASE?.split(",").map((id) => id.trim());
const savedKey = process.env.OPENROUTER_API_KEY;
const savedPosthog = process.env.POSTHOG_PROJECT_TOKEN;
process.env.OPENROUTER_API_KEY = "fixture-key";
delete process.env.POSTHOG_PROJECT_TOKEN;

const coach = await loadCoach();
let failures = 0, checks = 0;
const fail = (message) => { failures++; console.log(`FAIL ${message}`); };
const score = (testCase, run) => run.turns.map((view, index) => {
  const t = scorer();
  testCase.turns[index].expect(view, t);
  return t;
});
const describe = (t) => DIMENSIONS.filter((dimension) => t.failures[dimension].length).map((dimension) => `${dimension}: ${t.failures[dimension].join("; ")}`).join(" | ");
const exported = [];

try {
  for (const testCase of CASES.filter((entry) => !only || only.includes(entry.id))) {
    // Reference answer: every dimension passes on every turn.
    const run = await runCase(coach, testCase);
    const scores = score(testCase, run);
    checks++;
    const broken = scores.map((t, index) => t.passed() ? null : `turn ${index + 1}: ${describe(t)}`).filter(Boolean);
    if (broken.length) fail(`${testCase.id} reference — ${broken.join(" / ")}`);
    else console.log(`PASS ${testCase.id} ${testCase.title}`);
    run.turns.forEach((view, index) => {
      if (!view.cards.length) return;
      exported.push({
        case: testCase.id, turn: index + 1,
        content: view.content,
        charts: view.charts,
        expected: view.cards.map(({ fromTool: _fromTool, ...card }) => summarizeCard(card)),
      });
    });

    // Mutants: the named dimension must catch the bad answer.
    for (const mutant of testCase.mutants ?? []) {
      checks++;
      const turn = mutant.turn ?? testCase.turns.length - 1;
      const scripts = testCase.turns.map((entry, index) => index === turn ? mutant.script : entry.script);
      const mutated = await runCase(coach, { ...testCase, turns: testCase.turns.slice(0, turn + 1) }, { scripts });
      const t = score({ ...testCase, turns: testCase.turns.slice(0, turn + 1) }, mutated)[turn];
      if (t.failures[mutant.fails].length) console.log(`PASS ${testCase.id} rejects "${mutant.name}" (${mutant.fails})${process.env.COACH_CASE_VERBOSE ? ` — ${describe(t)}` : ""}`);
      else fail(`${testCase.id} mutant "${mutant.name}" was not caught by ${mutant.fails}${t.passed() ? " (all dimensions passed)" : ` — got ${describe(t)}`}`);
    }
  }

  // Layer 2 card data: shared fixture for the web and iOS renderers.
  if (!only) {
    checks++;
    const json = `${JSON.stringify(exported, null, 2)}\n`;
    if (write) {
      await fs.writeFile(CARD_FIXTURE, json);
      console.log(`WROTE ${path.relative(root, CARD_FIXTURE)} (${exported.length} answers)`);
    } else {
      const current = await fs.readFile(CARD_FIXTURE, "utf8").catch(() => "");
      if (current !== json) fail(`${path.relative(root, CARD_FIXTURE)} is out of date. Run with --write and rerun the iOS CoachAnswerCardTests.`);
      else console.log(`PASS card fixture is current (${exported.length} answers)`);
    }
    // Web parser: re-read the stored transcript the way the web chat does and compare summaries.
    checks++;
    for (const entry of exported) {
      const stored = entry.charts.map((chart) => `\n\n:::sgym-ui progress-chart\n${JSON.stringify(chart)}\n:::\n\n`).join("") + entry.content;
      const cards = coach.splitContent(stored, false).filter((part) => part.type === "block").map((part) => coach.parseBlock(part.blockType, part.json));
      try {
        assert.ok(cards.every(Boolean), "a card failed to parse");
        assert.deepEqual(cards.map(summarizeCard), entry.expected);
      } catch (error) {
        fail(`web renderer data for ${entry.case} turn ${entry.turn}: ${error.message}`);
      }
    }
    console.log("PASS web card parser matches every exported answer");
  }
} finally {
  await coach.dispose();
  if (savedKey === undefined) delete process.env.OPENROUTER_API_KEY; else process.env.OPENROUTER_API_KEY = savedKey;
  if (savedPosthog !== undefined) process.env.POSTHOG_PROJECT_TOKEN = savedPosthog;
}
if (failures) {
  console.log(`Coach answer cases: ${failures} of ${checks} checks failed.`);
  process.exit(1);
}
console.log(`Coach answer cases passed (${checks} checks).`);
