// Next-exercise suggestions: the ranking rules in convex/nextExerciseRanking.ts,
// and the privacy boundaries of sessionCoach:nextExercise.
// Run from the repository root: node scripts/regression/NextExerciseRankingRegression.mjs
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { rankNextExercises, usualSets } from '../../convex/nextExerciseRanking.ts';

const DAY = 24 * 60 * 60 * 1000;
// A Wednesday, 12:00 UTC.
const now = Date.UTC(2026, 10, 18, 12);
const daysAgo = (days) => now - days * DAY;

const muscles = new Map([
  ['chest', { name: 'Chest', categoryId: 'push' }],
  ['triceps', { name: 'Triceps', categoryId: 'arms' }],
  ['rearDelts', { name: 'Rear delts', categoryId: 'shoulders' }],
  ['sideDelts', { name: 'Side delts', categoryId: 'shoulders' }],
  ['quads', { name: 'Quads', categoryId: 'legs' }],
]);
const activations = new Map([
  ['bench', [{ muscleId: 'chest', percent: 100 }, { muscleId: 'triceps', percent: 40 }]],
  ['overhead', [{ muscleId: 'triceps', percent: 100 }]],
  ['pushdown', [{ muscleId: 'triceps', percent: 90 }]],
  ['facePull', [{ muscleId: 'rearDelts', percent: 100 }]],
  ['lateral', [{ muscleId: 'sideDelts', percent: 100 }]],
  ['squat', [{ muscleId: 'quads', percent: 100 }]],
  ['fly', [{ muscleId: 'chest', percent: 100 }]],
  ['dips', [{ muscleId: 'chest', percent: 70 }, { muscleId: 'triceps', percent: 60 }]],
  ['legPress', [{ muscleId: 'quads', percent: 100 }]],
]);
const workout = (days, ...ids) => ({ startedAt: daysAgo(days), exercises: ids.map((exerciseId) => ({ exerciseId, sets: 3 })) });

function rank(overrides = {}) {
  return rankNextExercises({
    now,
    history: [],
    workoutExerciseIds: [],
    workoutSets: new Map(),
    afterExerciseId: null,
    excluded: new Set(),
    usable: new Set(activations.keys()),
    activations,
    muscles,
    popularity: new Map(),
    friends: [],
    hasActiveSession: false,
    utcOffsetMinutes: 0,
    limit: 4,
    ...overrides,
  });
}
const ids = (result) => result.picks.map((pick) => pick.exerciseId);
const sources = (result) => result.picks.map((pick) => pick.source);

// Habit: overhead extensions followed bench four times, so it leads after bench.
const pushDays = [workout(3, 'bench', 'overhead', 'pushdown'), workout(10, 'bench', 'overhead', 'pushdown'),
  workout(17, 'bench', 'overhead', 'pushdown'), workout(24, 'bench', 'overhead')];
{
  const result = rank({ history: pushDays, workoutExerciseIds: ['bench'], workoutSets: new Map([['bench', 3]]) });
  assert.deepEqual(result.picks[0], { source: 'habit', exerciseId: 'overhead', afterExerciseId: 'bench', times: 4, weekday: false });
  assert.equal(result.anchorExerciseId, 'bench');
}

// Chain: with the usual follower already in the workout, suggest what follows it.
{
  const result = rank({ history: pushDays, workoutExerciseIds: ['overhead', 'bench'], workoutSets: new Map() });
  assert.deepEqual(result.picks[0], { source: 'habit', exerciseId: 'pushdown', afterExerciseId: 'overhead', times: 3, weekday: false });
}

// Two repeats are not a habit yet.
{
  const result = rank({ history: pushDays.slice(0, 2), workoutExerciseIds: ['bench'] });
  assert.ok(!sources(result).includes('habit'));
}

// A follower seen often but in under 40% of the workouts with the anchor is not a habit.
{
  const history = [3, 5, 8, 10, 12].map((days) => workout(days, 'bench', 'fly'))
    .concat([14, 16, 18].map((days) => workout(days, 'bench', 'dips')));
  const result = rank({ history, workoutExerciseIds: ['bench'] });
  assert.equal(result.picks.find((pick) => pick.source === 'habit')?.exerciseId, 'fly');
  const rare = [3, 5, 8, 10, 12, 13, 14, 15, 16].map((days) => workout(days, 'bench', 'fly'))
    .concat([20, 21, 22].map((days) => workout(days, 'bench', 'dips')));
  const dipsExcluded = rank({ history: rare, workoutExerciseIds: ['bench'], excluded: new Set(['fly']) });
  assert.ok(!sources(dipsExcluded).includes('habit'), 'dips follow bench too rarely to replace a dismissed habit');
}

// Gap: the muscle furthest behind that has recovered; a muscle trained hard yesterday rests.
{
  const history = [workout(20, 'facePull'), workout(21, 'lateral'), { startedAt: daysAgo(1), exercises: [{ exerciseId: 'squat', sets: 6 }] }];
  const result = rank({ history, hasActiveSession: true });
  assert.deepEqual(result.picks[0], { source: 'gap', exerciseId: 'facePull', muscleId: 'rearDelts', weekSets: 0, targetSets: 10 });
  // A second exercise in the same area can fill a later starter slot.
  assert.ok(ids(result).includes('lateral'));
  assert.ok(!ids(result).includes('squat'), 'quads were trained 24 hours ago');
  assert.ok(!ids(rank({ history, hasActiveSession: true,
    friends: [{ exerciseId: 'legPress', personName: 'Maks', performedAt: now }] })).includes('legPress'), 'resting muscles are not suggested from others either');
}

// Home fills its six-card row with personal alternatives after diverse gap picks.
{
  const history = [workout(20, 'facePull'), workout(21, 'lateral'), workout(22, 'squat'),
    workout(23, 'legPress'), workout(30, 'bench'), workout(31, 'fly')];
  const home = rank({ history, limit: 6 });
  assert.equal(home.picks.length, 6, 'Home must not stop at two gap picks');
  assert.deepEqual(new Set(ids(home)), new Set(['facePull', 'lateral', 'squat', 'legPress', 'bench', 'fly']));
  assert.ok(home.picks.every(pick => pick.source === 'gap'), 'additional cards still come from personal training history');
  assert.ok(!ids(rank({ history, limit: 6, excluded: new Set(['fly']) })).includes('fly'));
  assert.deepEqual(ids(rank({ history, limit: 6, hasActiveSession: true })), ids(home),
    'an empty active workout has the same personal starters as Home');
  assert.ok(rank({ history, limit: 6, hasActiveSession: true, workoutExerciseIds: ['overhead'] }).picks.filter(pick => pick.source === 'gap').length <= 2,
    'after an exercise is added the gap limit remains two');
}

// Same day: after benching earlier today, neither bench nor another chest exercise is suggested,
// even as the usual opener and with too few sets for the resting rule.
{
  const history = [...pushDays.map((day) => ({ ...day, startedAt: day.startedAt - DAY })),
    { startedAt: now - 3 * 60 * 60 * 1000, exercises: [{ exerciseId: 'bench', sets: 2 }] }];
  const result = rank({ history, hasActiveSession: true, friends: [{ exerciseId: 'fly', personName: 'Maks', performedAt: now }] });
  assert.ok(!ids(result).includes('bench'), 'bench was done earlier today');
  assert.ok(!ids(result).includes('fly'), 'chest was the main muscle of an exercise done earlier today');
  assert.ok(ids(rank({ history: pushDays.map((day) => ({ ...day, startedAt: day.startedAt - DAY })) })).includes('bench'),
    'without the earlier workout, bench is still the usual opener');
}

{
  const result = rank({ history: pushDays, hasActiveSession: true, workoutExerciseIds: ['bench'],
    friends: [{ exerciseId: 'dips', personName: 'Maks', performedAt: now }] });
  assert.equal(result.picks[0].source, 'habit', 'personal history stays ahead of live social training');
  assert.equal(result.picks.at(-1).source, 'others');
}

// Gap: a muscle at its weekly target is not a gap.
{
  const history = [workout(30, 'facePull'), { startedAt: daysAgo(4), exercises: [{ exerciseId: 'facePull', sets: 10 }] }];
  assert.ok(!sources(rank({ history })).includes('gap'));
}

// Gap: the same body area as today's training outranks an equally short one elsewhere.
{
  const history = [workout(20, 'lateral'), workout(20, 'squat'), workout(30, 'facePull')];
  const result = rank({ history, workoutExerciseIds: ['facePull'], workoutSets: new Map([['facePull', 3]]), afterExerciseId: 'facePull' });
  assert.equal(result.picks.find((pick) => pick.source === 'gap')?.exerciseId, 'lateral');
}

// Never suggested: in the workout, dismissed, or archived.
{
  const result = rank({ history: pushDays, workoutExerciseIds: ['bench', 'pushdown'], afterExerciseId: 'bench',
    excluded: new Set(['overhead']), usable: new Set(['bench', 'pushdown', 'overhead']) });
  assert.deepEqual(ids(result), []);
}

// Others: only live training, at most one card; never fill with global popularity.
{
  const result = rank({
    history: [workout(5, 'bench')],
    workoutExerciseIds: ['bench'],
    hasActiveSession: true,
    friends: [{ exerciseId: 'dips', personName: 'Maks', performedAt: daysAgo(1) }, { exerciseId: 'bench', personName: 'Maks', performedAt: daysAgo(1) }],
    popularity: new Map([['fly', 12], ['squat', 40], ['dips', 3]]),
  });
  assert.deepEqual(result.picks, [
    { source: 'others', exerciseId: 'dips', personName: 'Maks', performedAt: daysAgo(1), athletes: 0 },
  ], 'personal suggestions stay ahead of a single live social suggestion');
}

// Home has no social suggestions, even when friends or globally popular lifts exist.
{
  const result = rank({ popularity: new Map([['squat', 40], ['bench', 30], ['fly', 12]]),
    friends: [{ exerciseId: 'dips', personName: 'Maks', performedAt: now }], limit: 6 });
  assert.deepEqual(ids(result), []);
  assert.equal(result.usualExerciseCount, null);
  assert.equal(result.anchorUsualSets, 3);
}

{
  const result = rank({ hasActiveSession: true,
    friends: [{ exerciseId: 'dips', personName: 'Maks', performedAt: now }, { exerciseId: 'fly', personName: 'Anna', performedAt: now }],
    popularity: new Map([['squat', 40]]), limit: 6 });
  assert.equal(result.picks.length, 1, 'at most one live social card');
  assert.equal(result.picks[0].source, 'others');
  assert.deepEqual(rank({ hasActiveSession: true, popularity: new Map([['squat', 40]]) }).picks, [],
    'an active personal workout without active friends gets no popularity fallback');
}

// Opener: the usual first exercise on this weekday beats the overall favourite.
{
  const history = [workout(7, 'squat', 'legPress'), workout(14, 'squat'), workout(2, 'bench'), workout(4, 'bench'), workout(9, 'bench'), workout(11, 'bench')];
  const weekday = rank({ history });
  assert.deepEqual(weekday.picks[0], { source: 'habit', exerciseId: 'squat', afterExerciseId: null, times: 2, weekday: true });
  const anyDay = rank({ history, utcOffsetMinutes: null });
  assert.deepEqual(anyDay.picks[0], { source: 'habit', exerciseId: 'bench', afterExerciseId: null, times: 4, weekday: false });
}

// Usual sets: the median of the last five times; usual length: the median exercise count.
{
  const history = [1, 2, 3, 4, 5, 6].map((days, index) => ({ startedAt: daysAgo(days), exercises: [{ exerciseId: 'bench', sets: [4, 4, 5, 3, 4, 9][index] }] }));
  assert.equal(usualSets(history, 'bench'), 4);
  assert.equal(usualSets(history, 'squat'), 3);
  assert.equal(rank({ history: pushDays }).usualExerciseCount, 3);
}

// Privacy boundaries of the query itself.
const source = fs.readFileSync('convex/sessionCoach.ts', 'utf8');
const followed = source.slice(source.indexOf('async function followedExercises'), source.indexOf('export const nextExercise'));
assert.match(followed, /visibleTrainingUserIds\(ctx, userId, candidates\)/, 'private training stays hidden');
assert.match(followed, /withIndex\("by_user"[\s\S]*withIndex\("by_blocked"/, 'blocks hide people in both directions');
assert.doesNotMatch(followed, /\.email/, 'an email address is never returned as a name');
const handler = source.slice(source.indexOf('export const nextExercise'));
assert.match(handler, /found\.userId === userId/, 'only the caller\'s own workout is read');
assert.match(handler, /getGuestAwareUserId\(ctx\)/);
assert.match(followed, /eq\("status", "active"\)/, 'only active followed workouts contribute');
assert.match(handler, /current \? await followedExercises/, 'no social reads without a verified personal workout');

console.log('NextExerciseRankingRegression passed');
