# SGym for Android

Native Android app in Kotlin and Jetpack Compose on the shared Convex backend. It covers the core of the iOS app: sign in, log a workout set by set (offline-first), browse and search exercises with your progress, history with reopen/repeat/delete, a home dashboard, custom exercises and account settings.

## Requirements

- JDK 17+ (Android Studio's bundled JBR works).
- Android SDK with platform 37. Android Studio writes `local.properties` with `sdk.dir`; on the command line, set `ANDROID_HOME`.
- Gradle comes from the wrapper (9.6).

## Common commands

Run these from `android/`:

```sh
./gradlew :app:installDebug                 # debug build on a connected device/emulator
./gradlew testDebugUnitTest :core:model:test # unit tests
./gradlew :app:assembleRelease              # R8-minified release APK (upload-key signed if keystore.properties exists)
./gradlew :app:generateReleaseBaselineProfile  # regenerate the baseline profile (see below)
```

## Modules

| Module | Purpose |
| --- | --- |
| `app` | Application, `MainActivity`, the tab shell (`SGymApp`) with the same Home, Coach and Profile tabs as iOS and one Navigation 3 back stack per tab, R8 and baseline profile config. |
| `feature:auth` | Welcome carousel, Google and Apple sign-in, email sign-in and account creation, and guest access. |
| `feature:home` | Dashboard: start/resume workout, this week and streak, body map, body weight card, community activity, recent exercises and previous sessions. The menu button opens history and plans, exercises and community. |
| `feature:workout` | Live workout: exercises, sets, rest timer, finish/discard, exercise picker. |
| `feature:exercises` | Exercise library with search and categories (opened from Home and Profile), exercise detail with progress, create/edit exercise. |
| `feature:history` | Workout history and plans (opened from Home), session detail (continue, repeat, delete with a 5 s Undo snackbar like iOS). |
| `feature:settings` | The Profile tab, in the iOS order: photo, name and private profile; year in training, body weight, 1000 club and 1RM; exercises and community; preferences; advanced (iOS `ProfileViewController`); Data & Privacy Policy; sign out; delete account. |
| `core:data` | Repositories over Convex, the workout sync worker, settings. Wire DTOs live in `core/data/.../wire`. |
| `core:database` | Room: cached exercise catalog and the in-progress workout. Schemas exported to `core/database/schemas`. |
| `core:convex` | Convex client setup, deployment URL, Convex Auth token handling and storage. |
| `core:model` | Pure Kotlin models, exercise search (ported from iOS `ExerciseSearchMatcher`), units. |
| `core:designsystem` | `SGymTheme` and shared Compose pieces (state messages, exercise row). |
| `baselineprofile` | Baseline profile generator and startup macrobenchmark. |
| `build-logic` | Convention plugins (`sgym.android.application`, `.library`, `.compose`, `.feature`, `sgym.hilt`, `sgym.jvm.library`). |

Dependency direction: `app → feature:* → core:*`. Features never depend on each other; the app wires their nav entries together in `SGymNavHost`.

## Stack and conventions

- **Versions** live only in `gradle/libs.versions.toml`, including SDK levels. Modules use catalog aliases and the `projects.` type-safe accessors.
- **Kotlin**: AGP 9's built-in Kotlin. Do not apply `org.jetbrains.kotlin.android`. The Kotlin version in the catalog also sets the Compose compiler version.
- **DI**: Hilt with KSP (no kapt). ViewModels with arguments use assisted injection (see `SessionDetailViewModel`).
- **Navigation**: Navigation 3 with `@Serializable` `NavKey` routes. Each feature exposes an `EntryProviderScope<NavKey>.xxxEntries()` extension.
- **State**: ViewModels expose `StateFlow` built with `stateIn(WhileSubscribed(5_000))`; screens collect with `collectAsStateWithLifecycle()` and split into a stateful `Screen` and a stateless `Content` for previews and tests.
- **Release**: `isMinifyEnabled` + `isShrinkResources` with `proguard-android-optimize.txt`. Libraries ship their own keep rules; keep `app/proguard-rules.pro` near empty. Release builds are signed with the Play upload key when `android/keystore.properties` exists (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`; never committed), and with the debug key otherwise. `-Psgym.versionCode=N` sets the version code (default 1).
- **Play uploads**: the manual **Android to Play (internal)** workflow (`.github/workflows/android-play-internal.yml`) runs on the self-hosted Linux runner (or a self-hosted Mac, picked when you start it; the machine needs JDK 17 or newer and Ruby 3), builds a signed bundle and uploads it to the internal track with `bundle exec fastlane android internal`. It picks one past the highest version code on Play unless you give one. Secrets: `PLAY_SERVICE_ACCOUNT_JSON` (the Play service account's JSON key), `ANDROID_UPLOAD_KEYSTORE_BASE64` (`upload-keystore.jks`, the key registered with Play, valid for uploads from 2026-11-30 04:14 UTC; `base64 -i upload-keystore.jks` on macOS, `base64 -w0 upload-keystore.jks` on Linux), `ANDROID_UPLOAD_KEYSTORE_PASSWORD`, `ANDROID_UPLOAD_KEY_ALIAS`, `ANDROID_UPLOAD_KEY_PASSWORD`, and optionally `SGYM_GOOGLE_WEB_CLIENT_ID`, `POSTHOG_PROJECT_TOKEN` and `POSTHOG_HOST`. For a one-off upload from your own machine, see [Deploying SGym](../docs/DEPLOY.md#android-app-android).
- **Build performance**: configuration cache, build cache and parallel execution are on in `gradle.properties`. Compose compiler reports: add `-Psgym.composeReports=true`.

## Convex and auth

The app uses the official Convex Android client (`dev.convex:android-convexmobile`), which keeps one WebSocket open and pushes query updates live. Repositories expose `client.subscribe(...)` results as `Flow`s.

- **Deployment**: set `sgym.convexUrl` and `sgym.convexTestUrl` to two distinct HTTPS Convex deployment origins in `android/local.properties`, or pass them as Gradle properties (for example, `-Psgym.convexUrl=https://your-prod.convex.cloud -Psgym.convexTestUrl=https://your-test.convex.cloud`). Builds fail with a setup error if either is missing or invalid.
- **Sign in / sign up**: `auth:signIn` with the `password` provider, called over Convex's HTTP API (`ConvexAuthApi`). Accounts are shared with iOS and web. Apple sign-in is not wired on Android yet.
- **Google sign-in**: Credential Manager's "Sign in with Google" picker (`feature/auth/.../GoogleCredential.kt`) returns a Google ID token, which goes to `auth:signIn` with the `google-id-token` provider (`convex/auth.ts`, verified in `convex/googleIdToken.ts`). The account is stored under the same `google` provider and Google user ID that web and iOS use, so it is the same SGym account. The button only shows when the build has a client ID: `-Psgym.googleWebClientId=…` or a `sgym.googleWebClientId=` line in `local.properties`. Use the Google OAuth **web** client ID that the Convex deployment has as `AUTH_GOOGLE_ID`. Google also needs an **Android** OAuth client in the same Google Cloud project with package `com.oleksandrkre.sgym` (and `com.oleksandrkre.sgym.debug` for debug builds) and the SHA-1 of each signing key (debug, release, and Play App Signing), or the picker fails.
- **Session storage**: the JWT and refresh token are encrypted with an Android Keystore AES-GCM key and stored in `noBackupFilesDir`, so they never leave the device in backups.
- **Refresh**: on launch, and whenever the server rejects an expired JWT, `ConvexAuthProvider.loginFromCache` rotates the session with the refresh token. Offline launches keep the saved session; a rejected refresh token signs the user out.
- **Sign out**: calls `auth:signOut` to revoke the session server-side, then clears local tokens.
- **Errors**: production redacts server errors to "Server Error", so sign-in failures show a likely cause rather than the exact one.
- **R8**: the Convex client calls Rust through JNA, which needs keep rules. They ship in `core/convex/consumer-rules.pro`.
- **ABIs**: the Convex client ships native code for `arm64-v8a`, `armeabi-v7a` and `x86_64` only, so the app filters to those. The universal APK is about 20 MB because of it; a Play App Bundle delivers only one ABI per device (about 6 MB of native code).

### Workout sync

The live workout is local-first. Every edit is written to the `workout_draft` row in Room straight away, then `WorkoutSyncScheduler` queues a WorkManager job (2 s debounce, needs network, exponential backoff). First snapshots carry a persistent client workout key so a lost completion response can be retried without creating a duplicate. Deploy the updated `sessions:commitWorkoutSnapshot` function and schema before distributing a build that sends this key. The job sends the workout and its last acknowledged exercise baseline with `sessions:commitWorkoutSnapshot`. The server merges changed set fields and explicit deletions while preserving partner-added sets and exercises. Each set has a stable `clientSetId`, so a retried or repeated sync updates rows instead of duplicating them, and `pruneMissingExercises` removes exercises deleted on the phone.

- Starting a workout first checks `home:unfinishedSession` and resumes an active session (for example one started on iOS) instead of creating a second one.
- Finish and discard are also queued, so they work offline; a new workout can't start until the previous one has reached the server.
- Edits are applied in order through one channel, so fast typing can't reorder them.
- The Convex client encodes Kotlin `Int` as int64, which `v.number()` rejects. All numbers sent go through `toConvexArgs()` as `Double` (covered by `ConvexDtosTest`).

### Session screen

`feature:workout` mirrors Fast Gym iOS (`SessionViewController`, `ExercisePagerViewController`, `ExerciseLogViewController`). The catalogue grouping, weekly-target ordering, search ranking and set suggestions are plain Kotlin in `core:model` `SessionCatalog.kt`, with unit tests.

- **Catalogue**: exercises are grouped by muscle group in three-per-width card rows, or a grid when one muscle is selected. Groups with an exercise in this workout come first, then groups by least-complete weekly target. Tapping a group title filters to it. Type or muscle pills sit above the search bar; the menu button switches between them, and the choice is remembered.
- **Adding**: tapping a card adds the exercise with no sets and opens its sheet. A search with no match offers Create “name”, which opens the exercise editor prefilled.
- **Session cards**: tap to open the sheet. Swipe to reveal the trash button, or swipe all the way to remove the exercise with Undo.
- **Exercise sheet**: a full-height pager across the workout's exercises, with a break timer, close button and page dots. Set rows show “reps @ weight” and expand into reps and weight rulers. Edited suggestions remain drafts until accepted or added. Add set uses the suggestion, otherwise the last set, otherwise last time's first set, and starts the break; Copy appends a duplicate and starts the break. “Previously” hides the live workout's own synced entry. Hold a collapsed strength set and drag to reorder it, or choose Move up or Move down from its actions menu. The finish summary shows the body map, logged set totals, muscle categories, and personal records.

Set, note and exercise edits merge against the last acknowledged snapshot when the same workout changes from another phone. Simultaneous start-time edits retain the existing behavior. Exercises created from the workout are added and opened after they reach the catalog. Exercise icons are iOS asset names, so Android shows initials.

When a Convex function's return shape changes, update the matching DTO in `core/data/src/main/kotlin/space/sgym/core/data/wire/ConvexDtos.kt`. Unknown fields are ignored.

### Navigation and Profile

The compact tab switcher has **Home**, **Coach**, and **Profile**, with your photo on Profile when available. Open exercises, history, plans, and community from their sections on Home. Touch and hold a Home section to drag it into a new position. The layout is saved on the device. Move between calendar weeks to see that week's muscle activity, and pinch or double-tap the body map to zoom.

Profile follows the iOS grouped-list style (`GroupedList.kt` in `core:designsystem`): rounded cards, section headers and footers, iOS-style switches and segmented controls. The search field ranks rows the same way as iOS `ProfileSettingsSearch` (`ProfileSettingsSearch.kt`), tolerating typos with prefix, substring, subsequence, and bounded Damerau-Levenshtein matching, and with AI on it can hand an unmatched request to Coach. As on iOS, the Continue session bar is hidden on Profile.

Home restores the last successful calendar, recent exercises and sessions, current-week targets and muscle usage, body weight, and upcoming plans from disposable local files while the live queries reconnect. The cache is scoped to the signed-in account and Convex deployment. Cached weekly results are checked against the current week when Home opens.

### App links

Android handles the same `fastgym://` and `sgymapp://` destinations as iOS, including the exercise library and cards, completed and active workouts, Coach, plans, community profiles and privacy. Incoming links wait through sign-in. A link to the live workout resumes an existing session if one is available and returns to Home otherwise. The OAuth callback remains on `sgymapp://auth`.

The manifest also declares HTTPS routes on `sgym.fyi` and `www.sgym.fyi`. To enable automatic opening from the browser on Android 12 and later, serve `/.well-known/assetlinks.json` on each host with the distributed package name and signing certificate's SHA-256 fingerprint.

### Exercise search

Both the library and live workout offer filters for exercise type and muscle group. Browsing shows only exercises in the selected filter. Searching includes matching exercises from other filters, with the selected filter's results prioritized. Clearing a filter preserves the search text.

### Body weight

Home shows the latest measurement and the change since the one before. The card, and Profile → **Body weight**, open the tracker: latest value, a comparison of the last two seven-day averages when both have data, a 30D / 90D / All trend chart, and the latest 180 entries with a delete button on each. Values follow the lb/kg setting; the server stores pounds. Logging and deleting need a connection. Deleting calls `home:deleteWeightEntry`, which must be deployed before this build is distributed. The rules (input validation, averages, range filter) are plain Kotlin in `core:model` `BodyWeight.kt`, with unit tests.

## Baseline profile

`baselineprofile/` records app startup on a Gradle-managed Pixel 6 API 34 emulator. The first run downloads a system image of about 1 GB, so check free disk space first. The generated profile lands in `app/src/release/generated/baselineProfiles/` and should be committed. `profileinstaller` applies it on devices that install outside the Play Store.

To check that it helps, run `./gradlew :baselineprofile:pixel6Api34BenchmarkReleaseAndroidTest` and compare the two startup results.

## Application id

The app uses `com.oleksandrkre.sgym` (`.debug` suffix for debug builds) so it installs next to the Expo build, which uses `com.oleksandrkre.sashasgymconvex`. To ship this app as an update to the existing Play listing, change `applicationId` in `app/build.gradle.kts` to the Expo id.

## iOS feature alignment

[Feature alignment plan and progress](../docs/android-ios-feature-alignment.md) tracks Workout Together, Year in Training, AI exercise creation, and Coach attachments. Settings → **Year in training** shows year-to-date totals, streaks, averages, workout days, monthly/weekday patterns, session statistics and weighted muscle insights. Exercise creation/editing includes activation sliders and AI muscle, description and icon generation. Coach can read selected screenshots and text files. Workout menu → **Workout together** links a mutual follower and adds a You/Partner switch to the set editor.

The updated `sessions:commitWorkoutSnapshot` backend must be deployed before distributing this client. Development deployment and two-account API checks pass; remaining device/release checks are tracked in the plan.

### File names follow Fast Gym

Gradle modules stay as they are. Fast Gym feature entry points live in `ios/FastGym/features/` under matching domain names; supporting files remain in `ios/FastGym/`. Corresponding names often change `ViewController` to `Screen`: `SetRowView.swift` ↔ `SetRowView.kt`, `SessionViewController.swift` ↔ `SessionScreen.kt`. See the [cross-platform map](../docs/cross-platform-alignment.md) for counterparts and platform differences.

| Fast Gym (`ios/FastGym/`) | Android |
| --- | --- |
| `SessionViewController.swift` | `feature/workout/…/SessionScreen.kt` |
| `SessionControlStrip.swift` | `feature/workout/…/SessionControlStrip.kt` |
| `SessionExerciseCell.swift` | `feature/workout/…/SessionExerciseCell.kt` |
| `ExerciseCardCell.swift` (and `CatalogHeaderView`) | `feature/workout/…/ExerciseCardCell.kt` |
| `ExerciseFilterScope.swift` | `feature/workout/…/ExerciseFilterScope.kt` |
| `FastGlassPillBar.swift` | `feature/workout/…/FastGlassPillBar.kt` |
| `ExercisePagerViewController.swift` | `feature/workout/…/ExercisePagerScreen.kt` |
| `ExercisePageDots.swift` | `feature/workout/…/ExercisePageDots.kt` |
| `ExerciseLogViewController.swift` | `feature/workout/…/ExerciseLogScreen.kt` |
| `SetRowView.swift` | `feature/workout/…/SetRowView.kt` |
| `SetRowReordering.swift` | `feature/workout/…/SetRowReordering.kt` |
| `SetNoteView.swift` | `feature/workout/…/SetNoteView.kt` |
| `SetValueScrubber.swift` | `feature/workout/…/SetValueScrubber.kt`; limits in `core/model/…/SetValueScrub.kt` |
| `FitnessValueRulerView.swift` | `feature/workout/…/FitnessValueRulerView.kt` |
| `TimedSetEditorView.swift` | `feature/workout/…/TimedSetEditorView.kt` |
| `RemovalEffects.swift` | `feature/workout/…/RemovalEffects.kt` |
| `PlanSessionPromptView.swift` | `feature/workout/…/PlanSessionPromptView.kt` |
| `PlannedWorkoutSuggestionView.swift` | `feature/workout/…/PlannedWorkoutSuggestionView.kt` |
| `BlurReveal.swift` | `feature/workout/…/BlurReveal.kt` |
| `InputScrubLessonViewController.swift` | `feature/workout/…/InputScrubLessonScreen.kt` |
| `StartTimePickerViewController.swift` | `feature/workout/…/StartTimePickerScreen.kt` |
| `PartnerWorkoutViewController.swift` | `feature/workout/…/PartnerWorkoutScreen.kt` |
| `WorkoutCoachSearchView.swift` | `feature/workout/…/WorkoutCoachSearchView.kt` |
| `SessionSummaryViewController.swift` | `feature/workout/…/SessionSummaryScreen.kt` |
| `PersonalRecords.swift` | `core/designsystem/…/PersonalRecords.kt` (toast); `core/model/…/PersonalRecords.kt` (logic) |
| `SetSummaryViews.swift` | `core/designsystem/…/SetSummaryViews.kt` |
| `HistoryChartView.swift` | `core/designsystem/…/chart/HistoryChartView.kt` |
| `SessionActionBar` in `HomeViewController.swift` | `core/designsystem/…/SessionActionBar.kt` |
| `HomeWeekCalendarView.swift`, `HomeBodyWeightView.swift`, `HomePlannedWorkoutsView.swift` | `feature/home/…/` files with the same names |
| `PastWorkoutViewController.swift` | `feature/history/…/PastWorkoutScreen.kt` |
| `CoachCardViews.swift` | `feature/coach/…/CoachCardViews.kt` |
| `CoachMemorySettingsViewController.swift` | `feature/settings/…/CoachMemorySettingsScreen.kt` |
| `LiftPercentileView.swift` | `feature/exercises/…/LiftPercentileView.kt` |

When you add an Android file for a feature Fast Gym already has, use the iOS name.

Glyphs come from `FastIcons` in `core:designsystem`, an original set drawn in the style of Fast Gym's SF Symbols (light rounded strokes, four-point sparkles) and named after the iOS symbol each replaces. Use it rather than Material's `Icons.Default`; add a glyph there when iOS uses one that is missing.

## Next steps

- Finish device acceptance for linked workouts, AI exercise editing and Coach attachments.
- Still iOS-only: Ukrainian language, Health export, data import/export, weekly AI usage, linked sign-in status, and the test-environment switch.
- Compose UI tests for the workout screen against a fake repository.
- Generate and commit the first baseline profile.
- Refine brand colours in `core:designsystem`.
- Release signing and a CI workflow next to `.github/workflows/`.

The 1000 club screen shows recorded or estimated totals and the matching leaderboard. Rankings refresh hourly, include public profiles with all three lifts, and exclude blocked users.

Android home screen widgets show a monthly calendar with marked workout days, a streak with this week’s activity, a front-and-back weekly body map, and least-trained targets. On Android 12 and newer, resize the weekly body map to show segmented target progress, and widen the calendar to show the month’s training totals alongside the grid. The widgets use a display-only account snapshot. The ongoing workout notification shows session progress or the rest countdown with break controls. On supported Android 16 devices it requests Live Update promotion, including a countdown chip; older devices show the ongoing notification. Android notification permission is requested when enabling break notifications from the break menu or Profile settings. Widget data refreshes when the app receives Home updates and is cleared on sign-out.
