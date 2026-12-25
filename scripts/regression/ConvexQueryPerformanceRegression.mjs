import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';
import { calculateWorkoutStreak } from '../../convex/streak.ts';

// Run the real handlers; count documents returned by indexes and joins.
const now = Date.parse('2026-03-09T16:00:00Z');
const day = 86400000;
class FixedDate extends Date { static now() { return now; } }
function load(path, exports) {
  const context = {
    Date: FixedDate,
    paginationOptsValidator: {},
    paginationResultValidator: () => ({}),
    getAuthUserId: async () => 'me',
    getGuestAwareUserId: async () => 'me',
    calculateWorkoutStreak,
    visibleTrainingUserIds: async (_ctx, _viewer, ids) => new Set(ids.map(String)),
    canViewProfileTraining: async () => true,
    query: definition => definition,
    mutation: definition => definition,
    internalQuery: definition => definition,
    internalMutation: definition => definition,
    v: new Proxy({}, { get: () => () => ({}) }),
  };
  vm.createContext(context);
  const source = fs.readFileSync(path, 'utf8').replace(/^import .*;\n/gm, '').replace(/export const /g, 'const ').replace(/export async function /g, 'async function ').replace(/export function /g, 'function ');
  vm.runInContext(stripTypeScriptTypes(source) + `\nglobalThis.handlers = {${exports.join(',')}};`, context);
  return context;
}
function database(tables) {
  const reads = {};
  const queries = {};
  function count(table, n) { reads[table] = (reads[table] ?? 0) + n; }
  const db = {
    get: async id => {
      for (const [table, rows] of Object.entries(tables)) {
        const row = rows.find(row => row._id === id);
        if (row) { count(table, 1); return row; }
      }
      return null;
    },
    query: table => {
      queries[table] = (queries[table] ?? 0) + 1;
      const filters = [];
      let field = '_creationTime', descending = false;
      function rows() {
        return [...(tables[table] ?? [])].filter(row => filters.every(f => f(row)))
          .sort((a, b) => ((a[field] ?? 0) - (b[field] ?? 0)) * (descending ? -1 : 1));
      }
      const chain = {
        withIndex: (name, configure) => {
          if (name.includes('started_at')) field = 'startedAt';
          if (name.includes('order')) field = 'order';
          const index = {};
          for (const [op, compare] of Object.entries({ eq: (a,b) => a === b, gte: (a,b) => a >= b, lt: (a,b) => a < b })) {
            index[op] = (key, value) => { filters.push(row => compare(row[key], value)); return index; };
          }
          configure?.(index);
          return chain;
        },
        order: direction => { descending = direction === 'desc'; return chain; },
        collect: async () => { const selected = rows(); count(table, selected.length); return selected; },
        take: async n => { const selected = rows().slice(0, n); count(table, selected.length); return selected; },
        first: async () => { const selected = rows()[0] ?? null; count(table, selected ? 1 : 0); return selected; },
        unique: async () => chain.first(),
        async *[Symbol.asyncIterator]() { for (const row of rows()) { count(table, 1); yield row; } },
      };
      return chain;
    },
  };
  return { db, reads, queries, storage: { getUrl: async id => `https://images.test/${id}` } };
}
const home = load(process.argv[2] ?? 'convex/home.ts', ['recentSessions', 'recentSessionsForUser', 'recentExercises', 'calendarSummary', 'calendarSummaryForUser', 'activityFeed', 'currentWorkoutStreak', 'muscleUsageSummary', 'userMuscleUsageSummary', 'recommendedToTrain']);
const sessions = load('convex/sessions.ts', ['getExerciseOverview']);
const plain = value => JSON.parse(JSON.stringify(value));

const history = {
  gymSessions: Array.from({ length: 500 }, (_, i) => ({ _id: `s${i}`, userId: 'me', status: 'completed', startedAt: now-i*day })),
};
for (const name of ['recentSessions', 'recentSessionsForUser']) {
  const ctx = database(history);
  const result = await home.handlers[name].handler(ctx, { userId: 'me', limit: 8 });
  assert.equal(result.length, 8);
  assert.equal(result[0].id, 's0');
  assert.equal(ctx.reads.gymSessions, 8, 'Recent lists must limit before hydration');
}
{
  const ctx = database(history);
  await home.handlers.recentExercises.handler(ctx, {});
  assert.equal(ctx.reads.gymSessions, 40);
}

// Catalog recency spans a time window, rather than only 20 exercise IDs or 40 workouts.
{
  const rows = Array.from({ length: 80 }, (_, i) => ({
    _id: `recent-${i}`, userId: 'me', status: 'completed', startedAt: now - i * day / 2,
  }));
  rows.push(
    { _id: 'boundary', userId: 'me', status: 'completed', startedAt: now - 40 * day },
    { _id: 'expired', userId: 'me', status: 'completed', startedAt: now - 40 * day - 1 },
    { _id: 'foreign', userId: 'other', status: 'completed', startedAt: now },
    { _id: 'active', userId: 'me', status: 'active', startedAt: now },
  );
  const tables = {
    gymSessions: rows,
    sessionExercises: rows.map((session, i) => ({ _id: `se-${i}`, sessionId: session._id, exerciseId: `e-${session._id}` })),
    exercises: rows.map(session => ({ _id: `e-${session._id}`, name: session._id, exerciseType: 'barbell' })),
  };
  tables.sessionExercises.push({ _id: 'repeat', sessionId: 'recent-79', exerciseId: 'e-recent-0' });
  const ctx = database(tables);
  const result = plain(await home.handlers.recentExercises.handler(ctx, { days: 40 }));
  assert.equal(result.length, 81, 'Every exercise in the last 40 days needs a date, including more than 20 exercises and 40 sessions');
  assert.equal(result.find(row => row.id === 'e-recent-0').lastUsedAt, now, 'Keep the newest performance when an exercise repeats');
  assert.equal(result.at(-1).id, 'e-boundary');
  assert.ok(!result.some(row => /expired|foreign|active/.test(row.id)));
  assert.equal(ctx.reads.gymSessions, 81, 'The time and ownership filters must run in the session index');
  home.getGuestAwareUserId = async () => null;
  assert.deepEqual(plain(await home.handlers.recentExercises.handler(database(tables), { days: 40 })), []);
  home.getGuestAwareUserId = async () => 'me';
}

// Local midnight and DST must match the calendar's existing window semantics.
for (const zone of ['America/New_York', 'Pacific/Kiritimati', 'America/Los_Angeles']) {
  const format = new Intl.DateTimeFormat('en-CA', { timeZone: zone, year: 'numeric', month: '2-digit', day: '2-digit' });
  const key = ms => {
    const parts = Object.fromEntries(format.formatToParts(new Date(ms)).map(p => [p.type, p.value]));
    return `${parts.year}-${parts.month}-${parts.day}`;
  };
  const startDay = Date.parse(key(now)+'T00:00:00Z') - 13*day;
  const rows = Array.from({ length: 800 }, (_, i) => ({ _id: `calendar${i}`, userId: 'me', status: 'completed', startedAt: now-i*3600000 }));
  rows.push({ _id: 'future', userId: 'me', status: 'completed', startedAt: now+30*day });
  rows.push({ _id: 'cancelled', userId: 'me', status: 'cancelled', startedAt: now });
  const expected = rows.filter(r => r.status === 'completed' && Date.parse(key(r.startedAt)+'T00:00:00Z') >= startDay);
  for (const name of ['calendarSummary', 'calendarSummaryForUser']) {
    const ctx = database({ gymSessions: rows });
    const result = await home.handlers[name].handler(ctx, { userId: 'me', days: 14, timeZone: zone });
    assert.equal(result.totalSessions, expected.length);
    assert.equal(ctx.reads.gymSessions, expected.length, 'Only calendar-window sessions should be read');
    assert.deepEqual(plain(result.sessions).flatMap(r => r.sessionIds).sort(), expected.map(r => r._id).sort());
  }
}

// Streaks remain exact, including duplicate days, rest days, old latest workouts,
// and a gap that ends a streak before hundreds of older sessions are read.
for (const offsets of [[0,0,1,3,5,9,10], [50,52,54,60], [0,2,4,6,8], []]) {
  const rows = offsets.map((offset, i) => ({ _id: `streak${i}`, userId: 'author', status: 'completed', startedAt: now-offset*day }));
  const ctx = database({ gymSessions: rows });
  const days = new Set(offsets.map(offset => Math.floor((now-offset*day)/day)));
  const expected = days.size ? calculateWorkoutStreak(days, Math.min(...days)) : 0;
  assert.equal(await home.handlers.currentWorkoutStreak(ctx, 'author', 'UTC'), expected);
  if (offsets.length && offsets.includes(9)) assert.equal(ctx.reads.gymSessions, 6);
}

// Status belongs in the index so active edits do not become read dependencies.
for (const name of ['muscleUsageSummary', 'userMuscleUsageSummary', 'recommendedToTrain']) {
  const ctx = database({ gymSessions: ['completed', 'active', 'cancelled'].map((status, i) => ({
    _id: `status${i}`, userId: 'me', status, startedAt: now,
  })) });
  await home.handlers[name].handler(ctx, { userId: 'me', timeZone: 'UTC', weekAnchor: now });
  assert.equal(ctx.reads.gymSessions, 1, `${name} must exclude active and cancelled workouts at the index`);
}

const feedTables = {
  users: Array.from({ length: 12 }, (_, i) => ({ _id: `u${i}`, name: `User ${i}` })),
  profiles: Array.from({ length: 1000 }, (_, i) => ({ _id: `p${i}`, userId: `u${i}`, imageStorageId: `photo${i}` })),
  userBlocks: [{ _id: 'b1', userId: 'me', blockedUserId: 'u10' }, { _id: 'b2', userId: 'u11', blockedUserId: 'me' }],
  userFriends: [{ _id: 'f1', userId: 'me', friendUserId: 'u0' }, { _id: 'f2', userId: 'u0', friendUserId: 'me' }],
  gymSessions: Array.from({ length: 64 }, (_, i) => ({ _id: `feed${i}`, userId: i===0 ? 'me' : `u${i%12}`, status: 'completed', startedAt: now-i*3600000, endedAt: now-i*3600000+600000 })),
};
feedTables.sessionExercises = feedTables.gymSessions.flatMap(s => Array.from({ length: 4 }, (_, j) => ({ _id: `se${s._id}-${j}`, sessionId: s._id })));
feedTables.exerciseSets = feedTables.sessionExercises.flatMap(se => [
  { _id: `set${se._id}`, sessionId: se.sessionId, sessionExerciseId: se._id, metrics: { kind: 'strength', reps: 10, weightLb: 20 } },
  { _id: `empty${se._id}`, sessionId: se.sessionId, sessionExerciseId: se._id, metrics: { kind: 'strength', reps: 0, weightLb: 0 } },
]);
feedTables.exerciseSets.push({ _id: 'orphan', sessionId: 'feed1', sessionExerciseId: 'missing', metrics: { kind: 'strength', reps: 10 } });
for (let i=0; i<12; i++) feedTables.gymSessions.push(...Array.from({ length: 500 }, (_, j) => ({ _id: `old${i}-${j}`, userId: `u${i}`, status: 'completed', startedAt: now-(100+j)*day })));
const feedCtx = database(feedTables);
const feed = plain(await home.handlers.activityFeed.handler(feedCtx, { limit: 3, timeZone: 'UTC' }));
const score = s => Math.max(0,96-(now-s.startedAt)/3600000) + (s.userId==='u0' ? 18 : 0) + 3;
const expectedFeed = feedTables.gymSessions.slice(0,40).filter(s => !['me','u10','u11'].includes(s.userId)).sort((a,b) => score(b)-score(a) || b.startedAt-a.startedAt).slice(0,3);
assert.deepEqual(feed.map(s => s.id), expectedFeed.map(s => s._id), 'Ranking and block filtering must stay unchanged');
assert(feed.every(s => s.setsCount===4 && s.exercisesCount===4));
const authors = new Set(feed.map(s => s.userId));
assert.equal(feedCtx.reads.profiles, authors.size, 'Only displayed unique authors need profiles');
assert.equal(feedCtx.reads.users, authors.size);
assert.equal(feedCtx.queries.exerciseSets, 33, 'One set range per eligible candidate, not per exercise');
assert(feedCtx.reads.gymSessions < 120, 'Feed streaks must stop before old history');
for (const item of feed) {
  const days = new Set(feedTables.gymSessions.filter(s => s.userId===item.userId).map(s => Math.floor(s.startedAt/day)));
  assert.equal(item.streak, calculateWorkoutStreak(days, Math.min(...days)));
  assert.equal(item.userImageUrl, `https://images.test/photo${item.userId.slice(1)}`);
}

// Optional baseline file allows the actual previous handler to be compared.
if (process.argv[3]) {
  const baseline = load(process.argv[3], ['activityFeed']);
  const beforeCtx = database(feedTables);
  const before = plain(await baseline.handlers.activityFeed.handler(beforeCtx, { limit: 3, timeZone: 'UTC' }));
  assert.deepEqual(feed, before, 'Optimization must preserve the original full feed response');
  console.log(JSON.stringify({ fixture: 'feed with long author histories', beforeReads: beforeCtx.reads, afterReads: feedCtx.reads }));
}

// Popular exercise overview reads only displayed profiles, preserving privacy.
const overviewTables = {
  ...feedTables,
  exercises: [{ _id: 'curl', name: 'Curl', exerciseType: 'dumbbell', createdById: 'u0', updatedById: 'u0', isArchived: false }],
  muscleGroups: [], muscleGroupCategories: [], exerciseMuscleActivations: [],
  gymSessions: Array.from({ length: 12 }, (_, i) => ({ _id: `o${i}`, userId: `u${i}`, status: 'completed', startedAt: now-i*day })),
};
overviewTables.sessionExercises = overviewTables.gymSessions.map(s => ({ _id: `se-${s._id}`, sessionId: s._id, exerciseId: 'curl' }));
overviewTables.exerciseSets = overviewTables.sessionExercises.map((se,i) => ({ _id: `os${i}`, sessionId: se.sessionId, sessionExerciseId: se._id, metrics: { kind: 'strength', reps: 10, weightLb: 100+i } }));
const overviewCtx = database(overviewTables);
const overview = plain(await sessions.handlers.getExerciseOverview.handler(overviewCtx, { exerciseId: 'curl' }));
assert.equal(overview.topPerformers.length, 10);
assert.equal(overview.totalPerformers, 10);
assert(overview.topPerformers.every(p => !['u10','u11'].includes(p.userId)));
assert.equal(overviewCtx.reads.profiles, 10, 'Attribution must reuse the performer profile');
sessions.getAuthUserId = async () => null;
assert.equal(await sessions.handlers.getExerciseOverview.handler(overviewCtx, { exerciseId: 'curl' }), null);
home.getGuestAwareUserId = async () => null;
assert.deepEqual(plain(await home.handlers.activityFeed.handler(database({}), {})), []);
console.log('Convex query performance regression passed: bounded reads, feed ranking/privacy, profile reuse, exact streaks and DST calendar windows.');
