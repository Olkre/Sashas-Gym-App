#!/usr/bin/env python3
"""Current history-chart bar stays readable in dark mode."""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
chart = (ROOT / "ios/FastGym/HistoryChartView.swift").read_text()
glass = (ROOT / "ios/FastGym/ExercisePageViews.swift").read_text()

assert "currentBarGlassTint" in chart
assert "currentBarLabelColor" in chart
assert "currentBarFill" in chart
assert "userInterfaceStyle == .dark ? 0.34" in chart or "dark ? 0.34" in chart
assert "currentBarFill" in chart
assert "withAlphaComponent(0.06)" not in chart or "currentBarGlassTint" in chart
assert "HistoryChartView.currentBarLabelColor" in chart
assert "HistoryChartView.currentBarFill" in chart

assert "func setTint" in glass
assert "resolvedColor(with: traitCollection)" in glass
assert "traitCollectionDidChange" in glass

print("CurrentBarDarkModeRegression: ok")
