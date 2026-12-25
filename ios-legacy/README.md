# SGym iOS Visual Issues

For the current active-workout UIKit integration, ownership boundaries, and validation, see [Native UIKit workout integration](../docs/native-uikit-workout.md). The visual-fix records below describe the existing native views retained for linked workouts, completed edits, and legacy controls.

Each clip is a trimmed segment from the supplied screen recording. Descriptions record what is visible; they are not a diagnosis of the cause.

## 1. Session start delay

**Description:** There is a pause between tapping **Start session** and the session screen opening.

**Video:** [01-session-start-delay.mp4](./SGym-visual-hiccups/01-session-start-delay.mp4) — source recording 00:02.5–00:07.5.

**Related files:**

- `ios-legacy/SGym/Other/App/Views/HomeDashboardView.swift`
- `ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift`
- `ios-legacy/SGym/Other/Home/ExerciseHomeViewModel.swift`
- `ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift`

### Steps done to fix

- Reviewed clip 01: Home remains visible before the usable session cover arrives. Traced `HomeDashboardView → openStartedSession → fullScreenCover → CurrentSessionContainerView → CurrentSessionView.addExerciseSection`. Presentation already precedes remote session creation; the catalog still mounted every category and its horizontal scroll view before the cover completed.
- Made only the exercise catalog categories lazy. Kept the workout controls/map/editor eager, and moved category scroll IDs to each category’s root so offscreen category jumps remain addressable. Session creation, draft persistence, and networking are unchanged.
- An isolated build of the actual session view with 240 synthetic exercises on iPhone 18 Pro / iOS 27 measured repeated presentation times of 1.237, 1.180, and 1.385 seconds at baseline `b28a557`, versus 1.234, 1.115, and 1.107 seconds with current sources. Cold/current runs also ranged up to 3.724 seconds. This is a modest improvement in this fixture, with substantial startup variability; it is not a device/network latency guarantee.
- `python3 ios-legacy/scripts/VisualHiccupsRegression.py --baseline b28a557` reproduces the baseline; omit the flag for current sources. Both builds/presentations pass, as does `SessionStartPresentationRegression.py` (tap ordering, repeated taps, Start/Continue label). Authenticated device startup remains unverified.


## 2. Confetti width and frame-rate drop

**Description:** The streak confetti is concentrated in a narrow area. Playback also appears less smooth during the effect; frame rate has not been measured on-device.

**Video:** [02-confetti-narrow-and-stutter.mp4](./SGym-visual-hiccups/02-confetti-narrow-and-stutter.mp4) — source recording 00:06–00:15.

**Related files:**

- `ios-legacy/SGym/Components/DynamicToast/DynamicIslandConfetti.swift`
- `ios-legacy/SGym/Components/DynamicToast/ToastView.swift`

### Steps done to fix

- Reviewed clip 02: the shower remains near the center and spreads late in its fall. The toast calls `DynamicIslandConfetti`, which created 60 pieces in three batches (180 stateful views), each using two queued callbacks and an ease-in/fade trajectory.
- Measured the original optimized component on the iPhone 18 Pro / iOS 27 simulator: app CPU for a six-second effect was 0.623, 0.742, and 0.683 seconds. Replaced it with one native `CAEmitterLayer`, six cached particle textures, a viewport-relative line emitter, and finite 1.5-second emission. No library or Metal dependency is needed at this particle count.
- The same fixture measured 0.184, 0.102, and 0.123 seconds after the change. The emitter width is at least 80% of the viewport, and a timed simulator capture confirms broad visible spread; finite emission, hit-test pass-through, and removal cleanup pass. `python3 ios-legacy/scripts/ConfettiCostRegression.py --baseline b28a557` reproduces the baseline; omit the flag for the current component.
- Confetti is omitted under Reduce Motion; the toast also skips its spring/blur. Hardware Reduce Motion and GPU/render-server cost have not been measured. Simulator app CPU and display-link intervals are **not** a physical-device FPS benchmark.


## 3. Progress chart entrance

**Description:** The progress chart appears with little visible entrance animation when opening exercise details.

**Video:** [03-chart-entrance.mp4](./SGym-visual-hiccups/03-chart-entrance.mp4) — source recording 00:25–00:34.

**Related files:**

- `ios-legacy/SGym/Features/ExerciseDetail/DetailView.swift`
- `ios-legacy/SGym/Components/ProgressChart/ProgressChartView.swift`
- `ios-legacy/SGym/Components/ProgressChart/ProgressChartBar.swift`

### Steps done to fix

- Reviewed clip 03: the chart arrives at full bar height immediately after the detail sheet. Traced `CurrentSessionDetailPage → DetailView → PreviousEntriesSection → ProgressChartView`; the reveal state was set in `onAppear`, before the first frame could render its hidden state.
- Start one cancellable 280 ms opacity/8-point entrance after initial layout. Keep bar segment geometry, labels, latest-entry anchoring, selection, and lazy bar identities stable; subsequent set edits do not replay the entrance. Reduce Motion reveals immediately.
- SGym Debug simulator build and `ExerciseDetailLoadingRegression` pass. Physical-device presentation timing and perceived smoothness remain to be checked; asynchronous history handoff is addressed separately in issue 9.


## 4. New set row animation

**Description:** The newly added set row’s appearance looks uneven or buggy as the existing rows shift to make room.

**Video:** [04-new-set-row-animation.mp4](./SGym-visual-hiccups/04-new-set-row-animation.mp4) — source recording 00:29–00:37.

**Related files:**

- `ios-legacy/SGym/Features/ExerciseDetail/CardRowDesignPreview.swift`
- `ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift`
- `ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainerActions.swift`

### Steps done to fix

- Reviewed clip 04: accepting the compact suggestion pauses before inserting the next row. Traced `SetRulerPicker.onCopy → acceptSuggestion → commitSuggestionAccept → commitRowMutation`. The ruler path inherited the legacy editor’s 280 ms collapse delay even though its header has no collapse effect.
- Commit ruler acceptance immediately. Keep the accepted UUID/editor alive and give every ruler row (including Add set) one insertion transition at the collection boundary. Removed the competing inner scale/side-slide transition; legacy text controls retain their collapse.
- Materialize and expand the Add set ghost in one insertion transaction, using the same layout response. Track expansion against all rendered row IDs so retired suggestions cannot leave an invisible editor expanded.
- Reject stale/duplicate acceptance callbacks. `SetRowInsertionRegression.py` passes immediate acceptance, repeated tap, and legacy cases; `SessionRulerEditingRegression.py` passes identity, ghost-row, metadata, and edit checks. SGym Debug simulator build passes. Device motion review remains outstanding.


## 5. Set row expansion transition

**Description:** Expanding a set row is not consistently smooth; the surrounding header/layout transition appears to pause.

**Video:** [05-row-expansion-transition.mp4](./SGym-visual-hiccups/05-row-expansion-transition.mp4) — source recording 00:31–00:40.

**Related files:**

- `ios-legacy/SGym/Features/ExerciseDetail/CardRowDesignPreview.swift`
- `ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift`
- `ios-legacy/SGym/Components/FitnessRuler/SetRulerPicker.swift`

### Steps done to fix

- Reviewed clip 05: the expanded rulers and the summary header settle on different timings. Traced `WorkoutRowsContainer.expandedRulerSetID → SetRulerPicker`; the layout used a bouncing 340 ms spring while the header used a separate 300 ms ease-in/out and blur/offset replacement.
- Use one shared, critically damped expansion animation for the container and picker. Keep both header labels mounted in a stable ZStack and crossfade them with the layout. Removed the header blur and compound ruler transform; invisible summary inputs are excluded from hit testing and accessibility.
- SGym Debug simulator build, `WorkoutRulerDraftRegression.py`, and `WorkoutRowsSaverRegression.py` pass. Editing still merges current metadata, flushes on collapse/disappearance/background, and retains ruler gesture settlement. Reduce Motion uses a short ease-out with opacity rather than bounce. Physical-device smoothness remains unmeasured.


## 6. Rapid set row removal

**Description:** Removing rows in quick succession feels sluggish or abrupt.

**Video:** [06-rapid-row-removal.mp4](./SGym-visual-hiccups/06-rapid-row-removal.mp4) — source recording 00:48–00:57.

**Related files:**

- `ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainer.swift`
- `ios-legacy/SGym/Components/WorkoutRows/WorkoutRowsContainerActions.swift`
- `ios-legacy/SGym/Features/ExerciseDetail/CardRowDesignPreview.swift`

### Steps done to fix

- Reviewed clip 06: successive removals alternate between animated shifts and abrupt snaps. Traced `SetRulerPicker.onRemove → delete → commitRowMutation`; operations inside 220 ms explicitly disabled every layout animation. Removing an expanded row also collapsed it in a separate state update first.
- Delete immediately and retarget the ruler layout with a non-bouncing spring (240 ms response, shortened to 180 ms for rapid taps). Keep one stable opacity removal transition and clear expansion only after the removed ID leaves the collection. No per-removal particle cleanup tasks are created for rulers. Reduce Motion commits layout without a spring.
- `SetRowRemovalRegression.py` passes eight rapid removals, immediate local mutation, stable surviving values/metadata, one remaining ghost, stale callbacks, and reduced-motion policy. Saver/draft regressions and SGym Debug simulator build pass. Persistence remains debounced and lifecycle-flushed; device frame pacing has not been measured.


## 7. Exercise detail swipe dismissal

**Description:** Dismissing exercise details with a downward swipe takes more effort than expected.

**Video:** [07-exercise-detail-dismissal.mp4](./SGym-visual-hiccups/07-exercise-detail-dismissal.mp4) — source recording 01:24–01:31.

**Related files:**

- `ios-legacy/SGym/Features/CurrentSession/Models/SessionExerciseDetailPresentation.swift`
- `ios-legacy/SGym/Features/CurrentSession/Views/NativeSessionExerciseSheet.swift`
- `ios-legacy/SGym/Features/CurrentSession/Views/CurrentSessionNavigationDetail.swift`

### Steps done to fix

- Reviewed clip 07: the first downward content drag makes little progress before dismissal. Traced `SessionExerciseDetailPresentation → SessionExerciseDetailPresenter → NativeSessionExerciseSheet → horizontal pager → vertical detail scroll`. The full-height native sheet had its grabber hidden, leaving nested scroll content as the apparent drag target.
- Expose UIKit’s native grabber as a dedicated dismissal target and enlarge Close to a 44-point target. UIKit continues to own interactive dismissal, scroll handoff, cancellation, and momentum; no global drag recognizer or custom threshold steals gestures from the rulers or chart.
- `python3 ios-legacy/scripts/RulerSheetDismissalRegression.py` runs the production sheet/ruler on the iPhone simulator and passes: idle dismissal, drag/momentum protection, post-gesture unlock, native grabber, full-height detent, and dismiss/reopen. SGym Debug simulator build passes. The amount of effort in a physical finger swipe is still a device-review limitation; native content-swipe thresholds are unchanged.


## 8. Bottom search bar overlaps exercise tiles

**Description:** The persistent Add/Search bar overlays the lower exercise tiles, obscuring some of their labels and content while browsing.

**Video:** [08-bottom-search-bar-overlap.mp4](./SGym-visual-hiccups/08-bottom-search-bar-overlap.mp4) — source recording 01:34–01:41.

**Related files:**

- `ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift`

### Steps done to fix

- Reviewed clip 08: tiles remain behind the floating Search bar while scrolling, even before reaching the bottom. Traced `CurrentSessionView → CurrentSessionSearchModifier → searchable(toolbar)`. The old 220-point content footer only protected the final row; UIKit extended the scroll viewport beneath its floating chrome.
- Reserve a small, Dynamic Type-scaled strip outside the scroll view so its bounds respect the native bottom safe area. Keep native search, keyboard avoidance, category scrolling, and a normal content footer. Completed sessions without Add/Search retain their layout.
- The production-view simulator probe reproduced a viewport bottom of 874 points with Search at 808. After the change the viewport ends at 772, above the glass bar; scrolling screenshots confirm tiles are clipped clear of Search. `VisualHiccupsRegression.py --inspect-scroll` asserts this geometry, and exercise-search/session checks pass. Landscape, very large text, and physical-device keyboard interaction remain manual-review limits.


## 9. Chart loading pop

**Description:** The chart displays loading placeholders, then replaces them with bars abruptly after the exercise detail opens.

**Video:** [09-chart-loading-pop.mp4](./SGym-visual-hiccups/09-chart-loading-pop.mp4) — source recording 01:39–01:48.

**Related files:**

- `ios-legacy/SGym/Components/ProgressChart/ExerciseProgressChartCard.swift`
- `ios-legacy/SGym/Components/ProgressChart/ProgressChartView.swift`
- `ios-legacy/SGym/Features/ExerciseDetail/DetailView.swift`
- `ios-legacy/SGym/Features/ExerciseDetail/PreviousEntriesSection.swift`

### Steps done to fix

- Reviewed clip 09: the history skeleton disappears, then chart content arrives abruptly. Traced both `PreviousEntriesSection` and `ExerciseProgressChartCard → remote progress → preferred axis → ProgressChartView` and its detached layout computation. The parent replaced its skeleton before layout was ready, and the chart briefly substituted a spinner; the initial axis could also change during entrance.
- Keep the chart mounted, with one static, accessible placeholder covering remote loading and background layout. Settle initial history/axis before revealing and crossfade the complete surface over 200 ms. Retain a 320-point chart/tooltip footprint and the last layout during later edits. Cancelled requests do not publish late chart data; Reduce Motion skips the entrance transforms and crossfade.
- `VisualHiccupsRegression.py --chart-loading` runs the real chart with delayed history, then a set addition and axis switch: loading, loaded, and edited heights are all 320 points. Loading/axis-policy regressions and SGym Debug simulator builds pass. Live-service timing, maximum text sizes, and hardware frame pacing remain unverified.


## 10. Possible content overlap with Dynamic Island

**Description:** While scrolling, the top of the body map appears to pass underneath the Dynamic Island/status area. This may be intentional edge-to-edge scrolling and needs confirmation.

**Video:** [10-possible-content-under-dynamic-island.mp4](./SGym-visual-hiccups/10-possible-content-under-dynamic-island.mp4) — source recording 01:37–01:41.

**Related files:**

- `ios-legacy/SGym/Features/CurrentSession/CurrentSessionView.swift`

### Steps done to fix


### Verification status

Reviewed clip 10 and traced the native `NavigationStack → ScrollView → SessionMuscleMapSection` path. The screen background ignores safe areas; the scroll view uses UIKit's normal extension beneath translucent navigation/status chrome. A production-view iPhone 18 Pro / iOS 27 fixture reproduced the map continuing behind the top chrome, with the Back control and status text still visible. This is consistent with native edge-to-edge scrolling. The simulator screenshot does not reproduce the recording's exact physical Dynamic Island occlusion, and no obscured interactive control was established. No top clipping/padding change was made; physical-device confirmation is outstanding.

## Validation record

- Reviewed all ten clips before editing; changes stay in the native app and its regression scripts. No dependency, package lockfile, backend, Expo, or web changes.
- SGym Debug scheme builds successfully with Xcode 27 beta, iPhone 18 Pro / iOS 27 simulator, including the widget target (`CODE_SIGNING_ALLOWED=NO`). No signed archive or device installation was attempted.
- Focused checks pass: session presentation; confetti cost/lifecycle; chart loading/axis policy; set insertion/removal; ruler editing/drafts/layout/sheet dismissal; workout-row saving/debounce; set identity and concurrent remote creation; partner editor; exercise search/suggestions/history cache; session lifecycle/duration/swipe removal/map scroll state; exercise-detail removal; toast lifecycle.
- Two broader checks fail on both original and current sources: `WorkoutInputAccessoryRegression.py` reports a 140-point vertical shift when paging the existing body map; `SessionEditInPlaceRegression` expects history-edit copy that is absent. One baseline accessory run also reported a stale Done draft (20 versus 22), which did not recur on the final current run. The pager and text-field/accessory source are byte-for-byte unchanged from `b28a557`; these failures remain outside the visual fixes.
- Repaired the existing ruler layout runner's missing input-bridge compilation dependencies; its real UIKit ruler initialization, idle callbacks, bounds, and accessibility lower-bound checks now pass.
- Full diff reviewed; `git diff --check` and the change-range whitespace check pass. Physical finger gestures, hardware Reduce Motion, VoiceOver navigation, largest text sizes, landscape/keyboard combinations, authenticated session/network timing, and device GPU/FPS still require follow-up on the intended hardware. Issue 10 remains inconclusive, with its fix steps empty.
