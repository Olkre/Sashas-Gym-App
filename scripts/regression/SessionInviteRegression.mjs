import assert from 'node:assert/strict';
import { mergeWorkoutSnapshot } from '../../convex/workoutSnapshotMerge.ts';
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
const inviteArgs = { sessionId: 'mine', friendUserId: 'friend' };
reset();
userId = null;
assert.equal((await call('candidates')).length, 0);
await assert.rejects(call('invite', inviteArgs), /Unauthorized/);
userId = 'stranger';
await assert.rejects(call('invite', inviteArgs), /Active session not found/);
await assert.rejects(call('state', { sessionId: 'mine' }), /Active session not found/);
reset();
tables.userFriends.pop();
assert.equal((await call('candidates')).length, 0, 'One-way follows cannot invite');
await assert.rejects(call('invite', inviteArgs), /follow each other/);
assert.equal(tables.sessionInvites.length, 0);
reset();
for (const [userId, blockedUserId] of [['me', 'friend'], ['friend', 'me']]) {
  tables.userBlocks = [{ _id: 'block', userId, blockedUserId }];
  await assert.rejects(call('invite', inviteArgs), /follow each other/);
  assert.equal((await call('candidates')).length, 0);
}
reset();
const candidate = (await call('candidates'))[0];
assert.equal(candidate.imageUrl, 'https://example.test/photo.png');
assert.equal(candidate.name, 'Friend');
const linkId = await call('invite', inviteArgs);
assert.equal(tables.sessionInvites[0].status, 'accepted', 'Mutual followers link without acceptance');
assert.equal(await call('invite', inviteArgs), linkId, 'Retry must be idempotent');
assert.equal(tables.sessionInvites.length, 1);
const exerciseOrder = sessionId => tables.sessionExercises.filter(row => row.sessionId === sessionId).sort((a, b) => a.order - b.order || String(a._id).localeCompare(String(b._id))).map(row => row.exerciseId);
for (const sessionId of ['mine', 'theirs']) {
  assert.deepEqual(tables.sessionExercises.filter(row => row.sessionId === sessionId).map(row => row.exerciseId).sort(), ['bench', 'squat']);
}
assert.deepEqual(exerciseOrder('mine'), ['bench', 'squat'], 'Linked sessions share host order, then exercises only the friend had');
assert.deepEqual(exerciseOrder('theirs'), ['bench', 'squat']);
assert.equal(tables.exerciseSets.length, 2, 'Linking must never copy weights, reps, or sets');
assert.equal(tables.gymSessions.find(row => row._id === 'theirs').totalSets, 1);
let state = await call('state', { sessionId: 'mine' });
assert.equal(state.invitation.person.imageUrl, 'https://example.test/photo.png');
assert.equal(state.friendExercises.find(row => row.exerciseId === 'squat').sets[0].metrics.weightLb, 200);
assert.equal(state.friendExercises.find(row => row.exerciseId === 'bench').sets.length, 0);
assert.equal(state.me.imageUrl, 'https://example.test/me.png');
userId = 'friend';
state = await call('state');
assert.equal(state.sessionId, 'theirs');
assert.equal(state.invitation.person.userId, 'me');
await assert.rejects(call('updateSet', { setId: 'mySet', metrics: { kind: 'strength', reps: 1, weightLb: 1 } }), /Session not found/);
await call('addExerciseToSession', { sessionId: 'theirs', exerciseId: 'curl' });
assert.ok(tables.sessionExercises.some(row => row.sessionId === 'mine' && row.exerciseId === 'curl'), 'Friend additions mirror back to me');
assert.equal(tables.exerciseSets.filter(row => row.sessionId === 'mine').length, 1, 'Mirroring cannot add sets to the other person');
userId = 'me';
await call('updateSet', { setId: 'mySet', metrics: { kind: 'strength', reps: 7, weightLb: 110 } });
assert.equal(tables.exerciseSets.find(row => row._id === 'theirSet').metrics.weightLb, 200);
assert.equal(tables.exerciseSets.find(row => row._id === 'theirSet').metrics.reps, 8);
const theirCurl = tables.sessionExercises.find(row => row.sessionId === 'theirs' && row.exerciseId === 'curl');
const theirCurlSet = tables.exerciseSets.find(row => row.sessionExerciseId === theirCurl._id);
theirCurlSet.metrics = { kind: 'strength', reps: 8, weightLb: 30 };
const curl = tables.sessionExercises.find(row => row.sessionId === 'mine' && row.exerciseId === 'curl');
await call('removeExerciseFromSession', { sessionExerciseId: curl._id });
assert.ok(tables.sessionExercises.some(row => row.sessionId === 'theirs' && row.exerciseId === 'curl'), 'Removing mine must preserve their logged exercise');
assert.equal(tables.exerciseSets.find(row => row.sessionExerciseId === theirCurl._id).metrics.reps, 8);
assert.ok(!tables.sessionExercises.some(row => row.sessionId === 'mine' && row.exerciseId === 'curl'), 'My empty copy is gone');
userId = 'friend';
await call('addExerciseToSession', { sessionId: 'theirs', exerciseId: 'curl' });
assert.equal(tables.sessionExercises.filter(row => row.exerciseId === 'curl').length, 1, 'Repeating an add does not duplicate the exercise');
assert.ok(!tables.sessionExercises.some(row => row.sessionId === 'mine' && row.exerciseId === 'curl'), 'Backfill must not undo a removal');
userId = 'me';
tables.userFriends.pop();
assert.equal((await call('state')).invitation, null, 'Unfollowing revokes friend access');
tables.userFriends.push({ _id: 'follow2', userId: 'friend', friendUserId: 'me' });
tables.userBlocks.push({ _id: 'block', userId: 'friend', blockedUserId: 'me' });
assert.equal((await call('state')).invitation, null, 'Blocking revokes live access');
tables.userBlocks = [];
userId = 'stranger';
await assert.rejects(call('remove', { invitationId: linkId }), /Invitation not found/);
userId = 'friend';
await call('remove', { invitationId: linkId });
assert.equal(tables.sessionInvites.length, 0, 'Either participant may unlink');
assert.equal(tables.exerciseSets.find(row => row._id === 'mySet').metrics.reps, 7);
assert.equal(tables.exerciseSets.find(row => row._id === 'theirSet').metrics.reps, 8);
reset();
tables.gymSessions = tables.gymSessions.filter(row => row._id !== 'theirs');
tables.sessionExercises = tables.sessionExercises.filter(row => row.sessionId !== 'theirs');
tables.exerciseSets = tables.exerciseSets.filter(row => row.sessionId !== 'theirs');
await call('invite', inviteArgs);
const friendSession = tables.gymSessions.find(row => row.userId === 'friend');
assert.equal(friendSession.status, 'active', 'An offline friend gets a linked workout draft');
assert.equal(friendSession.totalSets, 0);
assert.equal(tables.exerciseSets.filter(row => row.sessionId === friendSession._id).length, 0);
await context.handlers.deleteSessionInvites(ctx, 'mine');
assert.equal(tables.sessionInvites.length, 0);
reset();
await call('invite', inviteArgs);
await context.handlers.deleteUserSessionInvites(ctx, 'friend');
assert.equal(tables.sessionInvites.length, 0, 'Account deletion removes both sides of a link');
assert.equal(tables.exerciseSets.length, 2, 'Unlinking cannot erase anyone’s workout');
for (const name of ['unfollowUser', 'removeFollower', 'blockUser']) {
  reset();
  await call('invite', inviteArgs);
  await call(name, { userId: 'friend' });
  assert.equal(tables.sessionInvites.length, 0, `${name} must release the link`);
  assert.equal(tables.exerciseSets.length, 2, `${name} must preserve recorded sets`);
}
reset();
await call('invite', inviteArgs);
tables.gymSessions[0].status = 'completed';
await context.handlers.finishSessionInvites(ctx, 'mine');
assert.equal(tables.sessionInvites.length, 1, 'Keep the link for the participant still training');
userId = 'friend';
await call('addExerciseToSession', { sessionId: 'theirs', exerciseId: 'curl' });
assert.ok(!tables.sessionExercises.some(row => row.sessionId === 'mine' && row.exerciseId === 'curl'), 'Never add exercises to a finished workout');
tables.gymSessions[1].status = 'completed';
await context.handlers.finishSessionInvites(ctx, 'theirs');
assert.equal(tables.sessionInvites.length, 0, 'Release links once both workouts finish');
reset();
tables.exerciseSets.push(...Array.from({ length: 1000 }, (_, i) => ({ _id: `many-${i}`, sessionId: 'mine', sessionExerciseId: 'myBench', order: i + 2, metrics: { kind: 'strength', reps: 1, weightLb: 1 } })));
await assert.rejects(call('invite', inviteArgs), /Too many sets/);
assert.equal(tables.sessionInvites.length, 0, 'An oversized workout must fail atomically');
reset();
tables.gymSessions[0].status = 'completed';
await assert.rejects(call('invite', inviteArgs), /Active session not found/);
reset();
const editableLink = await call('invite', inviteArgs);
const theirBench = tables.sessionExercises.find(row => row.sessionId === 'theirs' && row.exerciseId === 'bench');
const partnerSave = { sessionId: 'mine', sessionExerciseId: theirBench._id,
  sets: [{ clientSetId: 'phone-set-1', metrics: { kind: 'strength', reps: 10, weightLb: 75 }, notes: 'Partner set' }], removedSetIds: [] };
const firstSave = await call('savePartnerSets', partnerSave);
assert.equal(firstSave.sets.length, 1);
const partnerSetId = firstSave.sets[0].setId;
assert.equal(tables.exerciseSets.find(row => row._id === partnerSetId).sessionId, 'theirs');
assert.equal(tables.exerciseSets.find(row => row._id === 'mySet').metrics.weightLb, 100, 'Recording a partner must not affect my sets');
await call('savePartnerSets', partnerSave);
assert.equal(tables.exerciseSets.filter(row => row.clientSetId === 'phone-set-1').length, 1, 'Retry cannot duplicate a set');
await call('savePartnerSets', { ...partnerSave, sets: [{ clientSetId: 'phone-set-1', setId: partnerSetId, metrics: { kind: 'strength', reps: 12, weightLb: 80 } }] });
assert.equal(tables.exerciseSets.find(row => row._id === partnerSetId).metrics.reps, 12);
assert.equal(tables.gymSessions.find(row => row._id === 'theirs').totalSets, 2);
await assert.rejects(call('savePartnerSets', { ...partnerSave, sessionExerciseId: 'myBench' }), /Partner exercise not found/);
await assert.rejects(call('savePartnerSets', { ...partnerSave, removedSetIds: ['mySet'] }), /Partner set not found/);
await assert.rejects(call('savePartnerSets', { ...partnerSave, sets: [{ clientSetId: 'bad', setId: 'mySet', metrics: { kind: 'strength', reps: 1 } }] }), /partner set changed/);
for (const metrics of [{ kind: 'strength', reps: -1 }, { kind: 'strength', reps: 2.5 }, { kind: 'strength', reps: 1, weightLb: Infinity }, { kind: 'holds', durationSeconds: 10 }]) {
  await assert.rejects(call('savePartnerSets', { ...partnerSave, sets: [{ clientSetId: 'bad', metrics }] }), /nonnegative|whole numbers|Incorrect metrics/);
}
userId = 'stranger';
await assert.rejects(call('savePartnerSets', partnerSave), /Active session not found/);
userId = null;
await assert.rejects(call('savePartnerSets', partnerSave), /Unauthorized/);
userId = 'friend';
await call('savePartnerSets', { sessionId: 'theirs', sessionExerciseId: 'myBench', sets: [{ clientSetId: 'friend-edit', setId: 'mySet', metrics: { kind: 'strength', reps: 6, weightLb: 110 } }], removedSetIds: [] });
assert.equal(tables.exerciseSets.find(row => row._id === 'mySet').metrics.reps, 6, 'Either linked participant can record the other');
userId = 'me';
await call('savePartnerSets', { ...partnerSave, sets: [], removedSetIds: [partnerSetId] });
assert.ok(!tables.exerciseSets.some(row => row._id === partnerSetId));
assert.ok(tables.exerciseSets.some(row => row._id === 'theirSet'), 'Deleting a partner set must retain unrelated exercise sets');
assert.equal(tables.gymSessions.find(row => row._id === 'theirs').totalSets, 1);
tables.userFriends.pop();
await assert.rejects(call('savePartnerSets', partnerSave), /no longer linked/);
tables.userFriends.push({ _id: 'follow2', userId: 'friend', friendUserId: 'me' });
tables.userBlocks.push({ _id: 'block', userId: 'friend', blockedUserId: 'me' });
await assert.rejects(call('savePartnerSets', partnerSave), /no longer linked/);
tables.userBlocks = [];
tables.gymSessions[1].status = 'completed';
await assert.rejects(call('savePartnerSets', partnerSave), /Active session not found/);
tables.gymSessions[1].status = 'active';
await call('remove', { invitationId: editableLink });
await assert.rejects(call('savePartnerSets', partnerSave), /no longer linked/);
reset();
await call('invite', inviteArgs);
const cardioRow = tables.sessionExercises.find(row => row.sessionId === 'theirs' && row.exerciseId === 'bench');
tables.exercises.find(row => row._id === 'bench').exerciseType = 'cardio';
tables.exerciseSets.push({ _id: 'cardioSet', sessionId: 'theirs', sessionExerciseId: cardioRow._id, order: 1,
  metrics: { kind: 'cardio', durationMinutes: 10, distanceMiles: 2, calories: 100, effort: 50 } });
const cardioSave = { sessionId: 'mine', sessionExerciseId: cardioRow._id, sets: [{ clientSetId: 'cardio-edit', setId: 'cardioSet', metrics: { kind: 'cardio', durationMinutes: 15, effort: 70 } }], removedSetIds: [] };
await call('savePartnerSets', cardioSave);
assert.equal(tables.exerciseSets.find(row => row._id === 'cardioSet').metrics.distanceMiles, 2, 'Editing duration must preserve recorded distance');
assert.equal(tables.exerciseSets.find(row => row._id === 'cardioSet').metrics.calories, 100);
await assert.rejects(call('savePartnerSets', { ...cardioSave, sets: [{ clientSetId: 'bad-effort', metrics: { kind: 'cardio', effort: 101 } }] }), /between 0 and 100/);
// The friend toggle must load the other participant's completed exercise history,
// without mixing in mine or granting access outside an authorized workout link.
reset();
await call('invite', inviteArgs);
for (const [owner, weight] of [['me', 100], ['friend', 75]]) {
  const sessionId = `history-${owner}`;
  const sessionExerciseId = `history-exercise-${owner}`;
  tables.gymSessions.push({ _id: sessionId, userId: owner, status: 'completed', startedAt: 1000 });
  tables.sessionExercises.push({ _id: sessionExerciseId, sessionId, exerciseId: 'bench', order: 1 });
  tables.exerciseSets.push({ _id: `history-set-${owner}`, sessionId, sessionExerciseId, order: 1,
    metrics: { kind: 'strength', reps: 10, weightLb: weight }, createdAt: 1000 });
}
const historyArgs = { exerciseId: 'bench', linkedSessionId: 'mine', historyOffset: 0, historyLimit: 30 };
const friendProgress = await call('getExerciseProgress', historyArgs);
assert.equal((await call('getExerciseProgress', { ...historyArgs, linkedUserId: 'friend' })).rep_history[0].session_id, 'history-friend', 'A caller can request their linked partner by identity');
assert.equal(await call('getExerciseProgress', { ...historyArgs, linkedUserId: 'stranger' }), null, 'An explicit unrelated user cannot expose history');
assert.equal(await call('getExerciseProgress', { exerciseId: 'bench', linkedUserId: 'friend' }), null, 'A target identity alone does not authorize access');
assert.equal(friendProgress.rep_history.length, 1, 'Previously must show the friend\'s completed workouts');
assert.equal(friendProgress.rep_history[0].session_id, 'history-friend');
assert.equal(friendProgress.highest_weight.weight, 75, 'Friend progress cannot include my personal record');
assert.equal((await call('getExerciseProgress', { exerciseId: 'bench' })).rep_history[0].session_id, 'history-me');
userId = 'friend';
assert.equal((await call('getExerciseProgress', { ...historyArgs, linkedSessionId: 'theirs' })).rep_history[0].session_id, 'history-me', 'Either participant can view the other\'s history');
userId = 'stranger';
assert.equal(await call('getExerciseProgress', historyArgs), null);
userId = null;
assert.equal(await call('getExerciseProgress', historyArgs), null);
userId = 'me';
assert.equal(await call('getExerciseProgress', { ...historyArgs, exerciseId: 'curl' }), null, 'Unlinked exercises cannot expose history');
tables.userFriends.pop();
assert.equal(await call('getExerciseProgress', historyArgs), null, 'Unfollowing revokes history access');
tables.userFriends.push({ _id: 'follow2', userId: 'friend', friendUserId: 'me' });
for (const [userId, blockedUserId] of [['me', 'friend'], ['friend', 'me']]) {
  tables.userBlocks = [{ _id: 'block', userId, blockedUserId }];
  assert.equal(await call('getExerciseProgress', historyArgs), null, 'Blocking in either direction revokes history access');
}
tables.userBlocks = [];
await call('remove', { invitationId: tables.sessionInvites[0]._id });
assert.equal(await call('getExerciseProgress', historyArgs), null, 'Unlinking revokes history access');
reset();
const strength = { kind: 'strength', reps: 8, weightLb: 135 };
const snapshot = {
  sessionId: 'mine',
  complete: true,
  pruneMissingExercises: false,
  removedSessionExerciseIds: [],
  exercises: [{ exerciseId: 'bench', sessionExerciseId: 'myBench', sets: [{ clientSetId: 'phone-1', setId: 'mySet', metrics: strength, notes: 'Solid' }] }],
};
userId = null;
await assert.rejects(call('commitWorkoutSnapshot', snapshot), /Unauthorized/);
userId = 'friend';
await assert.rejects(call('commitWorkoutSnapshot', snapshot), /Session not found/);
userId = 'me';
tables.sessionExercises.push({ _id: 'mySquat', sessionId: 'mine', exerciseId: 'squat', order: 2 });
tables.exerciseSets.push({ _id: 'emptySet', sessionId: 'mine', sessionExerciseId: 'mySquat', order: 1, metrics: { kind: 'strength', reps: 0, weightLb: 0 } });
const firstCommit = await call('commitWorkoutSnapshot', snapshot);
assert.equal(firstCommit.sessionId, 'mine');
assert.equal(firstCommit.status, 'completed');
assert.equal(tables.exerciseSets.filter(row => row.clientSetId === 'phone-1').length, 1, 'A set is stored once');
assert.equal(tables.exerciseSets.find(row => row._id === 'mySet').metrics.reps, 8);
assert.equal(tables.exerciseSets.find(row => row._id === 'mySet').notes, 'Solid');
assert.equal(tables.exerciseSets.some(row => row._id === 'emptySet'), false, 'Finishing removes empty sets');
assert.ok(tables.sessionExercises.some(row => row._id === 'mySquat'), 'An exercise still syncing from a partner stays until this phone owns it');
const endedAt = tables.gymSessions.find(row => row._id === 'mine').endedAt;
await call('commitWorkoutSnapshot', snapshot);
assert.equal(tables.exerciseSets.filter(row => row.sessionExerciseId === 'myBench').length, 1, 'Retrying a lost save cannot duplicate sets');
assert.equal(tables.gymSessions.find(row => row._id === 'mine').endedAt, endedAt, 'Retrying does not move the finish time');
await call('commitWorkoutSnapshot', { ...snapshot, exercises: [{ exerciseId: 'bench', sessionExerciseId: 'myBench', sets: [{ clientSetId: 'phone-1', metrics: { kind: 'strength', reps: 10, weightLb: 145 } }] }] });
assert.equal(tables.exerciseSets.find(row => row._id === 'mySet').metrics.reps, 10, 'A retry without the server id still updates the original set');
await assert.rejects(call('commitWorkoutSnapshot', { ...snapshot, exercises: [{ exerciseId: 'bench', sets: [{ clientSetId: 'bad', metrics: { kind: 'holds', durationSeconds: 5 } }] }] }), /Incorrect metrics/);
assert.equal(tables.exerciseSets.find(row => row._id === 'mySet').metrics.reps, 10, 'A rejected save leaves the workout unchanged');
await call('commitWorkoutSnapshot', { ...snapshot, pruneMissingExercises: true, exercises: [{ exerciseId: 'bench', sessionExerciseId: 'myBench', sets: [{ clientSetId: 'phone-1', metrics: strength }] }] });
assert.equal(tables.sessionExercises.some(row => row._id === 'mySquat'), false, 'History edits replace the saved exercise list');
assert.equal(tables.exerciseSets.find(row => row._id === 'theirSet').metrics.reps, 8, 'Saving my workout cannot change a friend');
const created = await call('commitWorkoutSnapshot', { complete: false, pruneMissingExercises: false, removedSessionExerciseIds: [], exercises: [{ exerciseId: 'curl', sets: [{ clientSetId: 'new-set', metrics: { kind: 'strength', reps: 12, weightLb: 40 } }] }] });
assert.notEqual(created.sessionId, 'mine', 'A finished workout is not reused for a new active one');
assert.equal(tables.gymSessions.find(row => row._id === created.sessionId).status, 'active');
assert.equal(tables.exerciseSets.filter(row => row.clientSetId === 'new-set').length, 1);

reset();
tables.gymSessions[0].activeTimerStartedAt = 111;
tables.gymSessions[0].activeTimerDurationSeconds = 90;
tables.gymSessions[1].activeTimerStartedAt = 222;
tables.gymSessions[1].activeTimerDurationSeconds = 45;
await call('invite', inviteArgs);
assert.equal(tables.gymSessions.find(row => row._id === 'mine').activeTimerStartedAt, 111, 'Linking must not copy or clear my rest timer');
assert.equal(tables.gymSessions.find(row => row._id === 'mine').activeTimerDurationSeconds, 90);
assert.equal(tables.gymSessions.find(row => row._id === 'theirs').activeTimerStartedAt, 222, 'Linking must not copy or clear their rest timer');
assert.equal(tables.gymSessions.find(row => row._id === 'theirs').activeTimerDurationSeconds, 45);

reset();
await call('invite', inviteArgs);
userId = 'friend';
await call('addExerciseToSession', { sessionId: 'theirs', exerciseId: 'curl' });
userId = 'me';
const mySquat = tables.sessionExercises.find(row => row.sessionId === 'mine' && row.exerciseId === 'squat');
const myBench = tables.sessionExercises.find(row => row.sessionId === 'mine' && row.exerciseId === 'bench');
await context.handlers.reorderSessionExercisesForUser(ctx, 'me', 'mine', [mySquat._id, myBench._id]);
assert.deepEqual(exerciseOrder('mine'), ['squat', 'bench', 'curl'], 'A stale reorder keeps the exercise this phone has not listed');
assert.deepEqual(exerciseOrder('theirs'), ['squat', 'bench', 'curl'], 'Both sessions follow the merged order');
const myCurl = tables.sessionExercises.find(row => row.sessionId === 'mine' && row.exerciseId === 'curl');
await context.handlers.reorderSessionExercisesForUser(ctx, 'me', 'mine', [myCurl._id, myBench._id, mySquat._id]);
assert.deepEqual(exerciseOrder('mine'), ['curl', 'bench', 'squat']);
assert.deepEqual(exerciseOrder('theirs'), ['curl', 'bench', 'squat']);
await call('commitWorkoutSnapshot', {
  sessionId: 'mine', complete: false, pruneMissingExercises: false, removedSessionExerciseIds: [],
  exercises: [
    { exerciseId: 'squat', sessionExerciseId: mySquat._id, sets: [{ clientSetId: 'squat-set', metrics: { kind: 'strength', reps: 3, weightLb: 50 } }] },
    { exerciseId: 'bench', sessionExerciseId: myBench._id, sets: [{ clientSetId: 'bench-set', setId: 'mySet', metrics: { kind: 'strength', reps: 5, weightLb: 100 } }] },
    { exerciseId: 'curl', sessionExerciseId: myCurl._id, sets: [{ clientSetId: 'curl-set', metrics: { kind: 'strength', reps: 0, weightLb: 0 } }] },
  ],
});
assert.deepEqual(exerciseOrder('mine'), ['curl', 'bench', 'squat'], 'A linked snapshot must not rewrite order from the client array');
assert.deepEqual(exerciseOrder('theirs'), ['curl', 'bench', 'squat']);

reset();
tables.exercises.push({ _id: 'press', name: 'press', exerciseType: 'barbell', isArchived: false });
await call('invite', inviteArgs);
userId = 'friend';
await call('addExerciseToSession', { sessionId: 'theirs', exerciseId: 'press' });
userId = 'me';
const myPress = tables.sessionExercises.find(row => row.sessionId === 'mine' && row.exerciseId === 'press');
await call('removeExerciseFromSession', { sessionExerciseId: myPress._id });
assert.ok(!tables.sessionExercises.some(row => row.exerciseId === 'press'), 'An empty exercise disappears for both people');
assert.ok(tables.sessionInvites[0].removedExerciseIds.includes('press'), 'Removing the last copy tombstones the exercise');
await call('commitWorkoutSnapshot', {
  sessionId: 'mine', complete: false, pruneMissingExercises: false, removedSessionExerciseIds: [],
  exercises: [
    { exerciseId: 'bench', sessionExerciseId: 'myBench', sets: [{ clientSetId: 'bench-keep', setId: 'mySet', metrics: { kind: 'strength', reps: 5, weightLb: 100 } }] },
    { exerciseId: 'press', sets: [{ clientSetId: 'ghost', metrics: { kind: 'strength', reps: 0, weightLb: 0 } }] },
  ],
});
assert.ok(!tables.sessionExercises.some(row => row.exerciseId === 'press'), 'A stale empty snapshot does not resurrect a removed exercise');
await call('commitWorkoutSnapshot', {
  sessionId: 'mine', complete: false, pruneMissingExercises: false, removedSessionExerciseIds: [],
  exercises: [
    { exerciseId: 'bench', sessionExerciseId: 'myBench', sets: [{ clientSetId: 'bench-keep', setId: 'mySet', metrics: { kind: 'strength', reps: 5, weightLb: 100 } }] },
    { exerciseId: 'press', sets: [{ clientSetId: 'press-real', metrics: { kind: 'strength', reps: 8, weightLb: 40 } }] },
  ],
});
assert.ok(tables.sessionExercises.some(row => row.sessionId === 'mine' && row.exerciseId === 'press'), 'Logged sets bring a removed exercise back');
assert.ok(tables.sessionExercises.some(row => row.sessionId === 'theirs' && row.exerciseId === 'press'), 'Bringing it back shows it to both people');
assert.ok(!tables.sessionInvites[0].removedExerciseIds.includes('press'));

reset();
await call('invite', inviteArgs);
const partnerBench = tables.sessionExercises.find(row => row.sessionId === 'theirs' && row.exerciseId === 'bench');
const base = { kind: 'strength', reps: 5, weightLb: 100 };
const opened = await call('savePartnerSets', {
  sessionId: 'mine', sessionExerciseId: partnerBench._id,
  sets: [{ clientSetId: 'merge-set', metrics: base }], removedSetIds: [],
});
const mergedSetId = opened.sets[0].setId;
tables.exerciseSets.find(row => row._id === mergedSetId).metrics = { kind: 'strength', reps: 8, weightLb: 100 };
const merged = await call('savePartnerSets', {
  sessionId: 'mine', sessionExerciseId: partnerBench._id, removedSetIds: [],
  sets: [{ clientSetId: 'merge-set', setId: mergedSetId, metrics: { kind: 'strength', reps: 5, weightLb: 110 }, baseMetrics: base, baseNotes: '' }],
});
assert.equal(merged.sets[0].metrics.reps, 8, 'A field the server changed is kept');
assert.equal(merged.sets[0].metrics.weightLb, 110, 'A field only this phone changed is applied');
assert.equal(tables.exerciseSets.find(row => row._id === mergedSetId).metrics.reps, 8);
assert.equal(tables.exerciseSets.find(row => row._id === mergedSetId).metrics.weightLb, 110);
const conflict = await call('savePartnerSets', {
  sessionId: 'mine', sessionExerciseId: partnerBench._id, removedSetIds: [],
  sets: [{ clientSetId: 'merge-set', setId: mergedSetId, metrics: { kind: 'strength', reps: 6, weightLb: 110 }, baseMetrics: base }],
});
assert.equal(conflict.sets[0].metrics.reps, 8, 'When both sides changed reps, the server value stays');
assert.deepEqual([...context.handlers.mergeExerciseOrder(['bench', 'squat', 'curl'], ['squat', 'bench'])], ['squat', 'bench', 'curl']);
assert.equal(context.handlers.mergeMetricFields(
  { kind: 'strength', reps: 8, weightLb: 100 },
  { kind: 'strength', reps: 5, weightLb: 100 },
  { kind: 'strength', reps: 5, weightLb: 110 },
).weightLb, 110);
assert.ok(context.handlers.positionBetween('a', 'c') > 'a');

reset();
await call('invite', inviteArgs);
const onlyBench = tables.sessionExercises.find(row => row.sessionId === 'mine' && row.exerciseId === 'bench');
tables.sessionInvites = [];
await assert.rejects(
  context.handlers.reorderSessionExercisesForUser(ctx, 'me', 'mine', [onlyBench._id]),
  /exactly once/,
  'An unlinked reorder still has to name every exercise',
);

// Baseline-aware Android snapshots preserve sets recorded from the partner's phone.
reset();
await call('invite', inviteArgs);
const androidBase = [{ exerciseId: 'bench', sets: [{ clientSetId: 'server:mySet', setId: 'mySet', metrics: { kind: 'strength', reps: 5, weightLb: 100 } }] }];
await db.patch('mySet', { metrics: { kind: 'strength', reps: 5, weightLb: 120 } });
await db.insert('exerciseSets', { sessionId: 'mine', sessionExerciseId: 'myBench', clientSetId: 'partner-added', order: 2, metrics: { kind: 'strength', reps: 8, weightLb: 130 } });
const androidCommit = { sessionId: 'mine', complete: false, pruneMissingExercises: true, removedSessionExerciseIds: [],
  baseExercises: androidBase, exercises: [{ exerciseId: 'bench', sets: [{ clientSetId: 'server:mySet', setId: 'mySet', metrics: { kind: 'strength', reps: 6, weightLb: 100 } }] }] };
await call('commitWorkoutSnapshot', structuredClone(androidCommit));
assert.equal((await db.get('mySet')).metrics.reps, 6);
assert.equal((await db.get('mySet')).metrics.weightLb, 120);
assert.ok(tables.exerciseSets.some(set => set.clientSetId === 'partner-added'));
assert.ok(tables.sessionExercises.some(row => row.sessionId === 'mine' && row.exerciseId === 'squat'));
await call('commitWorkoutSnapshot', structuredClone(androidCommit));
assert.equal(tables.exerciseSets.filter(set => set.clientSetId === 'partner-added').length, 1);
const forgedSet = structuredClone(androidCommit);
forgedSet.exercises[0].sets[0].setId = 'theirSet';
await assert.rejects(call('commitWorkoutSnapshot', forgedSet), /Set not found/);
const forgedExercise = structuredClone(androidCommit);
forgedExercise.exercises[0].sessionExerciseId = 'theirSquat';
await assert.rejects(call('commitWorkoutSnapshot', forgedExercise), /Exercise does not match/);
userId = 'stranger';
await assert.rejects(call('commitWorkoutSnapshot', structuredClone(androidCommit)), /Session not found/);
userId = 'me';
androidCommit.exercises[0].sets = [];
await call('commitWorkoutSnapshot', structuredClone(androidCommit));
assert.equal(await db.get('mySet'), null);
assert.ok(tables.exerciseSets.some(set => set.clientSetId === 'partner-added'));

// Groups: a host plus up to three partners.
function resetGroup() {
  reset();
  const extra = ['f3', 'f4', 'f5'];
  tables.users.push(...extra.map(_id => ({ _id, name: `Friend ${_id}` })));
  const everyone = ['me', 'friend', ...extra];
  tables.userFriends = everyone.flatMap(a => everyone.filter(b => b !== a).map(b => ({ _id: `follow-${a}-${b}`, userId: a, friendUserId: b })));
  tables.gymSessions.push({ _id: 's3', userId: 'f3', status: 'active', startedAt: Date.now(), totalSets: 1 },
    { _id: 's5', userId: 'f5', status: 'active', startedAt: Date.now(), totalSets: 0 });
  tables.sessionExercises.push({ _id: 'f3Curl', sessionId: 's3', exerciseId: 'curl', order: 1 });
  tables.exerciseSets.push({ _id: 'f3Set', sessionId: 's3', sessionExerciseId: 'f3Curl', order: 1, metrics: { kind: 'strength', reps: 12, weightLb: 30 } });
}
const sessionOf = user => tables.gymSessions.find(row => row.userId === user && row.status === 'active')._id;
const groupSize = id => 2 + tables.sessionInviteMembers.filter(row => row.inviteId === id).length;
resetGroup();
const groupId = await call('invite', inviteArgs);
assert.equal(await call('invite', { sessionId: 'mine', friendUserId: 'f3' }), groupId, 'A third person joins the same shared workout');
assert.equal(await call('invite', { sessionId: 'mine', friendUserId: 'f3' }), groupId, 'Adding someone again is idempotent');
assert.equal(groupSize(groupId), 3);
for (const sessionId of ['mine', 'theirs', 's3']) {
  assert.deepEqual(tables.sessionExercises.filter(row => row.sessionId === sessionId).map(row => row.exerciseId).sort(), ['bench', 'curl', 'squat'], `Exercises are shared with ${sessionId}`);
}
assert.equal(tables.exerciseSets.filter(row => row.sessionId === 's3').length, 1, 'Joining never copies sets');
assert.deepEqual(exerciseOrder('s3'), exerciseOrder('mine'), 'The new person follows the shared order');
userId = 'friend';
assert.equal(await call('invite', { sessionId: 'theirs', friendUserId: 'f4' }), groupId, 'Any participant can add a fourth person');
const s4 = sessionOf('f4');
assert.equal(groupSize(groupId), 4);
assert.equal(tables.exerciseSets.filter(row => row.sessionId === s4).length, 0, 'An offline fourth person gets an empty linked workout');
userId = 'me';
await assert.rejects(call('invite', { sessionId: 'mine', friendUserId: 'f5' }), /full/, 'A fifth person is rejected');
assert.equal(groupSize(groupId), 4, 'A rejected join changes nothing');
assert.equal((await call('candidates')).length, 0, 'A full workout offers nobody to invite');
userId = 'f5';
await assert.rejects(call('invite', { sessionId: 's5', friendUserId: 'me' }), /full/, 'Joining a full workout is rejected');
userId = 'me';
state = await call('state', { sessionId: 'mine' });
assert.deepEqual([...state.partners.map(row => row.person.userId)], ['friend', 'f3', 'f4'], 'State lists every partner in join order');
assert.equal(state.partners.find(row => row.person.userId === 'f3').exercises.find(row => row.exerciseId === 'curl').sets[0].metrics.reps, 12, 'State includes every partner’s sets');
assert.equal(state.invitation.person.userId, 'friend', 'Two-person clients still see one partner');
assert.equal(state.friendExercises.length, 3);
assert.equal(state.canInvite, false);
assert.equal(state.isHost, true);
userId = 'f4';
state = await call('state');
assert.deepEqual([...state.partners.map(row => row.person.userId)], ['me', 'friend', 'f3']);
assert.equal(state.partners[0].isHost, true);
// Anyone can record anyone else's sets, never outside the group.
userId = 'me';
const f4Bench = tables.sessionExercises.find(row => row.sessionId === s4 && row.exerciseId === 'bench');
await call('savePartnerSets', { sessionId: 'mine', sessionExerciseId: f4Bench._id, sets: [{ clientSetId: 'for-f4', metrics: { kind: 'strength', reps: 5, weightLb: 95 } }], removedSetIds: [] });
assert.equal(tables.exerciseSets.find(row => row.clientSetId === 'for-f4').sessionId, s4, 'A set added on the fourth tab lands in their workout');
assert.equal(tables.gymSessions.find(row => row._id === s4).totalSets, 1);
userId = 'f3';
await call('savePartnerSets', { sessionId: 's3', sessionExerciseId: 'myBench', sets: [{ clientSetId: 'for-me', metrics: { kind: 'strength', reps: 3, weightLb: 105 } }], removedSetIds: [] });
assert.equal(tables.exerciseSets.find(row => row.clientSetId === 'for-me').sessionId, 'mine');
await assert.rejects(call('savePartnerSets', { sessionId: 's3', sessionExerciseId: 'f3Curl', sets: [], removedSetIds: [] }), /Partner exercise not found/, 'Your own exercise is not a partner exercise');
const outsider = await db.insert('sessionExercises', { sessionId: 's5', exerciseId: 'bench', order: 1 });
await assert.rejects(call('savePartnerSets', { sessionId: 's3', sessionExerciseId: outsider, sets: [], removedSetIds: [] }), /Partner exercise not found/, 'Someone outside the group cannot be recorded');
// New exercises reach every active participant.
tables.exercises.push({ _id: 'press', name: 'press', exerciseType: 'barbell', isArchived: false });
userId = 'f4';
await call('addExerciseToSession', { sessionId: s4, exerciseId: 'press' });
for (const sessionId of ['mine', 'theirs', 's3', s4]) assert.ok(tables.sessionExercises.some(row => row.sessionId === sessionId && row.exerciseId === 'press'), `press mirrors to ${sessionId}`);
userId = 'me';
const myPressRow = tables.sessionExercises.find(row => row.sessionId === 'mine' && row.exerciseId === 'press');
await call('removeExerciseFromSession', { sessionExerciseId: myPressRow._id });
assert.ok(!tables.sessionExercises.some(row => row.exerciseId === 'press'), 'An empty exercise disappears for everyone');
// History for any partner, by identity.
tables.gymSessions.push({ _id: 'history-f3', userId: 'f3', status: 'completed', startedAt: 1000 });
tables.sessionExercises.push({ _id: 'history-f3-bench', sessionId: 'history-f3', exerciseId: 'bench', order: 1 });
tables.exerciseSets.push({ _id: 'history-f3-set', sessionId: 'history-f3', sessionExerciseId: 'history-f3-bench', order: 1, metrics: { kind: 'strength', reps: 10, weightLb: 60 }, createdAt: 1000 });
assert.equal((await call('getExerciseProgress', { exerciseId: 'bench', linkedSessionId: 'mine', linkedUserId: 'f3', historyOffset: 0, historyLimit: 30 })).rep_history[0].session_id, 'history-f3', 'Previously works for a third partner');
assert.equal(await call('getExerciseProgress', { exerciseId: 'bench', linkedSessionId: 'mine', linkedUserId: 'f5', historyOffset: 0, historyLimit: 30 }), null, 'Someone outside the group exposes nothing');
// Leaving: a member, then the host. Everyone keeps their sets.
userId = 'f4';
await call('remove', { invitationId: groupId });
assert.equal(groupSize(groupId), 3, 'A member leaves without ending the others’ link');
userId = 'friend';
await assert.rejects(call('remove', { invitationId: groupId, userId: 'f3' }), /Only the person who started/);
userId = 'me';
await call('remove', { invitationId: groupId, userId: 'f3' });
assert.equal(groupSize(groupId), 2, 'The host can remove one partner');
await call('invite', { sessionId: 'mine', friendUserId: 'f3' });
await call('remove', { invitationId: groupId });
const promoted = tables.sessionInvites.find(row => row._id === groupId);
assert.equal(promoted.hostUserId, 'friend', 'When the host leaves, the next person becomes host');
assert.equal(promoted.friendUserId, 'f3');
assert.equal(groupSize(groupId), 2);
assert.equal((await call('state', { sessionId: 'mine' })).invitation, null, 'The person who left is no longer linked');
userId = 'friend';
assert.deepEqual([...(await call('state')).partners.map(row => row.person.userId)], ['f3']);
assert.ok(tables.exerciseSets.some(row => row.clientSetId === 'for-f4') && tables.exerciseSets.some(row => row.clientSetId === 'for-me'), 'Leaving never erases sets');
// Joining someone else's group needs a mutual follow with everyone in it.
resetGroup();
await call('invite', inviteArgs);
tables.userFriends = tables.userFriends.filter(row => !(row.userId === 'f5' && row.friendUserId === 'friend'));
userId = 'f5';
await assert.rejects(call('invite', { sessionId: 's5', friendUserId: 'me' }), /follow each other/, 'Joining needs everyone to follow each other');
tables.userFriends.push({ _id: 'follow-back', userId: 'f5', friendUserId: 'friend' });
const joined = await call('invite', { sessionId: 's5', friendUserId: 'me' });
assert.equal(joined, tables.sessionInvites[0]._id, 'Inviting someone already in a group joins it');
assert.ok(tables.sessionExercises.some(row => row.sessionId === 's5' && row.exerciseId === 'squat'));
// Unfollowing or blocking: the person who acts leaves; the rest stay linked.
userId = 'me';
await call('invite', { sessionId: 'mine', friendUserId: 'f3' });
userId = 'f3';
await call('blockUser', { userId: 'friend' });
assert.ok(!tables.sessionInviteMembers.some(row => row.userId === 'f3'), 'Blocking removes the blocker from the group');
assert.equal(groupSize(tables.sessionInvites[0]._id), 3);
// Finishing keeps the group until everyone is done; deletion removes one person.
const group = tables.sessionInvites[0];
for (const sessionId of ['mine', 'theirs']) {
  tables.gymSessions.find(row => row._id === sessionId).status = 'completed';
  await context.handlers.finishSessionInvites(ctx, sessionId);
  assert.equal(tables.sessionInvites.length, 1, 'The group lasts while someone is training');
}
await context.handlers.deleteUserSessionInvites(ctx, 'f5');
assert.equal(tables.sessionInvites.length, 0, 'Two finished people left after one deletes their account: the group is released');
assert.equal(tables.sessionInviteMembers.length, 0);
assert.ok(group);
resetGroup();
await call('invite', inviteArgs);
await call('invite', { sessionId: 'mine', friendUserId: 'f3' });
await context.handlers.deleteSessionInvites(ctx, 'theirs');
assert.equal(tables.sessionInvites[0].friendUserId, 'f3', 'A deleted workout leaves; the next person takes its slot');
assert.equal(tables.sessionInviteMembers.length, 0);

console.log('Session invite regression passed: linking, separate sets, partner editing and history, ownership, and block/unfollow/unlink revocation.');
