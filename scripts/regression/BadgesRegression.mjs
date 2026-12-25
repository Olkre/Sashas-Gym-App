import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

function loadModule(path) {
  let text = fs.readFileSync(path, 'utf8')
    .replace(/^import [\s\S]*?;\n/gm, '')
    .replace(/export const /g, 'const ')
    .replace(/export async function /g, 'async function ')
    .replace(/export function /g, 'function ');
  while (/export type /.test(text)) {
    text = text.replace(/export type [\s\S]*?\n\n/, '');
  }
  return text;
}

// thousandClub.ts declares `getMine` with query(); keep only its pure helpers.
const thousandClub = loadModule('convex/thousandClub.ts').replace(/\/\*\*\n \* Own-account 1000 club[\s\S]*$/, '');
let source = thousandClub + '\n' + loadModule(process.argv[2] ?? 'convex/badges.ts');

const context = {
  getAuthUserId: async () => null,
  query: (definition) => definition,
  mutation: (definition) => definition,
  v: new Proxy({}, { get: () => () => ({}) }),
  calculateWorkoutStreak: (days, startDay) => {
    const sorted = [...days].filter((day) => day >= startDay).sort((a, b) => b - a);
    if (sorted.length === 0) return 0;
    let streak = 1;
    for (let i = 1; i < sorted.length; i += 1) {
      const gap = sorted[i - 1] - sorted[i];
      if (gap - 1 > 1) break;
      streak += gap;
    }
    return streak;
  },
};
vm.createContext(context);
vm.runInContext(
  stripTypeScriptTypes(source, { mode: 'strip' }) +
    '\nglobalThis.api = { BADGE_CATALOG, progressToward, newlyEarnedBadgeIds, calendarWeekKey, buildActivityStatsFromSessions, classifyMilestoneLift, plateLabel, bigThreeTotalLb };',
  context,
);

const {
  BADGE_CATALOG,
  progressToward,
  newlyEarnedBadgeIds,
  calendarWeekKey,
  buildActivityStatsFromSessions,
  classifyMilestoneLift,
  plateLabel,
  bigThreeTotalLb,
} = context.api;

assert.ok(BADGE_CATALOG.length >= 10);
assert.equal(new Set(BADGE_CATALOG.map((badge) => badge.id)).size, BADGE_CATALOG.length);

const empty = {
  completedSessions: 0,
  currentStreakDays: 0,
  totalSets: 0,
  totalVolumeLb: 0,
  distinctExercises: 0,
  sessionsInCalendarWeek: 0,
  liftMaxLb: { bench: 0, squat: 0, deadlift: 0, overhead_press: 0 },
};
assert.equal(JSON.stringify(newlyEarnedBadgeIds(empty, new Set())), '[]');

const firstWorkout = {
  ...empty,
  completedSessions: 1,
  totalSets: 5,
  distinctExercises: 2,
};
assert.equal(JSON.stringify(newlyEarnedBadgeIds(firstWorkout, new Set())), '["first_workout"]');
assert.equal(JSON.stringify(newlyEarnedBadgeIds(firstWorkout, new Set(['first_workout']))), '[]');

const progressive = {
  completedSessions: 10,
  currentStreakDays: 7,
  totalSets: 120,
  totalVolumeLb: 12_500,
  distinctExercises: 12,
  sessionsInCalendarWeek: 4,
  liftMaxLb: { bench: 0, squat: 0, deadlift: 0, overhead_press: 0 },
};
const earned = newlyEarnedBadgeIds(progressive, new Set());
assert.ok(earned.includes('first_workout'));
assert.ok(earned.includes('workouts_10'));
assert.ok(earned.includes('streak_3'));
assert.ok(earned.includes('streak_7'));
assert.ok(earned.includes('sets_100'));
assert.ok(earned.includes('volume_10k'));
assert.ok(earned.includes('variety_10'));
assert.ok(earned.includes('week_warrior'));
assert.ok(!earned.includes('workouts_50'));
assert.ok(!earned.includes('volume_100k'));

const progress = progressToward({ kind: 'completed_sessions', count: 50 }, progressive);
assert.equal(progress.current, 10);
assert.equal(progress.target, 50);
assert.equal(progress.met, false);

assert.equal(calendarWeekKey({ year: 2026, month: 11, day: 19 }), '2026-11-16'); // Thursday -> Monday
assert.equal(calendarWeekKey({ year: 2026, month: 11, day: 16 }), '2026-11-16');
assert.equal(calendarWeekKey({ year: 2026, month: 11, day: 15 }), '2026-11-09'); // Sunday -> prior Monday

const monday = Date.UTC(2026, 10, 16, 15, 0, 0);
const tuesday = Date.UTC(2026, 10, 17, 15, 0, 0);
const stats = buildActivityStatsFromSessions({
  sessions: [
    { _id: 's1', startedAt: monday, totalSets: 8, totalVolumeLb: 2_000 },
    { _id: 's2', startedAt: tuesday, totalSets: 10, totalVolumeLb: 3_000 },
  ],
  sessionExerciseIds: new Map([
    ['s1', ['ex1', 'ex2']],
    ['s2', ['ex2', 'ex3']],
  ]),
  setRows: [],
  timeZone: 'UTC',
  now: Date.UTC(2026, 10, 19, 12, 0, 0),
});
assert.equal(stats.completedSessions, 2);
assert.equal(stats.totalSets, 18);
assert.equal(stats.totalVolumeLb, 5_000);
assert.equal(stats.distinctExercises, 3);
assert.equal(stats.sessionsInCalendarWeek, 2);
assert.ok(stats.currentStreakDays >= 2);

// Plate milestones
assert.equal(plateLabel(135), '1 plate');
assert.equal(plateLabel(225), '2 plates');
assert.equal(plateLabel(315), '3 plates');
assert.equal(plateLabel(95), 'bar + 25s');
assert.equal(plateLabel(185), '1 plate + 25s');
for (const id of ['bench_135', 'bench_225', 'bench_315', 'squat_405', 'squat_495', 'deadlift_585', 'overhead_press_135', 'thousand_club']) {
  assert.ok(BADGE_CATALOG.some((badge) => badge.id === id), `missing ${id}`);
}

assert.equal(classifyMilestoneLift('Bench Press', 'barbell'), 'bench');
assert.equal(classifyMilestoneLift('Dumbbell Bench Press', 'dumbbell'), null);
assert.equal(classifyMilestoneLift('Incline Bench Press', 'barbell'), null);
assert.equal(classifyMilestoneLift('Back Squat', 'barbell'), 'squat');
assert.equal(classifyMilestoneLift('Hack Squat', 'machine'), null);
assert.equal(classifyMilestoneLift('Deadlift', 'barbell'), 'deadlift');
assert.equal(classifyMilestoneLift('Dumbbell Deadlift', 'dumbbell'), null);
assert.equal(classifyMilestoneLift('Romanian Deadlift', 'barbell'), null);
assert.equal(classifyMilestoneLift('Overhead Press', 'barbell'), 'overhead_press');
assert.equal(classifyMilestoneLift('Military Press', 'barbell'), 'overhead_press');
assert.equal(classifyMilestoneLift('Seated Barbell Shoulder Press', 'barbell'), 'overhead_press');
assert.equal(classifyMilestoneLift('Dumbbell Shoulder Press', 'dumbbell'), null);
assert.equal(classifyMilestoneLift('Overhead Tricep Extension', 'cable'), null);
assert.equal(classifyMilestoneLift('Overhead Squat', 'barbell'), null);
assert.equal(classifyMilestoneLift('Leg Press', 'machine'), null);

const liftStats = buildActivityStatsFromSessions({
  sessions: [{ _id: 's1', startedAt: monday, totalSets: 4, totalVolumeLb: 1_000 }],
  sessionExerciseIds: new Map([['s1', ['bench', 'squat', 'dl']]]),
  setRows: [],
  liftSets: [
    { lift: 'bench', metrics: { kind: 'strength', reps: 3, weightLb: 225 } },
    { lift: 'bench', metrics: { kind: 'strength', reps: 0, weightLb: 315 } }, // missed rep doesn't count
    { lift: 'squat', metrics: { kind: 'strength', reps: 1, weightLb: 335 } },
    { lift: 'deadlift', metrics: { kind: 'strength', reps: 1, weightLb: 455 } },
    { lift: 'overhead_press', metrics: { kind: 'cardio', minutes: 5 } },
  ],
  timeZone: 'UTC',
  now: Date.UTC(2026, 10, 19, 12, 0, 0),
});
assert.equal(liftStats.liftMaxLb.bench, 225);
assert.equal(liftStats.liftMaxLb.squat, 335);
assert.equal(liftStats.liftMaxLb.deadlift, 455);
assert.equal(liftStats.liftMaxLb.overhead_press, 0);
assert.equal(bigThreeTotalLb(liftStats), 1015);
const liftEarned = newlyEarnedBadgeIds(liftStats, new Set());
for (const id of ['bench_135', 'bench_185', 'bench_225', 'squat_315', 'deadlift_405', 'thousand_club']) {
  assert.ok(liftEarned.includes(id), `expected ${id}`);
}
for (const id of ['bench_275', 'bench_315', 'squat_405', 'deadlift_495', 'overhead_press_95', 'total_1200']) {
  assert.ok(!liftEarned.includes(id), `unexpected ${id}`);
}
assert.equal(bigThreeTotalLb({ ...liftStats, liftMaxLb: { ...liftStats.liftMaxLb, squat: 0 } }), 0);

console.log('BadgesRegression: ok');
