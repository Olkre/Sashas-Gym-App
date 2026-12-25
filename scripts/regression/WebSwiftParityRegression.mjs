import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import vm from 'node:vm';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { stripTypeScriptTypes } from 'node:module';
import { build } from 'esbuild';

const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'sgym-web-parity-'));
try {
  const out = path.join(temp, 'workout-session.mjs');
  await build({ entryPoints: ['web/src/features/sessions/workout-session.ts'], outfile: out, bundle: true, platform: 'node', format: 'esm', logLevel: 'silent' });
  const { draftFromServer, mergeRemoteDraft, snapshotExercises, cleanMetrics } = await import(pathToFileURL(out));
  const set = (id, reps, weightLb = 100) => ({ _id: id, order: 1, clientSetId: `client-${id}`, metrics: { kind: 'strength', reps, weightLb } });
  const exercise = (id, sets) => ({ _id: `row-${id}`, exerciseId: id, exerciseName: id, exerciseType: 'barbell', icon: 'barbell', sets });
  const session = exercises => ({ _id: 'session', status: 'active', startedAt: 1, exercises });
  const original = session([exercise('bench', [set('first', 5), set('second', 8)])]);
  const local = draftFromServer(original);
  local[0].sets[0].metrics = { kind: 'strength', reps: 6, weightLb: 100 };
  local[0].sets = local[0].sets.filter(s => s.setId !== 'second');
  local[0].sets.push({ key: 'local-new', metrics: { kind: 'strength', reps: 10, weightLb: 50 } });
  const remote = session([exercise('bench', [set('first', 5, 110), set('second', 8), set('remote-new', 12)]), exercise('squat', [])]);
  const merged = mergeRemoteDraft(local, original, remote, []);
  assert.equal(merged.length, 2, 'Remote exercise additions appear');
  assert.equal(merged[0].sets[0].metrics.reps, 6, 'Local edit survives a remote update');
  assert.equal(merged[0].sets[0].metrics.weightLb, 110, 'A remote weight edit survives a local reps edit');
  assert.ok(merged[0].sets.some(s => s.key === 'local-new'), 'Unsaved local sets survive');
  assert.ok(merged[0].sets.some(s => s.setId === 'remote-new'), 'Remote sets appear');
  assert.ok(!merged[0].sets.some(s => s.setId === 'second'), 'Locally removed sets stay removed');
  const untouched = mergeRemoteDraft(draftFromServer(original), original, remote, []);
  assert.equal(untouched[0].sets[0].metrics.weightLb, 110, 'Untouched sets receive remote changes');
  const removed = mergeRemoteDraft(local, original, remote, ['row-squat']);
  assert.equal(removed.length, 1, 'Pending exercise removal is not resurrected');
  const saved = snapshotExercises(merged, true);
  assert.equal(saved[0].sets[0].clientSetId, 'client-first', 'Retries retain stable set IDs');
  assert.deepEqual(cleanMetrics({ kind: 'strength', reps: 2.7, weightLb: -3 }, 'strength'), { kind: 'strength', reps: 3, weightLb: 0 });
  assert.deepEqual(cleanMetrics({ kind: 'holds', durationSeconds: 10.7, quality: 500 }, 'holds'), { kind: 'holds', durationSeconds: 11, quality: 100 });

  let userId = null;
  const scope = { getAuthUserId: async () => userId, query: d => d,
    v: new Proxy({}, { get: () => () => ({}) }), paginationOptsValidator: {}, paginationResultValidator: () => ({}) };
  vm.createContext(scope);
  const source = (await fs.readFile('convex/plannedWorkouts.ts', 'utf8')).replace(/^import .*;\n/gm, '').replace(/export const /g, 'const ');
  vm.runInContext(stripTypeScriptTypes(source) + '\nglobalThis.handlers = { listMine, getForLink };', scope);
  const rows = [{ _id: 'mine', userId: 'owner', title: 'Upper body', exercises: [], createdAt: 2 }, { _id: 'other', userId: 'other', title: 'Private plan', exercises: [], createdAt: 3 }];
  let reads = 0;
  let owner;
  const ctx = { db: {
    get: async id => rows.find(r => r._id === id),
    query: table => { reads++; assert.equal(table, 'plannedWorkouts'); return {
      withIndex(index, configure) { assert.equal(index, 'by_user_created'); configure({ eq(field, value) { assert.equal(field, 'userId'); owner = value; } }); return this; },
      order(direction) { assert.equal(direction, 'desc'); return this; },
      async paginate(opts) { assert.equal(opts.numItems, 20); return { page: rows.filter(r => r.userId === owner), isDone: true, continueCursor: 'end' }; },
    }; },
  } };
  const args = { paginationOpts: { cursor: null, numItems: 20 } };
  const guest = await scope.handlers.listMine.handler(ctx, args);
  assert.equal(guest.page.length, 0);
  assert.equal(reads, 0, 'Unauthenticated reads do not query plans');
  userId = 'owner';
  const plans = await scope.handlers.listMine.handler(ctx, args);
  assert.equal(plans.page.length, 1);
  assert.equal(plans.page[0].id, 'mine');
  assert.equal(plans.page[0].scheduledFor, null);
  assert.equal(plans.continueCursor, 'end');
  assert.equal(await scope.handlers.getForLink.handler(ctx, { plannedWorkoutId: 'other' }), null, 'Cross-account plan links stay private');
  // Invoke production ownership gates for the newly exposed photo and deletion flows.
  scope.mutation = d => d;
  scope.internalQuery = d => d;
  scope.internalMutation = d => d;
  const sessionSource = (await fs.readFile('convex/sessions.ts', 'utf8')).replace(/^import[\s\S]*?;\n/gm, '').replace(/export const /g, 'const ').replace(/export async function /g, 'async function ').replace(/export function /g, 'function ');
  // `buildSessionListRows` comes from home.ts; the stub keeps this check on ownership.
  scope.buildSessionListRows = async (_ctx, sessions) => sessions.map(() => ({ exercises: [], topCategoryNames: [] }));
  vm.runInContext('(function() {\n' + stripTypeScriptTypes(sessionSource) + '\nglobalThis.sessionHandlers = { listMineSummaries, generateSessionImageUploadUrl, saveSessionImage, removeSessionImage }; })();', scope);
  const userSource = (await fs.readFile('convex/users.ts', 'utf8')).replace(/^import[\s\S]*?;\n/gm, '').replace(/export const /g, 'const ');
  vm.runInContext('(function() {\n' + stripTypeScriptTypes(userSource) + '\nglobalThis.userHandlers = { deleteAccountAndRelatedData, generateProfileImageUploadUrl, saveProfileImage }; })();', scope);
  userId = null;
  for (const handler of Object.values(scope.userHandlers)) await assert.rejects(() => handler.handler(ctx, { storageId: 'photo' }), /Unauthorized/);
  for (const name of ['generateSessionImageUploadUrl', 'saveSessionImage', 'removeSessionImage']) await assert.rejects(() => scope.sessionHandlers[name].handler(ctx, { sessionId: 'other', storageId: 'photo' }), /Unauthorized/);
  const guestHistory = await scope.sessionHandlers.listMineSummaries.handler(ctx, args);
  assert.equal(guestHistory.page.length, 0);
  userId = 'owner';
  for (const name of ['generateSessionImageUploadUrl', 'saveSessionImage', 'removeSessionImage']) await assert.rejects(() => scope.sessionHandlers[name].handler(ctx, { sessionId: 'other', storageId: 'photo' }), /Session not found/);
  const workoutRows = [{ _id: 'own-workout', userId: 'owner', status: 'completed', startedAt: 1, totalSets: 5 }, { _id: 'private-workout', userId: 'other', status: 'completed', startedAt: 2 }];
  let historyFilters = [];
  const historyCtx = { db: { query(table) {
    if (table === 'sessionExercises') return { withIndex(index, configure) { assert.equal(index, 'by_session_order'); configure({ eq(field, value) { assert.equal(field, 'sessionId'); assert.equal(value, 'own-workout'); } }); return this; }, async take(limit) { assert.ok(limit <= 100); return []; } };
    assert.equal(table, 'gymSessions');
    return {
      withIndex(index, configure) { assert.equal(index, 'by_user_status_started_at'); const q = { eq(field, value) { historyFilters.push([field, value]); return q; } }; configure(q); return this; },
      order() { return this; },
      async paginate() { return { page: workoutRows.filter(row => historyFilters.every(([field, value]) => row[field] === value)), isDone: true, continueCursor: 'end' }; },
    };
  } } };
  const workouts = await scope.sessionHandlers.listMineSummaries.handler(historyCtx, args);
  assert.equal(workouts.page.length, 1);
  assert.equal(workouts.page[0].id, 'own-workout');
  console.log('Web Swift parity regression passed: draft merging, stable save IDs, owned plan/workout pagination, private links, photo ownership and account deletion authentication.');
} finally {
  await fs.rm(temp, { recursive: true, force: true });
}
