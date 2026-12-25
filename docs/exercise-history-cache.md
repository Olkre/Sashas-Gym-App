# Exercise history loading

The active session shares its account's `ExerciseHistoryCache` through `WorkoutSessionStore`. On opening an exercise, `PreviousEntriesSection` displays cached history and set suggestions before asking the shared cache to refresh. In-flight refreshes and preloads are deduplicated by exercise ID. A tap adopts a pending preload, protecting that request from queue cancellation. Older pages remain on demand and pagination is disabled while the first page refreshes.

## Bounds and scheduling

- First 30 completed exercise sessions per entry; lifetime PR/statistics remain server-provided.
- Fresh for 15 minutes; stale data remains usable offline for up to 30 days.
- At most 48 entries in memory and 4 MiB in the disk snapshot, with oldest-accessed entries evicted.
- Cache path is a hash of backend URL plus account ID, under the system caches directory. No tokens are persisted. Cache loss or corruption falls back to a network request.
- File I/O, cache encoding/decoding, and network history decoding run off the main actor.
- The queue starts after a one-second delay and issues at most one background request at a time, with 150 ms between candidates. It yields to foreground requests and stops on error.
- Current workout exercises go first, then up to three exercises per primary muscle category. Ranking uses the user's completed-session frequency over 90 days, then recency. Round-robin selection preserves category coverage under the 20-exercise global cap. Older backend/library snapshots fall back to recency.
- Preloading is never awaited by session startup. Pending background requests are cancelled on startup and saving; a newly scheduled preload waits for remote session creation. Background/inactive scene state disables scheduling until foregrounded.
- Completion, in-place history editing, and deletion invalidate affected exercise IDs and cancel old requests. Invalidations are persisted and cannot be undone by a late response or disk restore. Other-device changes become visible on revalidation.

## Backend

`sessions:getExerciseProgress` now starts with the authenticated user's completed sessions using `by_user_status_started_at`, then selects the requested exercise through `by_session_exercise`. It no longer scans other users' exercise history. The existing exercise-library query adds personal recent usage counts without another startup request.

This is not database-level pagination: lifetime PRs and totals still require scanning the user's own relevant sets. A future materialized summary/index would be needed to bound that work independently of the user's lifetime history. It must include mutation maintenance and historical-data backfilling; calculating lifetime totals from the first page would be incorrect.

Deploy the updated Convex functions to enable the backend improvements and frequency ranking. No schema migration is required. Client caching works against the previous backend using recency ranking.

## Validation

Run from the repository root:

```sh
swiftc -parse-as-library ios-legacy/SGym/Models/ExerciseHistoryCache.swift ios-legacy/SGym/Models/ExerciseHistoryPreloadPlanner.swift ios-legacy/scripts/ExerciseHistoryCacheRegression.swift -o /tmp/sgym-history-cache-regression
/tmp/sgym-history-cache-regression
node --disable-warning=ExperimentalWarning ios-legacy/scripts/ExerciseProgressQueryRegression.mjs
```

The cache regression exercises deduplication, persistence, expiry, offline retention, invalidation races, account separation, eviction, ranking, startup deferral and serial/cancellable preloads. The backend regression executes the real handler using an indexed fixture with 500 foreign sessions and verifies pagination, ownership, completed-only history, lifetime PRs and personal usage counts. It fails against the original query's cross-user scan.

Simulator build and existing exercise-loading, session-lifecycle, home-refresh and request-error regressions also pass. These checks do not measure real-account network latency or device frame timing. Device acceptance checks should compare cold and cached opens, relaunch/offline opens, and session startup while the preload queue is active.
