import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { build } from 'esbuild';

const temp = await fs.mkdtemp(path.resolve('web/node_modules/.sgym-plan-actions-'));
// The renderer imports the browser router, which reads the current path on load.
globalThis.window = { location: { pathname: '/app/coach' } };
try {
  const out = path.join(temp, 'renderer.mjs');
  await build({ entryPoints: ['web/src/components/McpUiRenderer.tsx'], outfile: out, bundle: true, platform: 'node', format: 'esm', jsx: 'automatic', alias: { '@sgym/chat': path.resolve('web/chat/src/components/theme-provider.tsx') }, banner: { js: "import { createRequire } from 'node:module'; const require = createRequire(import.meta.url);" }, external: ['react', 'react-dom', 'react/jsx-runtime'], logLevel: 'silent' });
  const { McpUiRenderer } = await import(pathToFileURL(out));
  const { createElement } = await import(pathToFileURL(path.resolve('web/node_modules/react/index.js')));
  const { renderToStaticMarkup } = await import(pathToFileURL(path.resolve('web/node_modules/react-dom/server.node.js')));
  const plan = { id: 'plan-one', title: 'Leg day', exercises: [{ exerciseName: 'Leg Press', sets: [{ reps: 12, weightLb: 100 }] }] };
  const content = `:::sgym-ui workout-plan\n${JSON.stringify(plan)}\n:::`;
  const html = renderToStaticMarkup(createElement(McpUiRenderer, { content, onImportPlan: async () => 'workout', hasActiveWorkout: true }));
  assert.match(html, /aria-label="Accept Leg Press"/, 'Chat plans must expose exercise acceptance');
  assert.match(html, /aria-label="Reject Leg Press"/, 'Chat plans must expose exercise rejection');
  assert.match(html, /Add to current workout/, 'Chat plans must offer bulk addition to the active workout');
  const guest = renderToStaticMarkup(createElement(McpUiRenderer, { content }));
  assert.doesNotMatch(guest, /aria-label="Accept Leg Press"/, 'Read-only renderers must not advertise unavailable writes');
  const streaming = renderToStaticMarkup(createElement(McpUiRenderer, { content, streaming: true, onImportPlan: async () => 'workout' }));
  assert.doesNotMatch(streaming, /aria-label="Accept Leg Press"/, 'A plan still streaming must not expose changing write targets');
  const modelOut = path.join(temp, 'planned-workout.mjs');
  await build({ entryPoints: ['web/src/features/sessions/planned-workout.ts'], outfile: modelOut, bundle: true, platform: 'node', format: 'esm', logLevel: 'silent' });
  const { importWorkoutPlan, workoutPlanFromBlock, resolvePlannedExercises, exercisePlanKey } = await import(pathToFileURL(modelOut));
  const inline = workoutPlanFromBlock({ title: 'Leg day', exercises: plan.exercises });
  assert.ok(inline.id.startsWith('inline-'));
  assert.equal(inline.id, workoutPlanFromBlock({ title: 'Leg day', exercises: plan.exercises }).id, 'Inline plan IDs remain stable');
  assert.equal(workoutPlanFromBlock({ title: 'Bad metrics', exercises: [{ exerciseName: 'Leg Press', sets: [{ reps: -5 }] }] }), null);
  const catalog = [{ id: 'press', name: 'Leg Press (Machine)', isArchived: false }, { id: 'curl', name: 'Leg Curl', isArchived: false }];
  const writes = [], stored = new Map();
  let creates = 0;
  const dependencies = {
    catalog, getSession: async () => { creates++; return 'active-workout'; },
    addExercise: async (sessionId, exerciseId) => { writes.push({ sessionId, exerciseId }); },
    store: (key, value) => stored.set(key, value),
  };
  const id = await importWorkoutPlan(plan, dependencies);
  assert.equal(id, 'active-workout');
  assert.deepEqual(writes, [{ sessionId: 'active-workout', exerciseId: 'press' }]);
  assert.deepEqual(JSON.parse(stored.get(exercisePlanKey(id, 'press'))).exercise.sets, plan.exercises[0].sets, 'Accepted plan metrics are retained as suggestions');
  assert.equal(stored.has(exercisePlanKey(id, 'curl')), false, 'Unselected exercises receive no suggestions');
  assert.equal('metrics' in writes[0], false, 'Importing a plan does not log completed sets');
  writes.length = 0;
  await assert.rejects(() => importWorkoutPlan({ ...plan, exercises: [...plan.exercises, { exerciseName: 'Unavailable', sets: [] }] }, dependencies), /Couldn’t match/);
  assert.equal(writes.length, 0, 'Resolve all selections before adding any exercise');
  assert.equal(creates, 1, 'An unmatched plan does not create a workout');
  assert.throws(() => resolvePlannedExercises(plan, [...catalog, { id: 'press-two', name: 'Leg Press (Smith)', isArchived: false }]), /Couldn’t match/, 'Ambiguous names are not silently substituted');
  await assert.rejects(() => importWorkoutPlan(plan, { ...dependencies, addExercise: async () => { throw new Error('Offline'); } }), /Offline/, 'Save failures reach the card instead of showing approval');
  console.log('Coach plan controls regression passed: accept/reject/bulk controls, read-only and streaming states, exact matching, selected-only import, suggestions and save failures.');
} finally { await fs.rm(temp, { recursive: true, force: true }); }
