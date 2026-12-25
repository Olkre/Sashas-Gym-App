# Android / iOS feature alignment

Progress updated: November 15, 2026.

Scope: bring the four requested Android features into alignment with the iOS app (`ios/`). Implementation is in the native Android app and its existing shared Convex backend. Existing iOS changes were preserved.

| Feature | Progress | Implemented | Release checks remaining |
| --- | --- | --- | --- |
| Year in Training | Implemented | Settings entry, year-to-date totals, streaks, averages, four-week comparison, activity grid, monthly/weekday breakdowns, paginated session statistics and weighted muscle insights | Large text, TalkBack, dark-mode and offline acceptance |
| Exercise creation with AI | Implemented | Activation preservation and 0–100% sliders, muscle estimates, generated descriptions, draft/saved icon jobs, status/retry feedback, generated artwork and app-wide completion messages | Full editor generation/background/restart pass on a physical device |
| Coach attachments | Implemented | Screenshot/photo and text-file selection, on-device OCR, thumbnails, removable chips, reading/failure states, bounded messages, attachment-aware conversation storage and history | Large-file/error UI, physical-device lifecycle and accessibility pass |
| Others are doing | Implemented | First workout-catalog row from `sessions:recentExercisesFromOthers` (12 h, 12 items), hidden while searching or filtering, skips added exercises, avatars and "Sam · 5m ago" labels | Emulator check with another account's live workout |
| 1RM calculator | Implemented | Settings and Coach ⋮ menu entries, Epley estimate, rep-max table for 1–12 reps rounded to 2.5 kg / 5 lb, weight unit from Settings | Emulator, large-text and TalkBack pass |
| Exercise card leaderboard | Implemented | "Exercise Leaderboard" on the exercise page from `sessions:getExerciseOverview` (top 10), podium rank badges, "You" tag, reps @ weight in the chosen unit, other athletes open their profile | Emulator check with shared performances |
| Plan target queue | Implemented | Imported plans add exercises without sets; planned sets wait per exercise as the suggested row, logging or dismissing moves to the next, "Suggest sets" returns to history-based suggestions; re-importing skips covered sets; the queue stays on the device | Emulator pass for strength and timed exercises |
| Recent exercises on Home | Implemented | Twelve catalog-style cards with recency, "View all" (Exercises tab) and create buttons | Emulator visual pass |
| Home / Coach / Profile tabs | Implemented | Three tabs like iOS, profile photo on the Profile tab; Exercises, History & Plans and Community open from Home's menu and section buttons and from Profile | Back-stack and large-text pass on a device |
| Profile layout | Implemented | iOS section order and wording: header with Edit, private profile, training rows, Exercises, Community, Preferences, Advanced, Legal, Account, Danger zone; Data & Privacy Policy screen | TalkBack pass |
| Body weight | Implemented | Home card, tracker with latest value, weekly-average comparison, 30D/90D/All chart, log dialog with date, delete per entry, lb/kg | Log and delete on a development account; deploy `home:deleteWeightEntry` |
| Workout together | Implemented | Mutual-follower selection, immediate linking, unlink confirmation, You/Partner editor, partner history, set add/edit/copy/delete/notes, safe merge with the owner's offline snapshot | Two-device UI acceptance, background/reconnect and accessibility pass; production backend deployment |

“Implemented” describes the code and checks below. It does not mean every release acceptance check has been completed.

## 1. Year in Training

- [x] Reuse the timezone-aware owner calendar and add Settings → Year in training.
- [x] Calculate dated totals, active days, year-best/current streaks, weekly/monthly averages and the last four weeks versus the four before.
- [x] Render a contribution grid with month labels and visible empty-day cells; open it at the most recent weeks.
- [x] Add monthly and weekday breakdowns with empty, loading and error states.
- [x] Page owned completed history in batches of 100, stopping at the year boundary or 800 workouts. Deduplicate IDs and show a partial-data notice at the cap.
- [x] Show total sets, sets/workout, usual start hour, total/average duration and hours/week. Only durations from 5 minutes through 5 hours contribute to time statistics.
- [x] Show favorite, neglected and growing body-map regions, weighted by exercise activation. Growth requires at least eight weighted sets in the preceding eight-week window.
- [x] Resolve leap-year coverage locally: complete paginated history supplies all calendar days, including January 1 on day 366. The shared rolling calendar retains its existing 365-day maximum. Incomplete history remains labeled.
- [x] Refresh history when the live calendar changes; leave pending workout writes untouched.
- [x] Verify year/date filtering, leap day, streak gaps, multiple workouts per day, trend-window boundaries, duration filtering, activation weighting and timezone behavior with deterministic tests.
- [x] Emulator: opened the page and inspected totals, session duration/sets and muscle insights using a temporary development account.
- [ ] Finish large-text, TalkBack, dark-mode and offline/error acceptance.

The best streak is labeled “this year”; the current streak may cross New Year. The page reads only the authenticated owner's history.

## 2. Exercise creation with AI

- [x] Extend editor input and write arguments with independent activation percentages. Existing edits preserve stored values instead of resetting them to 100%.
- [x] Add 0–100% sliders and preserve explicit zero values. Deselecting a muscle removes it from the submitted activation list.
- [x] Connect `exerciseEstimation:estimateMuscleActivations` and `exerciseDescriptions:generate` with progress, errors and protection against responses replacing newer edits.
- [x] Connect `exerciseIcons:startDraft` / `draftState` for unsaved exercises and `exerciseIcons:start` / `list` / `acknowledge` for saved exercises. Generation remains server-side and respects existing limits.
- [x] Adopt the generated draft token on creation. Follow running saved jobs when reopening the editor; show completed saved jobs in the app after backgrounding or reopening.
- [x] Preserve server-generated icons on ordinary edits; explicitly selected manual icons now save correctly. Newer manual selections are protected against incoming generation results.
- [x] Test activation round trips, zero values, manual icon saving, unchanged icon preservation, stale description/estimate responses and draft token adoption.
- [x] Development service checks: generated a description, estimated muscle activations and completed a draft icon job successfully.
- [x] Emulator: opened the new-exercise editor, selected a muscle and verified its activation slider. Canceling did not create an exercise.
- [ ] Finish the editor's device pass: failed generation, changed name/type during generation, app restart and background saved-icon completion.

Saved exercises must save name/type changes before starting icon generation, so the generated subject matches the persisted exercise. Draft exercises wait for icon generation to finish before Save. Closing a draft never creates a catalog exercise.

## 3. Coach attachments

- [x] Match iOS's text-only contract: photos/screenshots are read on device; only extracted text is sent to Coach.
- [x] Use system photo/document pickers, with access limited to selected items.
- [x] Add bundled Latin-script ML Kit OCR, bounded image decoding and row grouping that keeps table columns together. The model is immediately available without a first-use model download; see [Google's Android integration guide](https://developers.google.com/ml-kit/vision/text-recognition/v2/android).
- [x] Read text/CSV/Markdown/JSON files away from the UI thread, with a 1 MB input cap and binary-file rejection.
- [x] Add screenshot thumbnails, names, reading/failure status and removal. Limit the composer to four attachments and prevent sending while any item is unreadable or still loading.
- [x] Allow readable attachment-only messages. Budget typed text, filenames, headers and separators beneath 15,800 characters; show a shortening warning and reject oversized typed messages.
- [x] Persist attachment names and extracted text with backward-compatible message defaults. Show filenames in user bubbles and include extracted text in follow-up history requests.
- [x] Clear active conversation/attachment state on account change; keep an older stream from updating a newly opened chat.
- [x] Test payload bounds, old-chat decoding, extracted-text persistence, empty/failed attachments, table ordering, account switching and chat replacement during streaming.
- [x] Emulator: selected a screenshot and CSV, confirmed both were read and sent them in a Coach request.
- [ ] Finish physical-device lifecycle, error/large-file and accessibility checks.

Thumbnails are composer-only; saved chats retain text and names, not media bytes or permanent access to the original files. OCR currently uses the bundled Latin-script recognizer.

## 4. Workout together

- [x] Add typed partner state, mutual candidates and wrappers for the existing authenticated invite/link, exercise, set and partner-history APIs.
- [x] Add workout menu → Workout together / Manage workout partner, with profile identity and confirmed unlinking. Follow iOS's immediate mutual-follower link flow; invite codes are not needed for parity with that flow.
- [x] Wait for the owner's draft to sync and acquire a server session ID before inviting or preparing a linked exercise.
- [x] Add the You/Partner switch to the existing exercise pager, reusing its set editor and loading the partner's history only when requested.
- [x] Keep partner edits connected-only and outside the owner's Room draft and WorkManager queue. Send field baselines for updates and stable client keys for new-set retries. Send explicit server IDs for removals.
- [x] Disable partner editing during a save or unresolved error, refresh failed link state and return to You when the partner is no longer active or access disappears.
- [x] Add optional `baseExercises` to `sessions:commitWorkoutSnapshot`. The backend merges only changed fields and preserves partner-added rows. Explicit local deletions remain deletions; stale snapshots do not resurrect remotely deleted sets.
- [x] Persist the acknowledged exercise baseline and observe clean owned server snapshots. Pending local edits retain their baseline until synced. Serialize sync calls so UI preparation and WorkManager cannot race each other.
- [x] Keep preexisting clients' snapshot contract when the optional baseline is omitted. Preserve ownership validation, including rejection of forged set/exercise references.
- [x] Run pure merge and production-handler regressions for simultaneous field edits, partner-added sets/exercises, explicit deletion, remote deletion, retry deduplication, unauthorized references, and unlink/block/unfollow revocation.
- [x] Run a live two-account development-backend check: invite, record partner sets, preserve concurrent edits, retry, unlink, verify revoked writes and complete the owned workout.
- [x] Emulator: selected the mutual follower, linked, switched to the partner editor, recorded an eight-rep set and unlinked. Backend verification confirmed one partner set and zero owner sets.
- [ ] Finish two-device UI acceptance, including partner notes, account changes, background/reconnect, unlinking and separately retained workouts.
- [ ] Deploy the updated backend to production **before distributing this Android build**. Development deployment has passed; production was not deployed by this work.

The merge covers exercises, sets and notes. Simultaneous workout start-time edits retain the existing behavior. Older cached drafts without a baseline establish one on their next successful sync.

## Validation and progress log

- Initial slice: implemented the calendar-based yearly page and navigation, then added session and muscle statistics.
- Implemented AI exercise editing and Coach attachments, then added the linked-workout UI and safe owned-snapshot merge.
- Added a one-line fix for an invalid `@Composable` annotation on the Home metric enum so the whole app could compile; the surrounding Home design changes were preserved.
- Passed Android full unit tests and debug/release builds. Added later focused tests for editor state, Coach account isolation and streaming cancellation; final validation results are recorded below.
- Passed backend TypeScript checks and `convex dev --once --typecheck enable` against the configured **development** deployment. Generated API types were regenerated by the CLI.
- Passed `node scripts/WorkoutSnapshotMergeRegression.mjs` and the expanded `node scripts/regression/SessionInviteRegression.mjs`.
- Passed live development checks for the linked-workout merge and AI generation.
- Emulator checks use a separate `space.sgym.parity.debug` installation and temporary development accounts. The existing installed app and its production workouts are untouched.
- Final validation: **100 unit tests passed** with zero failures/errors; `testDebugUnitTest :core:model:test :app:assembleRelease` passed after the final code changes. Separate development-target debug builds also passed.
- Passed `git diff --check` and inspected the changes. Visual QA verified the corrected activity grid and activation slider; the screenshot-plus-CSV Coach request successfully summarized both attachments.
- Added a partner identity decoding regression covering the current `userId` field and the older `id` shape. Added baseline serialization tests for restarts and older cached drafts.
- Temporary-data cleanup: both development accounts and their workouts, the draft icon job, test app installation and emulator test files were removed. The existing production app was preserved.

- November 15: switched the shell to Home / Coach / Profile, rebuilt Settings as the iOS Profile, and added body weight and the policy screen. `testDebugUnitTest :core:model:test :app:assembleRelease` passed. Emulator (guest account, read-only): checked the three tabs, Home body weight card, tracker, Profile sections, and History and Exercises opened from Home and Profile. Logging and deleting a measurement were not exercised, to avoid writing to a shared account.

Useful commands:

```sh
cd android
./gradlew testDebugUnitTest :core:model:test :app:assembleRelease
```

```sh
npx tsc -p convex/tsconfig.json --noEmit
node scripts/WorkoutSnapshotMergeRegression.mjs
node scripts/regression/SessionInviteRegression.mjs
npx convex dev --once --typecheck enable
```
