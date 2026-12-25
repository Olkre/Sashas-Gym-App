import assert from 'node:assert/strict';
import { mergeWorkoutSnapshot as merge } from '../convex/workoutSnapshotMerge.ts';
const set = (id, reps = 8, weightLb = 100, notes) => ({ clientSetId: id, setId: id, metrics: { kind: 'strength', reps, weightLb }, ...(notes ? { notes } : {}) });
const ex = (id, sets = []) => ({ exerciseId: id, sessionExerciseId: `row-${id}`, sets });
const base = [ex('bench', [set('a')])];
// Partner adds an exercise and a set while this device edits its own reps.
const desired = [ex('bench', [set('a', 10)])];
const live = [ex('bench', [set('a', 8, 120, 'partner cue'), set('b')]), ex('squat', [set('c')])];
const result = merge(desired, base, live);
assert.deepEqual(result[0].sets.map(s => s.setId), ['a', 'b']);
assert.deepEqual(result[0].sets[0].metrics, { kind: 'strength', reps: 10, weightLb: 120 });
assert.equal(result[0].sets[0].notes, 'partner cue');
assert.equal(result[1].exerciseId, 'squat');
// Explicit local deletion removes only baseline rows, keeping a partner's new set.
assert.deepEqual(merge([ex('bench')], base, live)[0].sets.map(s => s.setId), ['b']);
assert.deepEqual(merge([], base, live).map(e => e.exerciseId), ['squat']);
// A remote deletion isn't resurrected by a stale local set or unchanged exercise.
assert.deepEqual(merge(base, base, [ex('bench')])[0].sets, []);
assert.deepEqual(merge(base, base, []), []);
// Lost-response retry keeps stable new-set identity instead of duplicating it.
assert.equal(merge([ex('bench', [set('a'), set('new')])], base, [ex('bench', [set('a'), set('new')])])[0].sets.length, 2);
// The owner may clear notes; untouched remote metric fields stay intact.
const noteCleared = merge([ex('bench', [set('a', 8, 100, '')])], [ex('bench', [set('a', 8, 100, 'old')])], [ex('bench', [set('a', 8, 150, 'new')])]);
assert.equal(noteCleared[0].sets[0].notes, undefined);
assert.equal(noteCleared[0].sets[0].metrics.weightLb, 150);
console.log('Workout snapshot merge regression passed.');
