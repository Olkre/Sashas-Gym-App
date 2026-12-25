# Current Session performance

This document records the native iOS implementation of the supplied optimization roadmap. It does not claim a measured 120 FPS; simulator checks verify behavior, while GPU frame timing requires profiling on a physical device.

## Interaction stalls (October 14, 2026)

Catalog sorting parsed timestamps inside its comparison closure. Sorting a fixture
of 200 cards and 200 exercises visited the date getters 14,240 times and took about
3.28 seconds locally. The card path also constructed ISO8601 formatters on every
comparison. These synchronous sorts run on the main actor when catalog snapshots
refresh, so their work can block scrolling and set controls.

Both sorts now prepare each item's date once and retain their existing date/name
ordering. Card formatters are reused; Recently Used category ordering prepares each
category's newest date before comparing groups. Library and category recommendation
scoring also reuse each candidate's parsed date. The same sorting fixture now visits
the getters 400 times and took about 41 ms. This is a fixture measurement, not a
full-screen or physical-device latency measurement.

Ordinary session taps previously incremented a root-level confirmation reset token,
even when End Session was not awaiting confirmation. A SwiftUI fixture replaying the
production handlers reproduced 12 root rebuilds for 12 taps. The existing
`SessionEndConfirmation` model now owns confirmation state and ignores button frame
changes for observation; only the control strip reads confirmation state while
rendering. The fixture now reports zero root rebuilds for the same taps. It also
checks scrolling, confirmation cancellation, and resetting on return from summary.
Plain vertical scrolling produced zero root rebuilds in both fixture versions;
the frame bookkeeping change is not evidence of a vertical-scroll FPS improvement.

The body-map/goals pager interpolates from the 220-point map to the measured
weekly-target height using horizontal scroll progress. Dragging, reversing,
cancelling, and settling all drive the same height; there is no separate
mid-swipe height animation. `SessionOverviewPager` owns scroll position and
per-frame progress and receives the map and goals as view values, keeping content construction outside
the progress update path. Page selection and its haptic still change only when
crossing halfway. Reduce Motion uses the selected page height without continuous
resizing. The viewport remains clipped, and overscroll clamps the interpolation.

The simulator regression checks intermediate heights in both directions,
reversals, shorter goals, changed content heights, overscroll, Reduce Motion,
and a bound on map-body updates during a swipe. It exercises the production
pager with lightweight map and goal fixtures; it does not measure device FPS.

Focused checks:

- `python3 ios-legacy/scripts/SessionCatalogSortingRegression.py`: executes production sort
  implementations, bounds date reads, and verifies ordinary/fractional, invalid,
  missing, and equal timestamp ordering.
- `python3 ios-legacy/scripts/SessionCatalogCacheRegression.py`: catalog warming, cache
  invalidation, search, recommendation ordering, and Recently Used category ordering.
- `python3 ios-legacy/scripts/SessionInteractionPerformanceRegression.py`: simulator replay
  of production geometry, outside-tap, and summary reset handlers with root body
  update counts. `--baseline` uses Git HEAD for comparison without editing files.
- `python3 ios-legacy/scripts/WorkoutInputAccessoryRegression.py`: production pager layout
  and keyboard bridge. Add `--reduce-motion-pager` to exercise the production
  reduced-motion branch with its read-only environment input substituted in the
  fixture. Run simulator apps serially so another harness cannot take focus while
  input checks run.
- `python3 ios-legacy/scripts/WorkoutRulerDraftRegression.py`,
  `python3 ios-legacy/scripts/SessionRulerEditingRegression.py`, and
  `python3 ios-legacy/scripts/WorkoutRowsSaverRegression.py`: rapid edits, identity/notes,
  settlement, lifecycle flushes, and reverted pending saves.

## Dock rendering

Replaced per-tile and per-heading `SessionExerciseBottomBlur` Metal modifiers with one viewport-sized `UIVisualEffectView` behind the floating dock. Its alpha mask ramps from transparent to opaque over 161 points; a separate 25% background fade remains. The backdrop ignores touches and accessibility and uses an opaque background for Reduce Transparency. Its overlay is attached after the content clearance padding so the blur extends to the physical screen bottom, including the home-indicator area.

This is the native material blur blended progressively into the viewport, not the previous continuously varying 31-point Gaussian radius. A SwiftUI shader overlay cannot sample sibling views. The Labs shader and its controls remain available. The production catalog is neither duplicated nor captured into snapshots, and its long horizontal rows no longer create shader surfaces.

## Pager virtualization (already implemented)

The current page and immediate neighbors are prepared before a gesture. Other scopes have lightweight view placeholders; their card data is warmed separately, so virtualization does not defer catalog calculations until a swipe lands. Fast flings settle on one prepared neighbor. Continuous progress updates the chip control; selection and pager height commit after settling. Page measurements are still necessary because the catalog shares the session's outer vertical scroll view. The height is stable during horizontal paging rather than fixed to an arbitrary container size that could clip results.

## Chip row scrolling

The session's bottom filter row scrolls horizontally when swiping outside the
glass indicator. The indicator remains draggable: hold and drag it across chips,
then release to select a category; holding near an edge scrolls the row. Browsing
outside the indicator leaves the category unchanged; tapping a chip selects it.
Re-rendering or laying out the same page preserves the manual
scroll offset. Changing the category, swiping the exercise pages, changing filter
mode, or resizing still brings the selected chip into view. The Muscle Pills Labs
demo retains its draggable capsule and edge-hold scrolling.

`python3 ios-legacy/scripts/MusclePillInteractionRegression.py` checks session gesture
configuration, retained manual offsets in both directions, unchanged selection
while browsing, session indicator dragging and release selection, tap selection,
continuous page following, and the Labs gestures.
The standalone Glass checks demo anchors its chip row eight points above the
bottom safe area so it can be inspected above the home indicator.

## Shared icon preferences

`AuthenticatedAppView` reads the custom activity color once through `SessionExerciseIconColorProvider`. `SessionExerciseIcon` consumes the environment value, so the catalog, recommendations, session cards, and presented details no longer each own an `@AppStorage` observer. The provider covers the app tree to preserve theme updates on screens outside Current Session; standalone previews use the default environment color. SwiftUI continues to load named assets through its existing asset catalog.

## Session rows and sizing — rolled back

The attempted `LazyVStack` and custom swipe gesture have been removed. The simultaneous drag competed with the exercise card's navigation button: a swipe could open details instead of revealing Delete. Direction-policy tests did not cover that UIKit/SwiftUI gesture arbitration, so their passing result did not establish correct swipe behavior.

Editable session rows again use the original native `List` and `.onDelete(perform: removeSessionCards)`. System gesture handling distinguishes a tap that opens details from a swipe that reveals deletion actions. The disabled inner scroll view and guarded row-height measurements are restored to preserve the outer session scroll and wrapped summaries. Local storage cleanup, persistence, and detail index adjustment remain on the existing removal path.

The catalog cache, debounced search, dock backdrop, shared icon preferences, and pager virtualization remain in place. Replacing the List requires a real gesture regression covering swipe-versus-navigation before attempting that optimization again.

## Cached catalog, recommendations, and search

`SessionCatalogSource` prepares card identities, exercise lookups, used muscle groups, and normalized search documents once per data revision. The view renders stored `SessionCatalogPageSnapshot` values instead of calling grouping, fuzzy search, and recommendation scoring from its body. Refresh tasks prioritize the current scope and its neighbors, then warm every remaining scope, yielding between page calculations. Consecutive swipes therefore reuse prepared category data instead of starting grouping and recommendation scoring only after selection changes. On same-account data updates, existing cards remain visible until their replacement snapshot is ready; account changes clear all prior-owner pages.

Cache inputs include exercise metadata (not just IDs), current card order and identity, workout history, weekly target progress, peer names/avatars/counts, sort preference, and account identity. Recommendation scores are cached independently of the query. Search edits do not rerun scoring; edits to session membership, history, or targets invalidate it. The existing recommendation engine and group ordering remain the source of truth.

Nonempty search waits 100 ms before filtering; clearing search refreshes immediately. SwiftUI cancels the previous task, and cancellation checks prevent it from publishing an obsolete result. Names and query tokens are normalized once per revision/filter pass, preserving substring, compact-name, reordered-word, and typo matching. Highlights cache their attributed string by title/query and skip attribution entirely for an empty query. While filtering is pending, existing results retain their matching highlight query.

The domain helpers remain main-actor-isolated. These asynchronous tasks move calculations out of render evaluation, reuse results, and yield between scopes; they do not claim off-main-thread scoring. Changing that isolation safely is separate work. Cache freshness is data-driven; scores do not continuously age while an otherwise unchanged screen remains open.

## Validation

Verified on October 9, 2026: the SGym Debug simulator build, catalog rendering, pager interaction, cache/search, swipe removal, and exercise detail removal regressions passed. The pager harness built two pages initially and built no catalog content during its 24 sampled adjacent-swipe frames. Cache tests instrument calls in the extracted refresh method while running the production grouping and recommendation algorithms; unchanged requests and search edits avoided the corresponding extra calculations.

- `python3 ios-legacy/scripts/MusclePillInteractionRegression.py`: chip taps, rapid taps, continuous progress, height stability, and no catalog builds during the sampled adjacent swipe.
- `python3 ios-legacy/scripts/SessionExerciseCatalogRegression.py`: visible cards across short and long horizontal categories.
- `swiftc -parse-as-library ios-legacy/scripts/SessionSwipeRemoveRegression.swift -o /tmp/sgym-swipe-removal-regression && /tmp/sgym-swipe-removal-regression`: source integration check for native deletion actions, row sizing, persistence, and the absence of a competing custom drag. This is not a synthesized touch test.
- `python3 ios-legacy/scripts/SessionCatalogCacheRegression.py`: runs the production source, grouping and scoring engine, and extracted production refresh task with fixture data. Extracts both the production request policy and refresh task. Checks all-category warming, cache reuse when selecting an unvisited category, retained cards during same-owner refreshes, canceled searches, unchanged-request reuse, search/scoring separation, recommendation ordering, removal, metadata edits, ownership, targets, and history invalidation.
- `swiftc -parse-as-library ios-legacy/SGym/Other/Workout/ExerciseSearchMatcher.swift ios-legacy/scripts/ExerciseSearchRegression.swift -o /tmp/sgym-search-regression && /tmp/sgym-search-regression`: fuzzy search and original-name highlight ranges, including the prepared matching path.
- Build the `SGym` scheme for the iPhone simulator with Xcode.

Use Instruments on a physical ProMotion device to compare animation hitches and render time with a populated library, both appearances, Dynamic Type, and Reduce Transparency. Simulator results do not establish GPU performance on hardware.

## FastGym UIKit ports (November 2, 2026)

Native SGym now uses two rendering approaches from `ios/` while retaining
SGym's authentication, workout stores, partner editing, timers, history loading,
and persistence callbacks. FastGym's standalone account and networking code is
not included.

`SessionExercisePager` uses `UIPageViewController` and reusable SwiftUI hosting
controllers keyed by card ID. Only the current editor and immediate neighbors
are retained in the preparation cache. Adjacent editor layout is warmed before
swiping and reused until the viewport size changes. Adding an exercise no longer
recreates the entire pager through `.id(count)`. UIKit handles page motion;
SwiftUI receives settled selection and changes to the highlighted page, rather
than per-frame offsets. Neighbor effects stay paused, as do all page effects
during transitions. Dot jumps are immediate and a dot selected during a swipe
wins after settlement. Environment values are forwarded into the hosted editors.

`ProgressChartBar` uses FastGym's `CAShapeLayer`/`UILabel` column rendering instead
of nested SwiftUI segment and label stacks. SGym's `ProgressChartLayout` still
supplies ordering, heights, current sets, and record markers. Its existing chart
scrolling, older-history loading, axis controls, selection, and tooltips remain
in place. Each column compares its model, metric style, and resolved colors
before rendering. Repeated unchanged inputs leave its layers and labels intact;
changed inputs and viewport sizes redraw without implicit layer animation.
SwiftUI retains the accessible button, date label, and selection feedback.

Validation commands (macOS with Xcode; simulator commands need a booted iPhone):

```sh
python3 ios-legacy/scripts/SessionExercisePagerRegression.py --simulator
python3 ios-legacy/scripts/ProgressChartColumnRegression.py
python3 ios-legacy/scripts/WorkoutRowsSaverRegression.py
python3 ios-legacy/scripts/SessionRulerAddSetRegression.py
python3 ios-legacy/scripts/PartnerSetEditorRegression.py
```

The pager harness runs production controller/data-source/delegate code with
lightweight page probes. It covers prepared neighbors, stable view identity,
environment forwarding, effect pausing, threshold-only progress publications,
canceled transitions, dot selection during a swipe, additions, same-count
replacement, reorder, and empty/removal handling. Native animated transitions
are replayed through UIKit; this is not an automated physical finger gesture or
a benchmark of the full workout editor. The chart harness checks layer/label
identity across 100 unchanged updates, changed live sets and axes, trophies,
timed labels, resizing, empty content, and a real SwiftUI-hosted dark chart.
Use `--screenshot /tmp/sgym-chart.png` to export that fixture for visual review.

These checks establish integration and avoided reconstruction, not a measured
frame-rate, memory, or battery gain. Compare Release builds on the same physical
iPhone with identical workouts in Instruments before quantifying the benefit.
Include long workouts, keyboard editing, quick reversals, sheet dismissal,
Reduce Motion, and repeated opening/closing when profiling.

## Set editor and workout features (November 2, 2026)

Strength sessions now use reusable UIKit set headers and ruler cards adapted from
FastGym. They reuse SGym's existing `FitnessValueRulerView`, keyboard accessory,
`WorkoutRulerDraftEditor`, set identities, notes, planned/contextual suggestions,
record policy, and saver. A collapsed row does not allocate its ruler cards until
first expansion; subsequent expansion reuses them. Scrubbing updates native
labels and history markers, publishing the final values to SwiftUI at settlement.
Copy, removal, backgrounding, and teardown flush pending edits. The legacy editor
and the standalone ruler Labs demo remain available.

Removing an exercise from either the session list or its detail offers Undo for
five seconds. The card is hidden immediately while its stored sets remain intact.
Undo restores its ID and position without a deletion write. Another removal,
backgrounding, leaving the workout, or finishing commits the pending action.
Finish commits before the session-store flush and summary snapshot. After commit,
the existing view-model synchronization and error reporting handle persistence;
this is a local Undo window, not server-side recovery after a deletion succeeds.

Strength progress charts add an estimated 1RM axis using FastGym's Epley formula
(load × (1 + reps / 30), with a single rep using its actual load). Each session
shows its best estimate and the tooltip identifies the source set. Zero-load,
invalid, and nonpositive-rep sets do not produce an estimate. Timed activities
retain Time/Effort axes. The 1RM marker uses the first displayed session achieving
the best estimate, independently of the existing load/rep record policy.

Previous performances start at ten rows and expand ten at a time. After the
loaded rows are exhausted, Show more requests the next thirty sessions through
the existing authenticated history API, preserving the linked participant when
applicable. Results are deduplicated by session ID; stale responses after a
participant change or departure are ignored; pending requests are canceled on
departure or an auth-token change. A failed page keeps existing rows
and offers retry through Show more.

Additional validation:

```sh
python3 ios-legacy/scripts/NativeWorkoutSetRowRegression.py
python3 ios-legacy/scripts/ProgressChartColumnRegression.py
python3 ios-legacy/scripts/ExerciseHistoryPagingRegression.py
python3 ios-legacy/scripts/WorkoutRulerDraftRegression.py
python3 ios-legacy/scripts/SessionRulerEditingRegression.py
python3 ios-legacy/scripts/SessionRulerAddSetRegression.py
python3 ios-legacy/scripts/PartnerSetEditorRegression.py
python3 ios-legacy/scripts/BestRepsAtWeightRegression.py
python3 ios-legacy/scripts/PRToastRegression.py
swiftc -parse-as-library ios-legacy/SGym/Other/Workout/SessionExerciseRemovalUndo.swift ios-legacy/scripts/SessionExerciseRemovalUndoRegression.swift -o /tmp/sgym-exercise-undo
/tmp/sgym-exercise-undo
```

The native-row harness checks that 100 gesture steps publish once at settlement,
reuses actual ruler instances, exercises keyboard decimals/limits and SGym's
accessory, verifies read-only editing and departure flushes, and renders the real
SwiftUI bridge through collapsed-value focus and expansion/collapse. The chart
harness additionally covers the 1RM formula, single-column layout, timed-axis
exclusion, and history-page merging. The paging harness runs the production
paging action with delayed reads to check participant routing, cancellation,
stale responses, mismatched exercises, failure retention, and retry. These remain correctness/reconstruction
checks rather than a physical-device frame-time benchmark.

`SessionRulerRecordsRegression.py` fails its banner-reset expectation at generated
fixture line 303. The same failure reproduces with its production input files
read entirely from Git HEAD; those record-policy files were not changed by this
port. Other focused record/toast checks pass. Physical-device Instruments runs
and live server pagination were not exercised by these offline fixtures.
