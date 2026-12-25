# Workout set synchronization

The iOS editor updates local values immediately. Metric writes wait until there have been no changes to that set for two seconds. Finishing the session waits for pending edits and writes meaningful dirty sets before completion.

Finishing a workout also drops exercises that have no logged set (planned rows or exercises that were only opened), together with any blank sets under them. `sessions:commitWorkoutSnapshot` with `complete`, `home:endSession` and the stale-session auto-end all call `dropExercisesWithoutLoggedSets` in [convex/sessions.ts](../convex/sessions.ts). Each participant of a shared workout has their own session and rows, so only the finishing session is touched, and a row keeps existing while it holds any logged set. A live workout keeps its planned rows. History and workout detail also hide such rows on workouts finished earlier (`getByIdWithSets`, `listMineSummaries`, Home recent sessions, iOS `WorkoutSession.historyExercises`, Android `WorkoutSession.historyExercises`); nothing is deleted from existing data.

The session reps/weight ruler holds live selections inside its row while dragging, decelerating, or using hold-to-drag precision. It sends one combined metric update to the workout container when the interaction settles. Preset and keyboard changes use a 300 ms row debounce. Closing, copying, accepting, removing, leaving the editor, or backgrounding flushes the draft. Commits merge changed metrics into the latest set so remote IDs, notes, and untouched metrics survive updates received during editing. The settings demo continues to bind directly to its local preview values.

Changing a suggested row's reps or weight automatically accepts it when that edit commits. The ruler keeps the same row identity and stays open, without the checkmark's collapse delay. Later edits update that accepted set rather than accepting it again. Unchanged values and note-only edits leave the suggestion pending.

Each local set keeps its UUID. `sessions:insertEmptySet` accepts an optional `clientSetId`, checks it through the `by_session_exercise_client_set` index, and returns `{ setId, order }`. Repeating the request with the same exercise and client key returns the existing row without increasing the set count. Existing Expo callers can omit the key and ignore the response.

The iOS view model shares one in-flight creation task per local UUID. Cancelling an obsolete metric save does not cancel creation or lose its returned identity. If the local row is removed while creation is running, the returned remote row is deleted. Remote IDs are assigned by UUID, never by the current row position. Only initial exercise creation bootstraps its pre-existing default rows using a captured local snapshot. Editor snapshots preserve remote IDs received after the editor loaded.

Deleting an already-removed remote row succeeds without decrementing the count again. Swift cancellation and URLSession cancellation do not raise background-sync alerts. Real non-transient failures still reach the session error handler.

Row-editor lifecycle flushes enqueue their parent save outside SwiftUI's current update pass. The native detail presenter also discards a detached hosting controller after an external UIKit dismissal so the next exercise tap can open it again.

## Fast Gym outbox recovery

Fast Gym (`ios/FastGym/`) journals workout writes in `WorkoutJournal` and replays them in order. A failure that is not a network error and not an explicit server rejection used to latch `workoutSyncError` and halt the queue until the person tapped Retry, which also blocked **Start**. The store now retries such a failure on its own with a growing delay (2 s doubling to 60 s, at most six automatic attempts per stall). Coming back online, returning to the foreground, **Retry** and **Retry sync** reset the failure count. Explicit rejections are still discarded together with the writes that depend on them.

`GymStore.startDecision` (see `WorkoutStartRecovery.swift`) tells Home what Start should do: continue the live workout, start one, wait for the connection, ask the person to sign in again, retry the connection, or explain that earlier changes are unsynced. `discardBlockedWorkoutWrite()` drops only the write at the head of the queue and the writes that depend on it, after the person confirms.

A workout created offline has a `local-<UUID>` id until `home:createSession` replays. Server functions that take a session, exercise or set id never receive a local id. `GymStore` swaps in the server id when it is known (`LocalIDGuard`), skips the by-id fetch and the partner-link check while it is not, and fails feature calls with a "still saving" message. The partner check runs again once the id is real.

Refresh tokens are single use. A refused or expired token ends the session once (`sessionRefused`) and shows a sign-in prompt. Transient refresh failures back off (`RefreshBackoff`) instead of being retried by every request.

## Validation

Run from the repository root:

```sh
python3 ios-legacy/scripts/SetSyncIdentityRegression.py
python3 ios-legacy/scripts/RemoteSetCreationRegression.py
python3 ios-legacy/scripts/SetSaveDebounceRegression.py
python3 ios-legacy/scripts/SessionRulerEditingRegression.py
python3 ios-legacy/scripts/WorkoutRulerDraftRegression.py
node ios-legacy/scripts/SetInsertIdempotencyRegression.mjs
```

`RulerSheetDismissalRegression.swift` is a simulator app fixture compiled with the production ruler and native sheet implementations. It checks idle callbacks, ruler gesture dismissal protection, and repeated reopening after programmatic UIKit dismissal.

The updated iOS client requires the new backend response and optional argument; deploy the backend before running the client against that environment. Existing clients remain compatible with the backend change.
