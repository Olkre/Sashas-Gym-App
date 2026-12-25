import assert from 'node:assert/strict';
import { mergeWorkoutSnapshot } from '../convex/workoutSnapshotMerge.ts';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

// Exercise the production handlers, including existing set ownership checks.
let userId = 'me';
const context = {
  mergeWorkoutSnapshot,
  getAuthUserId: async () => userId,
  query: definition => definition,
  mutation: definition => definition,
  internalQuery: definition => definition,
  internalMutation: definition => definition,
  paginationOptsValidator: {},
  paginationResultValidator: () => ({}),
  v: new Proxy({}, { get: () => () => ({}) }),
};
vm.createContext(context);
for (const path of ['convex/sessionInvites.ts', 'convex/sessions.ts']) {
  const source = fs.readFileSync(path, 'utf8').replace(/^import .*;\n/gm, '')
    .replace(/export const /g, 'const ').replace(/export async function /g, 'async function ').replace(/export function /g, 'function ');
  vm.runInContext(stripTypeScriptTypes(source), context);
}
vm.runInContext('globalThis.handlers = { invite, state, candidates, remove, addExerciseToSession, updateSet, removeExerciseFromSession, deleteSessionInvites, deleteUserSessionInvites, finishSessionInvites, unlinkUsersSessions, savePartnerSets, getExerciseProgress, commitWorkoutSnapshot, reorderSessionExercisesForUser, mergeExerciseOrder, mergeMetricFields, positionBetween };', context);

const usersSource = fs.readFileSync('convex/users.ts', 'utf8').replace(/^import[\s\S]*?;\n/gm, '').replace(/export const /g, 'const ');
vm.runInContext('(function() {\n' + stripTypeScriptTypes(usersSource) + '\nglobalThis.userHandlers = { unfollowUser, removeFollower, blockUser }; })();', context);

let nextID = 0;
let tables;
function reset() {
  userId = 'me';
  tables = {
    users: [{ _id: 'me', name: 'Me', image: 'https://example.test/me.png' }, { _id: 'friend', name: 'Friend' }, { _id: 'stranger', name: 'Stranger' }],
    profiles: [{ _id: 'private', userId: 'friend', isPrivate: true, imageStorageId: 'photo' }],
    userFriends: [{ _id: 'follow1', userId: 'me', friendUserId: 'friend' }, { _id: 'follow2', userId: 'friend', friendUserId: 'me' }],
    userBlocks: [], sessionInvites: [], sessionInviteMembers: [], userPresence: [],
    gymSessions: [{ _id: 'mine', userId: 'me', status: 'active', startedAt: Date.now(), totalSets: 1 }, { _id: 'theirs', userId: 'friend', status: 'active', startedAt: Date.now(), totalSets: 1 }],
    exercises: ['bench', 'squat', 'curl'].map(_id => ({ _id, name: _id, exerciseType: 'barbell', isArchived: false })),
    sessionExercises: [{ _id: 'myBench', sessionId: 'mine', exerciseId: 'bench', order: 1 }, { _id: 'theirSquat', sessionId: 'theirs', exerciseId: 'squat', order: 1 }],
    exerciseSets: [{ _id: 'mySet', sessionId: 'mine', sessionExerciseId: 'myBench', order: 1, metrics: { kind: 'strength', reps: 5, weightLb: 100 } },
      { _id: 'theirSet', sessionId: 'theirs', sessionExerciseId: 'theirSquat', order: 1, metrics: { kind: 'strength', reps: 8, weightLb: 200 } }],
    exerciseRecommendationCaches: [],
  };
}
const db = {
  get: async id => Object.values(tables).flat().find(row => row._id === id) ?? null,
  insert: async (table, fields) => { const _id = `${table}-${++nextID}`; tables[table].push({ ...fields, _id, _creationTime: nextID }); return _id; },
  patch: async (id, fields) => { const row = await db.get(id); assert.ok(row); Object.assign(row, fields); },
  delete: async id => { for (const table of Object.values(tables)) { const index = table.findIndex(row => row._id === id); if (index >= 0) { table.splice(index, 1); return; } } },
  query: table => {
    let filters = [], descending = false, indexName;
    const values = () => tables[table].filter(row => filters.every(([key, value]) => row[key] === value)).sort((a, b) => {
      const sortField = indexName.includes('order') ? 'order' : indexName.includes('started_at') ? 'startedAt' : '_creationTime';
      const direction = descending ? -1 : 1;
      return direction * ((a[sortField] ?? 0) - (b[sortField] ?? 0));
    });
    const query = {
      withIndex: (name, configure) => { indexName = name; const q = { eq: (key, value) => { filters.push([key, value]); return q; } }; configure(q); return query; },
      order: direction => { descending = direction === 'desc'; return query; },
      first: async () => values()[0] ?? null,
      unique: async () => { assert.ok(values().length <= 1); return values()[0] ?? null; },
      take: async count => { assert.ok(indexName, 'Every read must use an index'); return values().slice(0, count); },
      collect: async () => values(),
    };
    return query;
  },
};
const ctx = { db, storage: { getUrl: async id => `https://example.test/${id}.png`, delete: async () => {} } };
async function call(name, args = {}) {
  const snapshot = structuredClone(tables);
  try { return await (context.handlers[name] ?? context.userHandlers[name]).handler(ctx, args); }
  catch (error) { tables = snapshot; throw error; }
}

const strength = { kind: "strength", reps: 8, weightLb: 100 };
// A completed first commit can be retried after its response is lost.
reset();
tables.gymSessions = tables.gymSessions.filter(row => row.userId !== 'me');
tables.sessionExercises = tables.sessionExercises.filter(row => row.sessionId !== 'mine');
tables.exerciseSets = tables.exerciseSets.filter(row => row.sessionId !== 'mine');
const firstOfflineFinish = { clientWorkoutId: 'android-stable-workout-1', complete: true, pruneMissingExercises: true,
  removedSessionExerciseIds: [], exercises: [{ exerciseId: 'bench', sets: [{ clientSetId: 'offline-set', metrics: strength }] }] };
const firstOfflineResult = await call('commitWorkoutSnapshot', firstOfflineFinish);
const repeatedOfflineResult = await call('commitWorkoutSnapshot', firstOfflineFinish);
assert.equal(repeatedOfflineResult.sessionId, firstOfflineResult.sessionId, 'A lost first completion response must not create another workout');
assert.equal(tables.gymSessions.filter(row => row.userId === 'me').length, 1);
assert.equal(tables.exerciseSets.filter(row => row.clientSetId === 'offline-set').length, 1);
userId = 'stranger';
const otherUserResult = await call('commitWorkoutSnapshot', firstOfflineFinish);
assert.notEqual(otherUserResult.sessionId, firstOfflineResult.sessionId, 'Workout keys are scoped to the owner');


console.log("Workout first-commit retry regression passed");
