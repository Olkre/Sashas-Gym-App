# Native UIKit workout integration

SGym now uses FastGym's UIKit session list and exercise-control pages for an active solo workout. The UIKit root extends to the full screen; its navigation and bottom controls use UIKit safe-area insets rather than SwiftUI adding outer white bands. `CurrentSessionContainerView` remains the entry point. It retains authentication, presentation, restoration, settings, partner refresh, completion, summary, and failure/retry handling.

## Reused UI

The `FW` files are source adaptations of the corresponding files in `ios/FastGym/` (starting from commit `5ca46ce8`). Top-level types and UIKit extension names are prefixed to coexist with SGym's existing views. FastGym itself remains independent.

Reused behavior includes the searchable/filterable catalog, workout cards, weekly overview, UIKit exercise pager, strength rulers, timed editors, suggested sets, notes, copying/removing sets, progress charts, personal-record feedback, lazy muscle/leaderboard sections, create/edit exercise steps, and Metal particle dissolves. Shared SVG paths and existing SGym assets supply artwork. The body map respects the native profile's anatomy selection.

## State and persistence

`NativeWorkoutAdapter` is a view adapter. It projects `ExerciseHomeViewModel.workoutExercises` and `WorkoutSessionStore.storage(for:)` into the models expected by the copied controllers. Its disposable projection caches are invalidated on native publications and edits. They are never persisted, restored, reconciled with the server, or treated as another workout store.

- Adds/removals and set edits use `CurrentSessionContainerView`'s existing persistence callbacks. SGym retains its native remote IDs, write queue, retry policy, local draft cache, and Live Activity ownership.
- UI set/exercise IDs are native UUIDs, not remote IDs that change after insertion. Notes and remote references survive edits; copied sets receive a new UUID and no remote ID.
- Timed editors convert their minutes to native seconds at the boundary. Holds retain seconds and quality; cardio/activity retain distance/effort.
- Exercise Undo uses the existing `WorkoutSessionStore.exerciseRemoval` coordinator. Native completion and UIKit exit commit that same pending removal. Ruler edits flush on disappearance and before the app becomes inactive.
- Planned suggestions and suppression flags remain in native row storage. Accepting/rejecting consumes the native queue; resolving a plan does not silently enable contextual suggestions.
- History goes through `WorkoutSessionStore.loadProgress` and its existing history cache. Loaded benchmarks also update native row storage for summary/record consistency.
- Metadata, generation, and overview requests use SGym's existing `ConvexClient`, configured environment, and refreshed native auth token. The adapter allows only exercise creation/editing and icon-generation mutations. Session mutations cannot bypass native persistence.

No FastGym `GymStore`, sign-in, default account, keychain storage, bootstrap network subscription, session restoration, workout cache, or Live Activity controller is included. No Expo or Convex behavior changes are required.

## Retained native routes and gaps

Completed-session editing and summaries retain their existing SGym views. Linked-partner workouts retain the native Me/partner editor and invitation UI. Choosing **Legacy set controls** in session settings also selects the existing native session UI. The UIKit root does not introduce another home/account/library/Coach navigation stack.

The active UIKit page does not yet expose session photo controls, the in-workout plan-library picker, or SGym's alternative exercise-detail presentation styles. Existing native photo/plan/history routes remain available; linked workouts and completed edits use the existing native UI. The UIKit catalog currently omits the live “Others are doing” row. Backend metadata generation requires the corresponding functions already present on the selected Convex deployment.

## Cached workout launch

`AuthenticatedHomeView` selects its session route synchronously when the authenticated account has a valid workout draft. `ExerciseHomeViewModel` restores that snapshot before first rendering, and the existing FastGym-derived UIKit session and exercise pages display it through the native adapter. Authentication still restores separately; cached identity is display-only until credentials load.

The v3 draft key hashes both account ID and Convex deployment URL. Snapshots retain native exercise/set UUIDs, notes, break state, planned suggestions, dirty set IDs, and deletion tombstones. A snapshot is eligible for five hours after its last save, including a longer-running workout that was recently used; future/corrupt snapshots are ignored. Unowned v1/v2 drafts are deliberately not migrated into an account. After upgrading, the first launch restores the active workout from Convex and creates an owned snapshot; old unowned unsynced changes cannot be safely attributed.

Startup and foreground checks always query Convex, even when the cache is fresh. Offline errors retain the displayed draft. An ended/deleted session clears its owned draft and dismisses the session route; a replacement session adopts a new screen identity. Stale remote workouts are left untouched rather than automatically completed or deleted. Same-session reconciliation preserves UUIDs and the exercise pager, refreshes native row projections, and retains pending native edits/deletions. Existing native queues retry confirmed pending work. If edits or lifecycle changes occur while a query is running, that response is discarded; the next foreground check retries. Cancelled, superseded, signed-out, or other-account/backend responses cannot apply.

## Validation

Run from the repository root:

```sh
python3 ios-legacy/scripts/CachedWorkoutLaunchRegression.py
swift ios-legacy/scripts/SessionRestorePresentationRegression.swift
python3 ios-legacy/scripts/NativeUIKitWorkoutRegression.py
python3 ios-legacy/scripts/SessionSaveNavigationRegression.py
python3 ios-legacy/scripts/WorkoutRowsSaverRegression.py
python3 ios-legacy/scripts/PartnerSetEditorRegression.py
python3 ios-legacy/scripts/SessionExercisePagerRegression.py
swiftc -parse-as-library ios-legacy/SGym/Other/Workout/SessionExerciseRemovalUndo.swift ios-legacy/scripts/SessionExerciseRemovalUndoRegression.swift -o /tmp/sgym-native-undo
/tmp/sgym-native-undo
xcodebuild -project ios-legacy/SGym.xcodeproj -scheme SGym -destination 'platform=iOS Simulator,name=iPhone 18 Pro' CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build
```

The adapter regression compiles the production adapter, UI models, native exercise/set representations, and Undo wrapper against deterministic native-store interface fixtures. It checks UUID/remote-ID preservation, notes, copies/removals, timed unit conversion, resolved-plan suppression, native timer/start-time forwarding, old exercise-cache decoding, and rejection of direct session mutations. It does not sign in, contact Convex, or modify real workouts.

A simulator build verifies compilation, not device signing or measured frame pacing. Authenticated device checks are still required for relaunch/restoration, offline/retry behavior, foreground/background Live Activities, linked-session transitions, actual metadata generation, VoiceOver, and physical ruler/sheet gestures.

Validation on the implementation machine: the SGym Debug simulator scheme builds, and the adapter, save-navigation, row-saver, partner-editor, pager compilation, start/restore presentation, Undo, session-lifecycle and Live Activity lifecycle checks pass. The start-presentation fixture was updated to include its existing pending/failed-save state. No live Convex writes or device signing were exercised by these checks.

Cached-launch regression coverage compiles the production cache, eligibility policy, restore/check methods, and reconciliation method with isolated defaults and deterministic transport fixtures. It covers synchronous restoration, offline reconciliation, corrupt/stale/future snapshots, account/backend isolation, pending notes/deletions, stable IDs, ended/replaced workouts, in-flight edits/finish, superseded queries, and cancellation. Simulator smoke testing verifies an authenticated active workout opens on launch and survives relaunch; real-device cold-start timing, offline/reconnect and account-switch UI checks, remote completion/replacement from another installation, and Live Activity behavior remain manual checks.

An additional `SessionEditInPlaceRegression` run fails its old confirmation-copy assertion (`The workout stays in your history`). The same assertion fails against unchanged HEAD content; that historical-edit copy is outside this launch change.
