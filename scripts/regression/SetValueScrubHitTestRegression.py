#!/usr/bin/env python3
"""Set-row value pills must keep receiving scrub touches after the surface split."""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
row = (ROOT / "ios/FastGym/SetRowView.swift").read_text()
scrub = (ROOT / "ios/FastGym/SetValueScrubber.swift").read_text()

assert "surface.isUserInteractionEnabled = false" in row, (
    "pill surfaces must not steal hits from the scrub host control"
)
assert "PassthroughStackView" in row
assert "current is UIControl" in row, (
    "passthrough hit testing must accept descendants of value-pill controls"
)
assert "sit below the finger instead" not in scrub
assert "Prefer above the pill" in scrub or "finger does not cover" in scrub

print("SetValueScrubHitTestRegression: ok")
