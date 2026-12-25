import assert from 'node:assert/strict';
import fs from 'node:fs';
import ts from '../../web/node_modules/typescript/lib/typescript.js';
const source = fs.readFileSync(new URL('../../convex/sessions.ts', import.meta.url), 'utf8');
function slice(startMarker, endMarker) {
  const start = source.indexOf(startMarker);
  const end = source.indexOf(endMarker, start);
  if (start < 0 || end < 0) throw new Error(`Missing slice from ${startMarker} to ${endMarker}`);
  return source.slice(start, end);
}
const javascript = ts.transpileModule(
  slice('export async function insertEmptySetForUser', '\nconst setMetricsArg')
    + slice('export function createEmptyMetrics', 'export async function updateSetForUser')
    + slice('export function commitMetricsKind', 'export function assertCommitSetMetrics')
    + slice('export async function removeSetForUser', 'export async function removeExerciseFromSessionForUser'),
  {compilerOptions: {module: ts.ModuleKind.CommonJS}},
).outputText;
const exports = {};
const v = new Proxy({}, {get: () => () => ({})});
new Function('exports', 'mutation', 'v', 'getAuthUserId', 'assertSessionCanEditEntries', javascript)(
  exports, config => config, v, async ctx => ctx.userId,
  session => { if (session.status !== 'active') throw new Error('Session cannot be edited'); }
);
const rows = new Map([
  ['exercise-row', {sessionId: 'session', exerciseId: 'exercise'}],
  ['session', {_id: 'session', userId: 'user', status: 'active', totalSets: 0}],
  ['exercise', {exerciseType: 'strength'}],
]);
let insertCount = 0;
const ctx = {userId: 'user', db: {
  get: async id => rows.get(id),
  query: () => {
    const conditions = [];
    let descending = false;
    const query = {
      withIndex: (_, callback) => {
        const q = {eq: (key, value) => {conditions.push([key, value]); return q;}};
        callback(q); return query;
      },
      order: value => {descending = value === 'desc'; return query;},
      first: async () => [...rows.values()].filter(row => conditions.every(([key, value]) => row[key] === value))
        .sort((a, b) => descending ? b.order - a.order : a.order - b.order)[0] ?? null,
    };
    return query;
  },
  delete: async id => rows.delete(id),
  insert: async (_, row) => {const id = `set-${++insertCount}`; rows.set(id, {...row, _id: id}); return id;},
  patch: async (id, patch) => Object.assign(rows.get(id), patch),
}};
const insert = exports.insertEmptySet.handler;
const first = await insert(ctx, {sessionExerciseId: 'exercise-row', clientSetId: 'local-a'});
const retry = await insert(ctx, {sessionExerciseId: 'exercise-row', clientSetId: 'local-a'});
assert.deepEqual(retry, first);
assert.equal(insertCount, 1);
assert.equal(rows.get('session').totalSets, 1);
const second = await insert(ctx, {sessionExerciseId: 'exercise-row', clientSetId: 'local-b'});
assert.notEqual(second.setId, first.setId);
assert.equal(second.order, first.order + 1);
const legacy = await insert(ctx, {sessionExerciseId: 'exercise-row'});
assert.ok(legacy.setId);
ctx.userId = 'other-user';
await assert.rejects(insert(ctx, {sessionExerciseId: 'exercise-row', clientSetId: 'local-a'}), /Session not found/);
ctx.userId = 'user';
const remove = exports.removeSet.handler;
await remove(ctx, {setId: first.setId});
const countAfterDelete = rows.get('session').totalSets;
await remove(ctx, {setId: first.setId});
assert.equal(rows.get('session').totalSets, countAfterDelete);
ctx.userId = null;
await assert.rejects(insert(ctx, {sessionExerciseId: 'exercise-row'}), /Unauthorized/);
console.log('PASS: insert/delete retries are idempotent, legacy callers work, ownership remains enforced');
