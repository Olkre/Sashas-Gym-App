#!/usr/bin/env python3
"""Filter chips sit a small gap above the bottom toolbar, measured from the bar.

On iOS 26 `UINavigationController.toolbar` is detached (screen-sized bounds, no
laid-out subviews); the glass pills live in a separate floating bar container.
Guessing a bar height on top of the safe area left the chips ~60-70pt too high.

Also: a glitchy full-screen UIToolbar.bounds must not drag the chip fade over
the whole session (that leaves a dark, touch-blocking veil).
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
reveal = (ROOT / "ios/FastGym/FilterReveal.swift").read_text()
session = (ROOT / "ios/FastGym/features/workout/SessionViewController.swift").read_text()
exercises = (ROOT / "ios/FastGym/features/exercises/ExercisesViewController.swift").read_text()
celebration = (ROOT / "ios/FastGym/BadgeCelebration.swift").read_text()

assert "enum FilterPillPlacement" in reveal
assert "toolbarGap" in reveal
assert "maxToolbarHeight" in reveal
assert "typicalToolbarHeight" not in reveal  # no guessed bar height
assert "safeAreaBottom - toolbarTop" in reveal
assert "overlap > maxToolbarHeight" in reveal
assert "return -(overlap + toolbarGap)" in reveal
assert "static func top(of toolbar: UIToolbar, in view: UIView)" in reveal
assert "static func floatingBarTop(in container: UIView, avoiding content: UIView)" in reveal
assert "toolbar.window != nil" in reveal

assert "updateFilterPillPlacement" in session
assert "FilterPillPlacement.toolbarTop(of:" in session
assert "FilterPillPlacement.bottomConstant" in session
assert "searchBottom" in session
assert "view.bounds.maxY - searchContainer.frame.minY" in session
assert "hidesBottomBarWhenPushed = true" in session

assert "updateFilterPillPlacement" in exercises
assert "FilterPillPlacement.toolbarTop(of:" in exercises
assert "FilterPillPlacement.bottomConstant" in exercises
assert "searchBottom" in exercises

# Pure placement maths (mirrors FilterPillPlacement.bottomConstant).
resting = 8
gap = 8
max_h = 72
drop = 24
floating_overlap = -10


def bottom(toolbar_top, safe_bottom, hidden, is_floating_bar=True):
    """Chip-row constant relative to the safe-area bottom."""
    if hidden:
        return resting
    fallback_overlap = floating_overlap if is_floating_bar else 0
    fallback = -(fallback_overlap + gap)
    if toolbar_top is None or toolbar_top <= 1:
        return fallback
    overlap = safe_bottom - toolbar_top
    if overlap > max_h or overlap < -drop:
        return fallback
    return -(overlap + gap)


# iOS 26 iPhone 18 Pro: safe area ends at 788, glass pills start at 798. The chips
# end 8pt above the pills (y=790), i.e. +2 from the safe area, not 60pt above it.
assert bottom(798, 788, False) == 2
# The safe area already ends at the toolbar: only the 8pt gap.
assert bottom(776, 776, False, is_floating_bar=False) == -gap
# The safe area is still the home indicator and the toolbar overlaps it by 42pt.
assert bottom(776, 818, False, is_floating_bar=False) == -(42 + gap)
# A glitchy full-screen toolbar must not drag the chips up the list.
assert bottom(10, 818, False, is_floating_bar=False) == -gap
# Visible but not measurable yet, or still sliding in from below:
# On iOS 26, resting in place before the bar finishes sliding in keeps chips from jumping.
assert bottom(None, 788, False, is_floating_bar=True) == 2
assert bottom(874, 788, False, is_floating_bar=True) == 2
# On iOS 17–25 standard toolbar:
assert bottom(None, 818, False, is_floating_bar=False) == -gap
assert bottom(874, 788, False, is_floating_bar=False) == -gap
# No toolbar: nestle into the home-indicator band.
assert bottom(776, 818, True) == resting
assert bottom(None, 818, True) == resting

# Celebration must stay dismissible if BlurReveal never lands.
assert "canDismiss" in celebration
assert "ensureContentVisible" in celebration
assert "guard canDismiss else { return }" in celebration

print("FilterPillPlacementRegression: ok")
