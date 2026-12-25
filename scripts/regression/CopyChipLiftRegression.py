#!/usr/bin/env python3
"""Lifted Previously chips sit above the finger, not under it."""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
source = (ROOT / "ios/FastGym/ExercisePageViews.swift").read_text()

assert "liftedChipFingerClearance" in source
assert "liftedChipCenter(for:" in source
assert "rect.midY - halfHeight - liftedChipFingerClearance" in source
assert "exactly over the set" not in source
assert "above the set" in source or "above its text" in source

# Pure geometry check mirroring PreviousEntriesListView.liftedChipCenter.
scale = 1.04
clearance = 14.0
size_h = 40.0
half = size_h * scale / 2
source_mid_y = 400.0
preferred_y = source_mid_y - half - clearance
chip_bottom = preferred_y + half
assert chip_bottom < source_mid_y
assert abs((source_mid_y - chip_bottom) - clearance) < 1e-6

print("CopyChipLiftRegression: ok")
