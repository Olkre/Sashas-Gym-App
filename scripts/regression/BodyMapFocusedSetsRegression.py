#!/usr/bin/env python3
"""Body map stays neutral when a weekly category has zero focused sets."""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
progress = (ROOT / "ios/FastGym/WeeklyProgress.swift").read_text()
tests = (ROOT / "ios/FastGymTests/WeeklyProgressTests.swift").read_text()
android = (ROOT / "android/core/designsystem/src/main/kotlin/space/sgym/core/designsystem/bodymap/BodyMapColors.kt").read_text()
resolver = (ROOT / "android/core/model/src/main/kotlin/space/sgym/core/model/BodyMap.kt").read_text()

assert "if goal.focusedSets <= 0 { return nil }" in progress
assert "targetsIncludingLiveSession" in progress
assert "focusedSets: max(0, target.currentSets)" in progress

assert "testBodyMapStaysNeutralWhenCategoryHasZeroFocusedSets" in tests
assert "Zero focused sets → no body-map fill" in tests
assert "targetsIncludingLiveSession" in tests

assert "focusedSets(id, weeklyTargets)" in android
assert "fun focusedSets(" in resolver

# Region fill is measured against the whole category goal and capped at the tile's progress.
assert "ratio = min(fill, goal.progress)" in progress
assert "targetSets: Double(target.targetSets)" in progress
assert "regionCountByCategory" not in progress
assert "testBodyMapDoesNotFillMusclesBeyondTheirWeeklyTileProgress" in tests
assert "minOf(fill, focused / targetSets)" in android
assert "regionCountByCategory" not in resolver

print("BodyMapFocusedSetsRegression: ok")
