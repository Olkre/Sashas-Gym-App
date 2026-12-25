# SGym 3.0 (iOS) UX bug report

Exploratory pass on the UIKit app in `ios/FastGym`, run on the shared iPhone 18 Pro simulator (iOS 27.0, slimmed with simslim) on 2026-11-19, signed in as Guest, English UI (`-FastGymAppLanguage english`). Focus: rapid and repeated taps, double submits, fast navigation, interrupted gestures and edge cases.

Every test workout, set and exercise I created was removed again; Home ended with no live workout. Screenshots are in [`ux-bug-report/`](ux-bug-report/).

**Caveat:** other threads rebuilt, reinstalled and drove the same simulator during the run (a workout I didn't start appeared and was cancelled, and the app was relaunched under me twice). Findings below were each reproduced by me at least once on a quiet screen; anything I couldn't pin to my own taps is marked as such.

## Summary

| # | Issue | Severity | Status |
|---|-------|----------|--------|
| 1 | Double-tapping **Add set** logs the new set with a wrong weight (second tap lands on the ruler) | High | Reproduced |
| 2 | Double-tapping **End Session / Cancel Session**, **Repeat** or **Reopen** skips the "tap again to confirm" step | High | Reproduced (Cancel, Repeat); same code path for End and Reopen |
| 3 | Workouts with exercises but zero sets can be finished and saved; they count as workout days, streak and weekly progress | Medium | Reproduced path; existing data shows it |
| 4 | Tapping a workout day in the **current week** on Home does nothing (previous weeks work) | Medium | Reproduced 6+ times |
| 5 | Profile › **Badges** row does nothing when tapped | Medium | Reproduced 5 times |
| 6 | Streak celebration ("6 days streak") fires on **Start session**, before anything is logged | Medium | Reproduced |
| 7 | After removing an exercise, the session page jumps ~33 pt so the stat tiles sit under the floating Back and grid buttons | Low | Reproduced twice |
| 8 | "Couldn't update the workout — Start a session first" alert shown on Home with no workout, behind a badge celebration | Medium | Seen once, trigger unknown |
| 9 | Delete-set button and the suggestion's reject ✕ share a position, so a double tap on delete can reject the suggestion | Low | Layout confirmed, second tap was absorbed in my run |
| 10 | Coach and exercise pages scroll content under the status bar / floating timer with no fade | Low | Observed |
| 11 | Finished past workout says "No sets yet" and shows a 13-hour duration | Low | Observed |

---

## 1. Double-tapping Add set logs a set with the wrong weight — High

![Set 2 logged at 92 lb instead of 100 lb](ux-bug-report/01-add-set-double-tap-92lb.png)

**Repro**
1. Start a workout, open an exercise with history (e.g. Tricep Pushdown, last 6 @ 100 lb) and log one set.
2. Double-tap **Add set** near the lower half of the button.

**Expected:** one new set, prefilled from the last set (6 @ 100 lb).
**Actual:** the first tap adds Set 2 and expands its reps/weight rulers right under the finger; the second tap lands on the weight ruler, whose tap-to-jump (`FitnessValueRulerView.rulerTapped`) sets the weight to the tick under the finger. Set 2 was saved as **6 @ 92 lb** with no visual cue that anything changed. Tapping the upper half of Add set lands on the reps ruler instead, so reps can change too.

**Why it matters:** silent wrong data in the log, from an ordinary accidental double tap with gloves or sweaty fingers.

**Pointers:** `ExerciseLogViewController.addSet()` (no debounce) + the editor expanding in place (`expandsNextNewRow`). Options: ignore ruler taps for ~400 ms after a row expands, or debounce Add set.

## 2. Double tap skips the two-step confirm on End / Cancel / Repeat / Reopen — High

**Repro (Cancel):** start an empty workout, double-tap **Cancel Session**. The workout is cancelled immediately.
**Repro (Repeat):** open a past workout (Home › calendar › Nov 9 › any row), double-tap **Repeat**. A live workout starts and the app returns to Home showing "Continue session · Started 1 second ago" ([screenshot](ux-bug-report/10-repeat-returns-home.png)).

**Expected:** the second tap only counts as "Confirm" after the confirm state is visible for a moment.
**Actual:** `SessionControlStrip.endTapped()` flips to `confirmingEnd = true` on the first tap and finishes on the very next one, with no minimum delay. `PastWorkoutViewController` (Repeat/Reopen, "each asks for a second tap") behaves the same. With exercises logged, the same double tap on **End Session** finishes and saves the workout.

**Fix idea:** ignore the confirming tap for ~300–500 ms after entering the confirm state.

## 3. Workouts with exercises but no sets get saved and counted — Medium

![Past workout with 'No sets yet'](ux-bug-report/06-empty-workout-in-history.png)

**Repro**
1. Start a workout (or tap **Repeat** on a past one) so it has an exercise but no sets ([screenshot](ux-bug-report/07-end-session-with-no-sets.png)).
2. Tap **End Session**, then Confirm.

**Actual:** `SessionViewController.finish()` only cancels when `exercises.isEmpty`; any exercise with zero sets goes through `commitWorkoutSnapshot` and is saved. The account already has several of these (Nov 9 8:32 PM "Abdominal crunch · No sets yet", 13 h 2 min). They:
- light up calendar days as workouts while the week's body map stays blank (this week: Mon and Wed are green, map and every target show 0),
- count toward **Weekly 2/5** and the streak.

**Expected:** finishing with zero logged sets should offer to discard (or behave like Cancel Session), and empty workouts shouldn't count toward streaks/targets.

## 4. Current-week workout days on Home don't open — Medium

![Current week, Monday tapped, nothing happens](ux-bug-report/02-current-week-days-dont-open.png)

**Repro:** on Home, current week, tap the green Monday or Wednesday circle (also tried a 0.15 s press). Nothing happens. Go back one week with ‹ and tap Nov 9: the "3 workouts" chooser opens as expected.

**Notes:** the cell is enabled (`isEnabled = hasSession && state.opens`) and `WeekRowView` wires `.touchUpInside`, so the tap seems to be lost in hit testing for the compact 46 pt current-week row (`rowHeight(for:)` returns 46 for the current week, 60 otherwise; the pager/page frames may not match). Possibly related: both of this week's workouts may be the empty ones from #3, but tapping should still open them.

## 5. Profile › Badges does nothing — Medium

![Profile after tapping Badges](ux-bug-report/08-badges-row-does-nothing.png)

**Repro:** Profile tab › tap **Badges** (tried the title, the chevron, single and triple taps). The screen doesn't change. Year in training and Body weight, the rows above and below, push normally.

**Notes:** `ProfileViewController.didSelectRowAt` does push `BadgesViewController` for `.badges`, so this may be a stale build from another thread, or something on top of that row eating touches. `BadgesViewController`/`BadgeCelebration.swift` had uncommitted changes in the checkout at the time. Worth a re-check on a clean build.

## 6. Streak celebration fires on Start session — Medium

![6 days streak over an empty workout](ux-bug-report/03-streak-celebration-on-empty-start.png)

**Repro:** with a 5-day streak, tap **Start session**. A big "6 days streak" overlay plays over the new, empty workout. Cancel it and Home is back to "Streak 5 days".

**Expected:** celebrate when the streak is actually earned (first logged set, or finish), not on an empty start that may be cancelled. The overlay also covers the session's top controls for ~2 s, and taps during it are swallowed (my 2nd and 3rd Start taps did nothing, which is good, but users may think the app froze).

## 7. Session page jumps under the floating buttons after removing an exercise — Low

![Back and grid buttons overlapping the stat tiles](ux-bug-report/05-header-overlap-after-remove.png)

**Repro:** in a live workout, open an exercise, use **Remove from session**. Back on the session page the content has scrolled ~33 pt on its own: the Back button sits on the break tile and the grid button on Cancel/End Session. It stays like that until you scroll. Reproduced twice (once from the pill next to "Recommended next", once from the button at the bottom of the page).

## 8. "Start a session first" error with no workout — Medium (unconfirmed trigger)

![Alert on Home](ux-bug-report/04-start-a-session-first-alert.png)

While other threads were using the simulator, I came back to Home with a "4 badges unlocked" celebration on top and, under it, **"Couldn't update the workout — Start a session first."** No workout was live. The title comes from `SessionViewController.presentError`, which is also wired to `store.onWriteError`, and the message from `GymStore.addExercise` when `session == nil`. So some add-exercise path (planned suggestion, coach card, catalog tap during the finish transition…) ran after the workout ended, and the hidden session screen still presented the error over Home. I couldn't reproduce it on demand; worth guarding `addExercise` callers against a just-ended session and not surfacing session errors when that screen isn't visible.

## 9. Delete-set and reject-suggestion share a spot — Low

After deleting the only set, the suggestion row (with ✓ and ✕) slides into the same place, and its ✕ sits exactly where the delete (⌫) button was. A double tap on delete can then reject the suggestion. In my run the second tap was absorbed by the animation, so no damage, but the targets line up.

## 10. Content scrolls under system chrome without a fade — Low

- Coach: the conversation scrolls under the status bar; the clock and battery overlap chart labels ([screenshot](ux-bug-report/09-coach-content-under-status-bar.png)).
- Exercise page: the leaderboard rows scroll under the floating break timer and close button.

## 11. Past workout copy — Low

A finished workout with no sets shows "No sets yet" (reads as if it's still in progress) and "13 hours 2 mins", since a forgotten workout is never auto-ended. Consider "No sets logged" and an auto-end or "Forgot to end?" prompt after a few hours.

---

## Checked and fine

- **Start session** triple tap: one workout, guarded by `starting`.
- Catalog card double tap: adds the exercise once and opens it; the second tap hits the chart harmlessly.
- Rapid tab switching (6 taps across Home/Coach/Profile): no layout or state glitches.
- Coach demo card "Start workout with this plan" double tap: shows the "sample plan" note, writes nothing. Coach send is guarded by `isSending`.
- Interrupted back swipe (drag halfway, release): screen restores correctly.
- Weekly targets, Create exercise, Finish: in-flight guards present in code (`saving`, `finishing`).

## Not covered

Offline mode, sign-in/onboarding, photo upload, import/export, and anything that needs a second device. Logging flows were kept short because the simulator writes to the production account.
