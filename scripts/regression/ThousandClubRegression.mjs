import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

// Execute the query and pure helpers against an indexed in-memory database.
let source = fs.readFileSync(process.argv[2] ?? 'convex/thousandClub.ts', 'utf8')
  .replace(/^import .*;\n/gm, '')
  .replace(/export const /g, 'const ')
  .replace(/export async function /g, 'async function ')
  .replace(/export function /g, 'function ');
// stripTypeScriptTypes does not accept leftover multi-line `export type` aliases.
while (/export type /.test(source)) {
  source = source.replace(/export type [\s\S]*?\n\n/, '');
}

const photoLookups = [];
const context = {
  getAuthUserId: async () => 'me',
  query: (definition) => definition,
  internalMutation: (definition) => definition,
  mutation: (definition) => definition,
  canViewProfileTraining: async (_ctx, viewer, owner) => owner !== "private" || owner === viewer,
  // Photos come from the same summary as the community leaderboard; only
  // users who make the board should be looked up.
  resolveUserSummary: async (_ctx, userId) => {
    photoLookups.push(userId);
    return { userImageUrl: userId === 'public' ? 'https://example.test/public.jpg' : null };
  },
  v: new Proxy({}, { get: () => () => ({}) }),
};
vm.createContext(context);
vm.runInContext(
  stripTypeScriptTypes(source, { mode: 'strip' }) +
    '\nglobalThis.api = { classifyThousandClubLift, liftMatchScore, estimatedOneRepMaxLb, pickBestEstimateSet, pickRecordedSet, buildLiftStats, getMine, refreshRanking, refreshMine, leaderboard };',
  context,
);

const {
  classifyThousandClubLift,
  liftMatchScore,
  estimatedOneRepMaxLb,
  pickBestEstimateSet,
  pickRecordedSet,
  buildLiftStats,
  getMine,
  refreshRanking,
  refreshMine,
  leaderboard,
} = context.api;

assert.equal(classifyThousandClubLift('Barbell Back Squat', 'barbell'), 'squat');
assert.equal(classifyThousandClubLift('Barbell Squat', 'barbell'), 'squat');
assert.equal(classifyThousandClubLift('Barbell Bench Press', 'barbell'), 'bench');
assert.equal(classifyThousandClubLift('Barbell Deadlift', 'barbell'), 'deadlift');
assert.equal(classifyThousandClubLift('Incline Bench Press', 'barbell'), null);
assert.equal(classifyThousandClubLift('Romanian Deadlift', 'barbell'), null);
assert.equal(classifyThousandClubLift('Front Squat', 'barbell'), null);
assert.equal(classifyThousandClubLift('Hack Squat', 'barbell'), null);
assert.equal(classifyThousandClubLift('Heck Squat', 'barbell'), null); // typo for hack
assert.equal(classifyThousandClubLift('Dumbbell Bench Press', 'dumbbell'), null);
assert.ok(liftMatchScore('Barbell Bench Press', 'barbell') > liftMatchScore('Bench Press Variation', 'barbell'));
assert.ok(liftMatchScore('Barbell Squat', 'barbell') > liftMatchScore('Heck Squat', 'barbell'));

assert.equal(estimatedOneRepMaxLb(200, 1), 200);
assert.ok(Math.abs(estimatedOneRepMaxLb(150, 10) - 200) < 0.001);

// Screenshot case: volume-set (weight×reps) undercut recorded; chart 1RM does not.
const squat = pickBestEstimateSet([
  { weightLb: 305, reps: 8 },
  { weightLb: 245, reps: 12 }, // higher volume, lower Epley — must lose
]);
assert.equal(squat.weightLb, 305);
assert.equal(squat.reps, 8);
assert.ok(estimatedOneRepMaxLb(305, 8) > estimatedOneRepMaxLb(245, 12));

const best = pickBestEstimateSet([
  { weightLb: 185, reps: 8 },
  { weightLb: 280, reps: 1 },
  { weightLb: 170, reps: 15 },
]);
assert.equal(best.weightLb, 280);
assert.equal(best.reps, 1);

const recorded = pickRecordedSet([
  { weightLb: 225, reps: 5 },
  { weightLb: 275, reps: 1 },
]);
assert.equal(recorded.weightLb, 275);

// A heavier multi-rep set must beat an older, lighter single.
const heavierDouble = pickRecordedSet([
  { weightLb: 330, reps: 1, date: 1 },
  { weightLb: 325, reps: 1, date: 2 },
  { weightLb: 345, reps: 2, date: 3 },
]);
assert.equal(heavierDouble.weightLb, 345);
assert.equal(heavierDouble.reps, 2);

const stats = buildLiftStats('bench', 'bench-id', 'Barbell Bench Press', [
  { weightLb: 185, reps: 8 },
  { weightLb: 225, reps: 1 },
]);
assert.equal(stats.recordedLb, 225);
assert.equal(stats.estimatedLb, Math.round(estimatedOneRepMaxLb(185, 8) * 10) / 10);
assert.ok(stats.estimatedLb >= stats.recordedLb);

const weakVolume = buildLiftStats('deadlift', 'dead-id', 'Barbell Deadlift', [
  { weightLb: 330, reps: 1 },
  { weightLb: 255, reps: 6 },
]);
assert.equal(weakVolume.recordedLb, 330);
assert.equal(weakVolume.estimatedLb, 330);
assert.equal(weakVolume.volumeWeightLb, 330);
assert.equal(weakVolume.volumeReps, 1);

const squatStats = buildLiftStats('squat', 'squat-id', 'Barbell Back Squat', [
  { weightLb: 305, reps: 8 },
  { weightLb: 245, reps: 12 },
]);
assert.equal(squatStats.recordedLb, 305);
assert.equal(squatStats.estimatedLb, Math.round(estimatedOneRepMaxLb(305, 8) * 10) / 10);
assert.ok(squatStats.estimatedLb > 343);

const tables = {
  gymSessions: [
    { _id: 's1', userId: 'me', status: 'completed', startedAt: 2000 },
    { _id: 's0', userId: 'me', status: 'completed', startedAt: 1000 },
    // Unfinished workout: a better squat single must raise the club total before finish.
    { _id: 'active', userId: 'me', status: 'active', startedAt: 3000 },
    { _id: 'other', userId: 'them', status: 'completed', startedAt: 3000 },
  ],
  sessionExercises: [
    { _id: 'se-squat', sessionId: 's1', exerciseId: 'squat' },
    // Production bug: "Heck Squat" (hack typo) logged 8×305 and was treated as the big-three squat.
    { _id: 'se-heck', sessionId: 's1', exerciseId: 'heck' },
    { _id: 'se-bench', sessionId: 's1', exerciseId: 'bench' },
    { _id: 'se-dead', sessionId: 's0', exerciseId: 'dead' },
    { _id: 'se-active-squat', sessionId: 'active', exerciseId: 'squat' },
    { _id: 'se-other', sessionId: 'other', exerciseId: 'bench' },
  ],
  exerciseSets: [
    { _id: 'set1', sessionExerciseId: 'se-squat', order: 0, metrics: { kind: 'strength', reps: 1, weightLb: 315 } },
    { _id: 'set1b', sessionExerciseId: 'se-squat', order: 1, metrics: { kind: 'strength', reps: 4, weightLb: 265 } },
    { _id: 'set-heck', sessionExerciseId: 'se-heck', order: 0, metrics: { kind: 'strength', reps: 8, weightLb: 305 } },
    { _id: 'set2', sessionExerciseId: 'se-bench', order: 0, metrics: { kind: 'strength', reps: 1, weightLb: 225 } },
    { _id: 'set3', sessionExerciseId: 'se-bench', order: 1, metrics: { kind: 'strength', reps: 8, weightLb: 185 } },
    { _id: 'set4', sessionExerciseId: 'se-dead', order: 0, metrics: { kind: 'strength', reps: 3, weightLb: 365 } },
    { _id: 'set-active-squat', sessionExerciseId: 'se-active-squat', order: 0, metrics: { kind: 'strength', reps: 1, weightLb: 335 } },
    { _id: 'set5', sessionExerciseId: 'se-other', order: 0, metrics: { kind: 'strength', reps: 1, weightLb: 999 } },
  ],
  exercises: [
    { _id: 'squat', name: 'Barbell Squat', exerciseType: 'barbell', isArchived: false },
    { _id: 'heck', name: 'Heck Squat', exerciseType: 'barbell', isArchived: false },
    { _id: 'bench', name: 'Barbell Bench Press', exerciseType: 'barbell', isArchived: false },
    { _id: 'dead', name: 'Barbell Deadlift', exerciseType: 'barbell', isArchived: false },
  ],
};

const db = {
  get: async (id) => tables.exercises.find((row) => row._id === id) ?? null,
  query: (table) => {
    let filters = [];
    let descending = false;
    let limit = null;
    const result = {
      withIndex: (_name, configure) => {
        const index = {
          eq: (field, value) => {
            filters.push([field, value]);
            return index;
          },
        };
        configure?.(index);
        return result;
      },
      order: (direction) => {
        descending = direction === 'desc';
        return result;
      },
      take: async (count) => {
        limit = count;
        return result.collect();
      },
      first: async () => {
        const rows = await result.collect();
        return rows[0] ?? null;
      },
      collect: async () => {
        let rows = tables[table].filter((row) => filters.every(([field, value]) => row[field] === value));
        if (table === 'gymSessions' && descending) {
          rows = rows.slice().sort((a, b) => b.startedAt - a.startedAt);
        }
        if (limit != null) rows = rows.slice(0, limit);
        return rows;
      },
    };
    return result;
  },
};

const mine = await getMine.handler({ db }, {});
assert.equal(mine.goalLb, 1000);
assert.equal(mine.lifts.length, 3);
const squatLift = mine.lifts.find((lift) => lift.lift === 'squat');
assert.equal(squatLift.exerciseName, 'Barbell Squat');
assert.equal(squatLift.recordedLb, 335);
assert.equal(squatLift.volumeWeightLb, 335);
assert.equal(squatLift.volumeReps, 1);
assert.equal(squatLift.estimatedLb, 335);
assert.notEqual(squatLift.exerciseName, 'Heck Squat');
assert.equal(mine.lifts.find((lift) => lift.lift === 'bench').recordedLb, 225);
assert.ok(mine.lifts.find((lift) => lift.lift === 'bench').estimatedLb > 225);
assert.equal(mine.lifts.find((lift) => lift.lift === 'deadlift').recordedLb, 365);
assert.ok(mine.recordedTotalLb > 800);
assert.ok(mine.estimatedTotalLb >= mine.recordedTotalLb);

context.getAuthUserId = async () => null;
const guest = await getMine.handler({ db }, {});
assert.equal(guest.recordedTotalLb, null);
assert.equal(guest.lifts.every((lift) => lift.recordedLb == null), true);

console.log('Thousand club regression passed: classification, volume-set estimates, active session sets, recorded totals, ownership.');

// Refresh stores both modes, including when replacing a legacy cache row.
let refreshed;
const refreshDb = {
  ...db,
  get: async id => id === 'me' ? { _id: id } : db.get(id),
  query: table => table === 'thousandClubRankings'
    ? { withIndex: () => ({ take: async () => [{ _id: 'cached' }] }) }
    : db.query(table),
  patch: async (_id, value) => { refreshed = value; },
  delete: async () => {},
};
await refreshRanking.handler({ db: refreshDb }, { userId: 'me' });
assert.equal(refreshed.recordedLifts.squat, squatLift.recordedLb);
assert.equal(refreshed.recordedLifts.bench, mine.lifts[1].recordedLb);
assert.equal(refreshed.recordedLifts.deadlift, mine.lifts[2].recordedLb);
assert.equal(refreshed.estimatedLifts.bench, mine.lifts[1].estimatedLb);

// Pull-to-refresh recalculates only the signed-in user's row; guests write nothing.
refreshed = undefined;
await refreshMine.handler({ db: refreshDb }, {});
assert.equal(refreshed, undefined, 'signed-out refresh must not write');
context.getAuthUserId = async () => 'me';
await refreshMine.handler({ db: refreshDb }, {});
assert.equal(refreshed.userId, 'me');
assert.equal(refreshed.recordedLifts.deadlift, mine.lifts[2].recordedLb);

context.getAuthUserId = async () => 'me';
// Rankings must filter private profiles and blocks in both directions before display.
const rankRows = [
  { userId: 'private', recordedLb: 1500, estimatedLb: 1600 },
  { userId: 'blocked', recordedLb: 1400, estimatedLb: 1500 },
  { userId: 'blocker', recordedLb: 1300, estimatedLb: 1400 },
  { userId: 'me', recordedLb: 1000, estimatedLb: 1100,
    recordedLifts: { squat: 350, bench: 250, deadlift: 400 },
    estimatedLifts: { squat: 380, bench: 270, deadlift: 450 } },
  { userId: 'public', recordedLb: 900, estimatedLb: 1200 },
];
const blocks = [{ userId: 'me', blockedUserId: 'blocked' }, { userId: 'blocker', blockedUserId: 'me' }];
const rankDb = {
  get: async id => ({ _id: id, name: id }),
  normalizeId: (_table, id) => id,
  query: table => {
    let filters = []; let indexName;
    const q = {
      withIndex: (name, configure) => { indexName = name; const index = { eq: (field, value) => { filters.push([field, value]); return index; }, gt: () => index, lte: () => index }; configure?.(index); return q; },
      order: () => q,
      take: async count => [...rankRows].sort((a, b) => b[indexName === 'by_estimated' ? 'estimatedLb' : 'recordedLb'] - a[indexName === 'by_estimated' ? 'estimatedLb' : 'recordedLb']).slice(0, count),
      first: async () => table === 'userBlocks' ? blocks.find(row => filters.every(([field, value]) => row[field] === value)) ?? null : null,
    };
    return q;
  },
};
const normalRanking = await leaderboard.handler({ db: rankDb }, { estimated: false });
assert.deepEqual(Array.from(normalRanking, row => row.userId), ['me', 'public']);
assert.equal(normalRanking[0].squatLb, 350);
assert.equal(normalRanking[0].benchLb, 250);
assert.equal(normalRanking[0].deadliftLb, 400);
assert.equal(normalRanking[1].squatLb, undefined); // Old cache rows remain usable.
assert.equal(normalRanking[1].imageUrl, 'https://example.test/public.jpg');
assert.equal(normalRanking[0].imageUrl, null); // No photo: the apps show initials.
assert.ok(photoLookups.every(id => id === 'me' || id === 'public'), 'no photo lookups for private or blocked users');
const estimatedRanking = await leaderboard.handler({ db: rankDb }, { estimated: true });
assert.deepEqual(Array.from(estimatedRanking, row => row.userId), ['public', 'me']);
assert.equal(estimatedRanking[1].isSelf, true);
assert.equal(estimatedRanking[1].squatLb, 380);
assert.equal(estimatedRanking[1].benchLb, 270);
assert.equal(estimatedRanking[1].deadliftLb, 450);
console.log('1000 club leaderboard privacy, ranking and photos passed.');
