import assert from "node:assert/strict";
import test from "node:test";

import { calculateWorkoutStreak } from "../../convex/streak.ts";

const start = 100;
const days = (...offsets) => new Set(offsets.map((offset) => start + offset));

test("matches September 1–9 with rest days on the 3rd and 7th", () => {
  assert.equal(calculateWorkoutStreak(days(1, 2, 4, 5, 6, 8, 9), start), 9);
});

test("allows a rest day after every workout regardless of insertion order", () => {
  assert.equal(calculateWorkoutStreak(days(9, 1, 7, 3, 5), start), 9);
});

test("counts only the latest streak after consecutive rest days", () => {
  assert.equal(calculateWorkoutStreak(days(1, 3, 6, 8, 10), start), 5);
});

test("returns zero without workouts inside the history window", () => {
  assert.equal(calculateWorkoutStreak(days(), start), 0);
  assert.equal(calculateWorkoutStreak(days(-3, -1), start), 0);
});

test("counts every isolated rest day in the current streak", () => {
  // Workout days 1, 2, 4, 5, 6, 8; isolated rest days 3 and 7.
  assert.equal(calculateWorkoutStreak(days(1, 2, 4, 5, 6, 8), start), 8);
});

test("counts one isolated rest day between workouts", () => {
  assert.equal(calculateWorkoutStreak(days(1, 3), start), 3);
});

test("does not count an unworked current day or trailing rest days", () => {
  assert.equal(calculateWorkoutStreak(days(3), start), 1);
});

test("stops at two consecutive rest days", () => {
  assert.equal(calculateWorkoutStreak(days(1, 4), start), 1);
});

test("does not let a rest day at the history boundary extend the streak", () => {
  assert.equal(calculateWorkoutStreak(days(2), start), 1);
});

test("duplicate sessions on one calendar day are already deduplicated by the set", () => {
  assert.equal(calculateWorkoutStreak(new Set([start, start + 1]), start), 2);
});
