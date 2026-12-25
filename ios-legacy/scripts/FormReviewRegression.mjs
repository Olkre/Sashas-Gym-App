// Form check review (convex/formReview.ts): signed-in only, the weekly AI
// limit applies, and the model can only cite checks the phone measured and
// panels that exist on the contact sheet.
//
//   node ios-legacy/scripts/FormReviewRegression.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

let source = fs.readFileSync('convex/formReview.ts', 'utf8')
  .replace(/^import [\s\S]*?;\n/gm, '')
  .replace(/export const /g, 'const ')
  .replace(/export function /g, 'function ')
  .replace(/export type /g, 'type ');
const coachSource = fs.readFileSync('convex/coachModels.ts', 'utf8');
source = stripTypeScriptTypes(coachSource.match(/export const DEFAULT_COACH_MODELS = \[[\s\S]*?\] as const;/)[0].replace('export ', '') + '\n' + source)
  + '\n;({ review, listModels, cleanReview, detectLift });';

let authUser = 'users:me';
let remainingTokens = 1000;
let modelReply;
const fetches = [];
const usage = [];
const context = {
  getAuthUserId: async () => authUser,
  action: (definition) => definition,
  query: (definition) => definition,
  v: new Proxy({}, { get: () => () => ({}) }),
  internal: { aiUsage: { coachWeeklyUsage: 'coachWeeklyUsage', recordCoachUsage: 'recordCoachUsage' } },
  WEEKLY_AI_TOKEN_LIMIT: 10_000_000,
  process: { env: { OPENROUTER_API_KEY: 'test-key' } },
  AbortSignal: { timeout: () => undefined },
  ConvexError: class ConvexError extends Error {},
  console: { warn: () => {} },
  JSON, Set, Number, Math, String, Array, Error,
  fetch: async (url, init) => {
    fetches.push({ url, body: JSON.parse(init.body) });
    return { ok: true, json: async () => modelReply };
  },
};
const { review, listModels, cleanReview, detectLift } = vm.runInNewContext(source, context);

const ctx = {
  runQuery: async (name) => {
    assert.equal(name, 'coachWeeklyUsage');
    return { usedTokens: 0, remainingTokens };
  },
  runMutation: async (name, args) => {
    assert.equal(name, 'recordCoachUsage');
    usage.push(JSON.parse(JSON.stringify(args)));
  },
};

const analysis = {
  lift: 'squat',
  checks: ['depth', 'torsoLean', 'hipsRiseFirst', 'filmFromFront'],
  reps: [{ n: 1 }, { n: 2 }, { n: 3 }],
  panels: [{ panel: 1 }, { panel: 2 }, { panel: 3 }, { panel: 4 }],
};
const args = { analysisJson: JSON.stringify(analysis), sheetJpegBase64: 'AAAA', language: 'en' };

function reply(content, finish = 'stop') {
  return { model: 'test/vision', usage: { prompt_tokens: 1200, completion_tokens: 300 }, choices: [{ finish_reason: finish, message: { content } }] };
}

// Signed out: refused before any model call.
authUser = null;
await assert.rejects(review.handler(ctx, args), /Sign in/);
assert.equal(fetches.length, 0);
authUser = 'users:me';
const catalog = await listModels.handler();
assert.ok(catalog.models.length > 1);
assert.ok(catalog.models.every(({ label }) => label.length > 0));
await assert.rejects(review.handler(ctx, { ...args, model: 'openrouter/free' }), /available form review model/);
assert.equal(fetches.length, 0);

// Over the weekly limit: refused before any model call.
remainingTokens = 0;
await assert.rejects(review.handler(ctx, args), /weekly AI token limit/);
assert.equal(fetches.length, 0);
remainingTokens = 1000;

// Nothing to review.
await assert.rejects(review.handler(ctx, { ...args, analysisJson: JSON.stringify({ ...analysis, reps: [] }) }), /no reps/);

// Oversized or non-base64 images are refused.
await assert.rejects(review.handler(ctx, { ...args, sheetJpegBase64: '<svg onload=1>' }), /couldn't be read/);

// A reply with invented evidence: only grounded parts survive.
modelReply = reply('```json\n' + JSON.stringify({
  headline: 'Depth is solid; chest drops on rep 3.',
  verdict: 'minor',
  cues: [
    { title: 'Brace before rep 3', detail: 'Big breath and hold it.', evidence: ['torsoLean'], reps: [3, 9], panels: [4, 12] },
    { title: 'Fix your valgus', detail: 'Knees cave.', evidence: ['kneesIn'], reps: [2], panels: [] },
    { title: 'Bar sits high', detail: 'The bar looks high on the neck.', evidence: ['visual'], reps: [], panels: [2] },
    { title: 'Ungrounded visual', detail: 'No panel cited.', evidence: ['visual'], reps: [], panels: [] },
    { title: 'Fourth', detail: 'Too many.', evidence: ['depth'], reps: [1], panels: [] },
    { title: 'Fifth', detail: 'Too many.', evidence: ['depth'], reps: [1], panels: [] },
  ],
  visual: [{ panel: 2, note: 'Bar high on the traps.' }, { panel: 40, note: 'Not a panel.' }],
  trend: '',
  limits: ['Knee tracking needs a front view.'],
  confidence: 'medium',
}) + '\n```');
const result = JSON.parse(JSON.stringify(await review.handler(ctx, args)));
// Providers that name a clean finish "end_turn" still count.
const endTurn = modelReply.choices[0];
modelReply = { ...modelReply, choices: [{ ...endTurn, finish_reason: 'end_turn' }] };
assert.equal((await review.handler(ctx, args)).review.verdict, 'minor');
fetches.splice(1);
assert.equal(fetches.length, 1);
const sent = fetches[0].body;
assert.equal(sent.model, catalog.defaultModel, 'older clients still get the deployment default');
const alternate = catalog.models.find(({ id }) => id !== catalog.defaultModel).id;
await review.handler(ctx, { ...args, model: alternate });
assert.equal(fetches.at(-1).body.model, alternate);
assert.equal(sent.messages[1].content[1].image_url.url, 'data:image/jpeg;base64,AAAA');
assert.equal(JSON.parse(sent.messages[1].content[0].text).language, 'en');
assert.deepEqual(result.review.cues.map((cue) => cue.title), ['Brace before rep 3', 'Bar sits high', 'Fourth'], 'kneesIn was never measured and a visual cue needs a panel');
assert.deepEqual(result.review.cues[0].reps, [3]);
assert.deepEqual(result.review.cues[0].panels, [4]);
assert.deepEqual(result.review.visual, [{ panel: 2, note: 'Bar high on the traps.' }]);
assert.equal(result.review.trend, undefined);
assert.equal(result.review.verdict, 'minor');
assert.equal(result.model, 'test/vision');
assert.deepEqual(usage.at(-1), { userId: 'users:me', inputTokens: 1200, outputTokens: 300 });

// Pose drawings can support measured cues, but cannot provide visual evidence.
const drawingsOnly = await review.handler(ctx, {
  ...args,
  analysisJson: JSON.stringify({ ...analysis, photographedPanels: [] }),
});
assert.ok(drawingsOnly.review.cues.some((cue) => cue.title === 'Brace before rep 3'));
assert.ok(drawingsOnly.review.cues.every((cue) => !cue.evidence.includes('visual')));
assert.equal(drawingsOnly.review.visual.length, 0);
const mixedSheet = await review.handler(ctx, {
  ...args,
  analysisJson: JSON.stringify({ ...analysis, photographedPanels: [2, 40] }),
});
assert.equal(mixedSheet.review.visual.length, 1);
assert.equal(mixedSheet.review.visual[0].panel, 2);

// Truncated or malformed replies fail cleanly.
modelReply = reply('{"headline":', 'length');
await assert.rejects(review.handler(ctx, args), /incomplete/);
modelReply = reply('{"headline":', 'max_tokens');
await assert.rejects(review.handler(ctx, args), /incomplete/);
modelReply = reply('not json');
await assert.rejects(review.handler(ctx, args), /malformed/);

// Unknown enum values fall back instead of passing through.
const fallback = cleanReview({ headline: 'x', verdict: 'perfect', confidence: 'total', cues: [] }, { checks: new Set(), reps: new Set([1]), panels: new Set([1]) });
assert.equal(fallback.verdict, 'unclear');
assert.equal(fallback.confidence, 'low');

const liftArgs = { sheetJpegBase64: '/9j/AA==' };
fetches.length = 0;
authUser = null;
await assert.rejects(detectLift.handler(ctx, liftArgs), /Sign in/);
authUser = 'users:me';
await assert.rejects(detectLift.handler(ctx, { sheetJpegBase64: 'AAAA' }), /couldn't be read/);
await assert.rejects(detectLift.handler(ctx, { sheetJpegBase64: '/9j/' + 'A'.repeat(1_000_000) }), /couldn't be read/);
remainingTokens = 0;
await assert.rejects(detectLift.handler(ctx, liftArgs), /weekly AI token limit/);
assert.equal(fetches.length, 0);
remainingTokens = 1000;
for (const lift of ['bench', 'deadlift', 'squat']) {
  modelReply = reply(JSON.stringify({ lift, certain: true }));
  assert.equal((await detectLift.handler(ctx, liftArgs)).lift, lift);
}
assert.equal(fetches[0].body.messages[1].content[0].image_url.url, 'data:image/jpeg;base64,/9j/AA==');
assert.deepEqual(usage.at(-1), { userId: 'users:me', inputTokens: 1200, outputTokens: 300 });
for (const decision of ['{"lift":"bench","certain":false}', '{"lift":"row","certain":true}', '{"lift":"squat"}', 'malformed']) {
  modelReply = reply(decision);
  assert.equal((await detectLift.handler(ctx, liftArgs)).lift, null);
}
modelReply = reply('{"lift":"bench","certain":true}', 'length');
assert.equal((await detectLift.handler(ctx, liftArgs)).lift, null);

console.log('FormReviewRegression passed');
