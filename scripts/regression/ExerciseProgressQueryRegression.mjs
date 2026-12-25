import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { stripTypeScriptTypes } from 'node:module';

// Execute the actual query handler against an indexed in-memory database.
const source = fs.readFileSync(process.argv[2] ?? 'convex/sessions.ts', 'utf8')
  .replace(/^import .*;\n/gm, '').replace(/export const /g, 'const ').replace(/export async function /g, 'async function ').replace(/export function /g, 'function ');
const context = {
  getAuthUserId: async () => 'me',
  query: definition => definition,
  paginationOptsValidator: {},
  paginationResultValidator: () => ({}),
  mutation: definition => definition,
  v: new Proxy({}, { get: () => () => ({}) }),
};
vm.createContext(context);
vm.runInContext(stripTypeScriptTypes(source) + '\nglobalThis.progress = getExerciseProgress; globalThis.categories = getExercisesByCategory;', context);
const tables = {
  exercises: [{ _id: 'curl', name: 'Curl' }],
  gymSessions: [
    { _id: 'old', userId: 'me', status: 'completed', startedAt: 1000 },
    { _id: 'new', userId: 'me', status: 'completed', startedAt: 2000 },
    { _id: 'active', userId: 'me', status: 'active', startedAt: 3000 },
    ...Array.from({ length: 500 }, (_, i) => ({ _id: `foreign${i}`, userId: 'other', status: 'completed', startedAt: 4000 })),
  ],
};
tables.sessionExercises = tables.gymSessions.map(s => ({ _id: `se-${s._id}`, sessionId: s._id, exerciseId: 'curl' }));
tables.exerciseSets = tables.sessionExercises.map((se, i) => ({ _id: `set${i}`, sessionExerciseId: se._id, sessionId: se.sessionId, order: 0,
  metrics: { kind: 'strength', reps: 10, weightLb: i === 0 ? 100 : 50 }, createdAt: 1000 }));
let rowsRead = 0;
const db = {
  get: async id => {
    const doc = Object.values(tables).flat().find(row => row._id === id);
    if (doc) rowsRead++;
    return doc;
  },
  query: table => {
    let filters = [];
    let descending = false;
    const result = {
      withIndex: (name, configure) => {
        assert.notEqual(name, 'by_exercise', 'History must not scan other users exercise records');
        const index = { eq: (field, value) => { filters.push([field, value]); return index; } };
        configure?.(index);
        return result;
      },
      order: direction => { descending = direction === 'desc'; return result; },
      collect: async () => {
        const rows = tables[table].filter(row => filters.every(([field, value]) => row[field] === value));
        rowsRead += rows.length;
        return descending ? rows.sort((a, b) => b.startedAt - a.startedAt) : rows;
      },
    };
    return result;
  },
};
const first = await context.progress.handler({ db }, { exerciseId: 'curl', historyOffset: 0, historyLimit: 1 });
assert.equal(first.rep_history.length, 1);
assert.equal(first.rep_history[0].session_id, 'new');
assert.equal(first.stats.total_sessions, 2);
assert.equal(first.stats.total_reps, 20);
assert.equal(first.highest_weight.weight, 100, 'Pagination must preserve the lifetime PR');
assert.equal(first.has_more_history, true);
assert.equal(rowsRead, 7, 'Reads should depend on this user, not 500 unrelated sessions');
const next = await context.progress.handler({ db }, { exerciseId: 'curl', historyOffset: 1, historyLimit: 1 });
assert.equal(next.rep_history[0].session_id, 'old');
assert.equal(next.has_more_history, false);
context.getAuthUserId = async () => null;
assert.equal(await context.progress.handler({ db }, { exerciseId: 'curl' }), null);
context.getAuthUserId = async () => 'me';
tables.muscleGroupCategories = [];
tables.muscleGroups = [];
tables.exerciseMuscleActivations = [];
tables.gymSessions.forEach(s => { s.startedAt = Date.now(); });
const categories = await context.categories.handler({ db }, {});
const curl = categories.flatMap(category => category.exercises).find(exercise => exercise.id === 'curl');
assert.equal(curl.recent_session_count, 2, 'Personal ranking must count completed workouts, excluding active and foreign sessions');
console.log('Exercise progress query regression passed: indexed ownership, completed sessions, pagination and lifetime PR.');
