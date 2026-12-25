# Cross-Platform Alignment: iOS, Android, and Web

This document maps how **iOS (`ios/FastGym/`)**, **Android (`android/`)**, and **Web (`web/src/`)** are linked to each other and to the shared **Convex (`convex/`)** backend, and highlights the largest remaining structural and feature differences.

---

## 1. Shared Foundation

All three clients connect to the same Convex deployment and share:

- **Database & API (`convex/`)**: `schema.ts`, `home.ts`, `sessions.ts`, `exercises.ts`, `goals.ts`, `users.ts`, `plannedWorkouts.ts`, `sessionInvites.ts`, `coach.ts`, `coachHttp.ts`, `badges.ts`, `thousandClub.ts`, `aiUsage.ts`, `mcp.ts`.
- **Shared Assets & Coach Stream (`shared/`)**:
  - `shared/assets/` — app icon, branding.
  - `shared/icons/` — exercise SVG icons (`web/public/exercise-icons/`, iOS asset catalog).
  - `shared/coach/stream.ts` — SSE stream parser used by Web.
- **Coach Rich Cards Contract (`docs/coach-card-contract.md`)**: `:::sgym-ui <type>` blocks parsed identically by iOS (`CoachContent.swift`), Android (`CoachContent.kt`), and Web (`features/coach/card-contract.ts`).
- **Domain Conventions**:
  - Strength weights cross the Convex boundary in **pounds (`lb`)**.
  - Set IDs use stable `clientSetId` keys for three-way merge and idempotent retries.
  - Three top-level user domains: **Home**, **Coach**, and **Profile / Settings**, with dedicated routes/screens for **Live Workout**, **History & Plans**, and **Exercises**.

---

## 2. Folder & File Alignment Map

The tables map related responsibilities, not a guarantee of identical behavior. iOS feature entry points are grouped under `ios/FastGym/features/`, with supporting files still in `ios/FastGym/`; Android groups features into Gradle modules, while web groups them under `web/src/features/`. Android filenames below are relative to each module's `src/main/kotlin/space/sgym/` package unless a different path is shown.

### Folder index

| Area | iOS | Android | Web |
| --- | --- | --- | --- |
| App entry and navigation | [`ios/FastGym/`](../ios/FastGym/) | [`android/app/`](../android/app/) | [`web/src/app/`](../web/src/app/), [`web/src/App.tsx`](../web/src/App.tsx) |
| Sign-in | [`ios/FastGym/features/auth/`](../ios/FastGym/features/auth/) | [`android/feature/auth/`](../android/feature/auth/) | [`web/src/features/auth/`](../web/src/features/auth/) |
| Home and community | [`ios/FastGym/features/home/`](../ios/FastGym/features/home/) | [`android/feature/home/`](../android/feature/home/) | [`web/src/features/home/`](../web/src/features/home/) |
| Active workout | [`ios/FastGym/features/workout/`](../ios/FastGym/features/workout/) | [`android/feature/workout/`](../android/feature/workout/) | [`web/src/features/workout/`](../web/src/features/workout/), [`web/src/features/sessions/`](../web/src/features/sessions/) |
| Account-free workout log | [LocalWorkoutView.swift](../ios/FastGym/features/workout/LocalWorkoutView.swift) | — | Prototype on `codex/web-local-workout` |
| History and plans | [`ios/FastGym/features/history/`](../ios/FastGym/features/history/) | [`android/feature/history/`](../android/feature/history/) | [`web/src/features/history/`](../web/src/features/history/) |
| Exercises | [`ios/FastGym/features/exercises/`](../ios/FastGym/features/exercises/) | [`android/feature/exercises/`](../android/feature/exercises/) | [`web/src/features/exercises/`](../web/src/features/exercises/) |
| Coach | [`ios/FastGym/features/coach/`](../ios/FastGym/features/coach/) | [`android/feature/coach/`](../android/feature/coach/) | [`web/src/features/coach/`](../web/src/features/coach/) |
| Profile and settings | [`ios/FastGym/features/settings/`](../ios/FastGym/features/settings/) | [`android/feature/settings/`](../android/feature/settings/) | [`web/src/features/settings/`](../web/src/features/settings/) |
| Shared UI and assets | `ios/FastGym/`, [`Assets.xcassets/`](../ios/FastGym/Assets.xcassets/) | [`android/core/designsystem/`](../android/core/designsystem/) | [`web/src/components/`](../web/src/components/), [`web/public/`](../web/public/) |
| Data, models and sync | `GymStore.swift`, `Models.swift`, `ConvexClient.swift`, `WorkoutJournal.swift` in `ios/FastGym/` | [`android/core/data/`](../android/core/data/), [`core/model/`](../android/core/model/), [`core/database/`](../android/core/database/), [`core/convex/`](../android/core/convex/) | Feature hooks and models under `web/src/features/`; Convex React client in `web/src/` |
| Widgets | [`ios/FastGymWidgets/`](../ios/FastGymWidgets/) | [`android/app/src/main/kotlin/space/sgym/android/widgets/`](../android/app/src/main/kotlin/space/sgym/android/widgets/) | No corresponding browser widget |
| Tests | [`ios/FastGymTests/`](../ios/FastGymTests/) | `src/test/` within Android modules | [`web/`](../web/) build and lint; focused shared regressions in [`ios-legacy/scripts/`](../ios-legacy/scripts/) |

### App Shell & Navigation

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/`) | Web (`web/src/`) |
| --- | --- | --- | --- |
| Entry & auth/app switch | `SceneDelegate.swift` | `app/.../MainActivity.kt` | `App.tsx`, `main.tsx` |
| Tab / navigation shell | `MainTabBarController.swift` (`CompactTabMenu`) | `app/.../SGymApp.kt` | `app/AppShell.tsx`, `app/CompactTabMenu.tsx` |
| Deep links & routing | `FastGymLink.swift` | `app/.../AppLink.kt` | `navigation.ts`, `app-paths.ts` |
| Shared page chrome | UIKit `UIViewController` | `core/designsystem/.../Components.kt` | `app/TabPage.tsx`, `app/DetailPage.tsx` |
| Theme & appearance | `Theme.swift` | `core/designsystem/.../Theme.kt` | `app/appearance.ts`, `styles.css` |

### Auth (`feature:auth` / `features/auth`)

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/feature/auth/`) | Web (`web/src/features/auth/`) |
| --- | --- | --- | --- |
| Sign-in & guest entry | `features/auth/AuthViewController.swift`, `OnboardingView.swift` | `WelcomeScreen.kt`, `SignInScreen.kt` | `AuthScreen.tsx` |
| Auth state & token store | `Account.swift`, `LastSignIn.swift` | `core/convex/.../AuthSession.kt`, `ConvexAuthProvider.kt` | `@convex-dev/auth/react` |
| Silent refresh & sign-out policy | `SessionRenewal.swift`, `GymStore.swift` | `core/model/.../AuthRefresh.kt`, `core/data/.../ConvexAuthRepository.kt` | `session-policy.ts`, `AuthSessionKeeper.tsx` |
| "Last used" sign-in badge | `LastSignIn.swift` | `AuthRefresh.kt` (`SignInMethod`), `WelcomeScreen.kt` | `last-sign-in.ts`, `AuthScreen.tsx` |

### Home & Community (`feature:home` / `features/home`)

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/feature/home/`) | Web (`web/src/features/home/`) |
| --- | --- | --- | --- |
| Home dashboard | `features/home/HomeViewController.swift` | `HomeScreen.kt`, `HomeViewModel.kt` | `HomeScreen.tsx` |
| Week/month calendar | `HomeWeekCalendarView.swift` | `HomeWeekCalendarView.kt` | `HomeWeekCalendarView.tsx` |
| Highlights strip | `HomeHighlightsStripView.swift` | Inline in `HomeSections.kt` | `HomeHighlightsStripView.tsx` |
| Home cards & sections | `WeeklyOverviewView.swift`, `HomeBodyWeightView.swift`, `HomeRecentExercisesView.swift`, `HomeCommunitySectionView.swift`, `HomePlannedWorkoutsView.swift` | `HomeSections.kt`, `HomeBodyWeightView.kt`, `HomePlannedWorkoutsView.kt` | `HomeSections.tsx`, `HomeBodyWeightView.tsx`, `HomePlannedWorkoutsView.tsx`, `home.css` |
| Community workout feed | `features/home/CommunityFeedViewController.swift` | `CommunityFeedScreen.kt` | `CommunityFeedScreen.tsx` |
| Community leaderboard | `CommunityPodiumView.swift` | `LeaderboardScreen.kt` | `LeaderboardScreen.tsx` |
| Athlete profile | `CommunityProfileViewController.swift` | `CommunityProfileScreen.kt` | `CommunityProfileScreen.tsx` |

### Live Workout (`feature:workout` / `features/workout` + `features/sessions`)

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/feature/workout/`) | Web (`web/src/features/workout/` & `sessions/`) |
| --- | --- | --- | --- |
| Active & edit session | `features/workout/SessionViewController.swift` | `SessionScreen.kt`, `WorkoutViewModel.kt` | `features/workout/SessionScreen.tsx` |
| Exercise pager and editor | `ExercisePagerViewController.swift`, `ExerciseLogViewController.swift` | `ExercisePagerScreen.kt`, `ExerciseLogScreen.kt` | `features/workout/ExercisePager.tsx`, `ExerciseLogSheet.tsx` |
| Completed workout summary | `SessionSummaryViewController.swift` | `SessionSummaryScreen.kt` | `features/workout/SessionSummaryView.tsx` |
| Set row & rulers | `SetRowView.swift`, `FitnessValueRulerView.swift`, `PlateEditor.swift` | `SetRowView.kt`, `FitnessValueRulerView.kt`, `PlateEditor.kt` | `features/workout/SetRowView.tsx`, `SetRowReordering.tsx`, `components/ValueRuler.tsx` |
| Non-strength set fields | `TimedSetEditorView.swift` | `TimedSetEditorView.kt` | `features/workout/SetFields.tsx` |
| Partner workout | `PartnerWorkoutViewController.swift` | `PartnerWorkoutScreen.kt` | `features/workout/LinkedWorkout.tsx` manages participants from Workout tools. `ExerciseLogSheet.tsx` shows a You/partner switch above the sets and per-athlete history. |
| Session photo | `SessionPhoto.swift` | `SessionPhoto` in `WorkoutRepository.kt` | `features/workout/SessionPhoto.tsx` |
| Draft & sync model | `GymStore.swift`, `WorkoutJournal.swift` | `core/model/WorkoutDraft.kt`, `core/data/WorkoutRepository.kt` | `features/sessions/workout-session.ts`, `useSessionDraft.ts` |

### History & Saved Plans (`feature:history` / `features/history`)

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/feature/history/`) | Web (`web/src/features/history/`) |
| --- | --- | --- | --- |
| Session history list | `features/history/WorkoutLibraryViewController.swift` | `HistoryScreen.kt` | `HistoryScreen.tsx`, `LibraryPage.tsx` (shared History / Plans page) |
| Completed session detail | `PastWorkoutViewController.swift` | `PastWorkoutScreen.kt` | `PastWorkoutScreen.tsx` |
| Saved workout library | `features/history/WorkoutLibraryViewController.swift`, `WorkoutLibrary.swift` | `HistoryScreen.kt` (plans section) | `WorkoutLibraryScreen.tsx`, `plan-muscles.ts` |
| Saved plan detail | `PlannedWorkoutDetailViewController.swift`, `PlanDetailViewController.swift` | `PastWorkoutScreen.kt` / plan sheet | `PlannedWorkoutDetailScreen.tsx` |
| Saved plan editor | `SavedWorkoutEditorViewController.swift` | `SavedWorkoutEditorScreen.kt` | `SavedWorkoutEditorScreen.tsx` |
| Plan import & controls | `PlanSessionPromptView.swift`, `PlannedWorkoutSuggestionView.swift` | `PlanSessionPromptView.kt`, `PlannedWorkoutSuggestionView.kt` | `PlannedWorkoutControls.tsx`, `features/sessions/planned-workout.ts` |

### Exercises (`feature:exercises` / `features/exercises`)

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/feature/exercises/`) | Web (`web/src/features/exercises/`) |
| --- | --- | --- | --- |
| Exercise library | `features/exercises/ExercisesViewController.swift` | `ExerciseLibraryScreen.kt` | `ExerciseLibraryScreen.tsx` |
| Catalog cards and filters | `ExerciseCardCell.swift` (`ExerciseCardView`), `ExerciseFilterScope.swift` | Exercise catalog in `ExerciseLibraryScreen.kt` | `ExerciseCardView.tsx`, `ExerciseCatalog.ts` shared with `SessionScreen.tsx` |
| Exercise detail & chart | `HistoryChartView.swift`, `ExerciseLogViewController.swift` | `ExerciseDetailScreen.kt` | `ExerciseDetailScreen.tsx` |
| Create & edit exercise | `CreateExerciseViewController.swift`, `ExerciseFormDraft.swift`, `ExerciseFormViews.swift` | `ExerciseEditScreen.kt`, `ExerciseEditViewModel.kt` | `ExerciseEditScreen.tsx` |
| Icon generation jobs | `IconGenerationTiming.swift` | `core/data/ExerciseGenerationRepository.kt` | `ExerciseIconJobs.tsx` |
| Lift strength percentile | `LiftPercentile.swift`, `LiftPercentileView.swift` | `LiftPercentile.kt`, `LiftPercentileView.kt` | `LiftPercentile.tsx`, `percentile-lift.ts` |

### Coach (`feature:coach` / `features/coach`)

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/feature/coach/`) | Web (`web/src/features/coach/`) |
| --- | --- | --- | --- |
| Coach chat screen | `features/coach/CoachViewController.swift`, `CoachMessageViews.swift` | `CoachScreen.kt`, `CoachViewModel.kt` | `CoachHome.tsx`, `ShadcnChat.tsx`, `SharedCoachChat.tsx` |
| Rich card contract & UI | `CoachContent.swift`, `CoachCardViews.swift`, `CoachSessionCardView.swift` | `CoachContent.kt`, `CoachCardViews.kt` | `card-contract.ts`, `components/McpUiRenderer.tsx`, `components/mcp-ui.tsx` |
| Workout actions from Coach | `features/coach/CoachViewController.swift` | `CoachViewModel.kt` | `useCoachWorkoutActions.ts` |

### Profile, Settings & Training Insights (`feature:settings` / `features/settings`)

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/feature/settings/`) | Web (`web/src/features/settings/`) |
| --- | --- | --- | --- |
| Profile / Settings hub | `features/settings/ProfileViewController.swift` | `SettingsScreen.kt` | `features/settings/SettingsScreen.tsx` (Profile at `/settings`, Settings at `/settings/preferences`), `MemberCard.tsx` |
| Profile photo crop | `features/settings/ProfilePhotoCropViewController.swift` | `ProfilePhotoCropDialog.kt` | `features/settings/ProfilePhotoCropSheet.tsx` |
| Coach memory | `CoachMemorySettingsViewController.swift` | `CoachMemorySettingsScreen.kt` | `features/settings/CoachMemorySettingsSheet.tsx` |
| 1RM calculator | `OneRepMaxViewController.swift` | `OneRepMaxScreen.kt` | `features/settings/OneRepMaxSheet.tsx` |
| Activity color | `ActivityColorViewController.swift` | `ActivityColorScreen.kt` | `features/settings/ActivityColorSheet.tsx`, `app/activity-color.ts` |
| 1000 lb club | `ThousandClubViewController.swift` | `ThousandClubScreen.kt` | `features/settings/ThousandClubSheet.tsx` |
| Weekly targets | `WeeklyTargetSettingsViewController.swift` | `WeeklyTargetsScreen.kt` | `features/settings/WeeklyTargetsSheet.tsx` |
| Training setup | `TrainingSetupView.swift` | `TrainingSetupScreen.kt` | `features/settings/TrainingSetupSheet.tsx` |
| Blocked users | `ConnectionsViewController.swift` | `BlockedUsersScreen.kt` | `features/settings/BlockedUsersSheet.tsx` |
| Policies | `PoliciesViewController.swift` | `PoliciesScreen.kt` | `features/settings/PoliciesSheet.tsx` |
| Data export | `WorkoutDataExport.swift` | `core/data/WorkoutDataExport.kt` | `features/settings/workout-export.ts` |
| Workout import preview | `WorkoutImportViewController.swift` | `WorkoutImportDialog.kt` | `features/settings/WorkoutImportSheet.tsx` |
| Badges | `BadgesViewController.swift` | `BadgesScreen.kt`, `core/model/Badges.kt` | `features/settings/BadgesScreen.tsx`, `BadgeMedallion.tsx`, `badges.ts` |
| Plate-milestone badge art | `StrengthBadgeArt.swift`, `BarbellPlates.swift` | `StrengthBadgeArt.kt`, `core/model/Badges.kt` (`BarbellPlates`) | `features/settings/StrengthBadgeScene.tsx`, `strength-badge-art.ts` |
| Year in training | `YearInTrainingViewController.swift` | `YearInTrainingScreen.kt` | `features/settings/YearInTrainingScreen.tsx` |
| App version report | `AppVersionReport.swift` | `core/data/AppVersionReporter.kt` | `features/settings/app-version-report.ts` |

### Shared Design System & Visualizations

| Responsibility | iOS (`ios/FastGym/`) | Android (`android/core/designsystem/`) | Web (`web/src/components/`) |
| --- | --- | --- | --- |
| App glyphs | SF Symbols and custom icons | `FastIcons.kt` compiles the shared SVG paths into Compose vectors | `AppIcon.tsx` renders `web/src/components/icons/glyphs/` |
| Exercise icons | Asset catalog + `GeneratedExerciseIconSizing.swift` | `ExerciseIcon.kt` | `ExerciseIcon.tsx` |
| Muscle body map | `MuscleMapSVGRegistry.swift`, `ZoomableBodyMapView.swift` | `core/model/BodyMap.kt` + Compose canvas | `BodyMap.tsx`, `BodySvg.tsx`, `sgym-bodymap-element.ts` |
| Value ruler | `FitnessValueRulerView.swift` | `feature/workout/FitnessValueRulerView.kt` | `ValueRuler.tsx` |

---

## 3. Largest Differences Across iOS, Android, and Web

1. **Architecture & Module Granularity**
   - **iOS**: Feature entry points live in `ios/FastGym/features/`; many supporting files remain in `ios/FastGym/`. The app uses UIKit view controllers and `GymStore.swift`; widgets have a separate extension target.
   - **Android**: Multi-module Gradle architecture (`app/`, `core/{model,data,database,convex,designsystem}`, `feature/{auth,home,workout,exercises,history,coach,settings}`) with strict `app → feature → core` dependency boundaries, Hilt DI, and Navigation 3.
   - **Web**: Single-package Vite/React app (`web/src/`) using `app/`, `components/`, and `features/*/` folders, plus a Cloudflare Worker gateway (`web/worker.ts`).

2. **Offline-First & Local Persistence**
   - **iOS & Android**: Full offline-first workout logging. iOS uses `WorkoutJournal.swift` (atomic durable outbox + `HomeCache.swift`); Android uses Room (`SGymDatabase`) + WorkManager (`WorkoutSyncWorker` with 2s debounce and exponential backoff).
   - **Web**: Online-first via Convex React live subscriptions (`useQuery`/`useMutation`). `useSessionDraft.ts` keeps an in-memory draft with a navigation guard that flushes pending saves before route transitions, rather than an offline SQLite/IndexedDB queue.

3. **Navigation Model**
   - **iOS & Android**: 3 bottom tabs (**Home**, **Coach**, **Profile**), with Exercises, History, Plans, and Community pushed onto tab navigation stacks.
   - **Web**: Floating **Home**, **Coach**, and **Profile** tabs on phones. Tab pages share `TabPage.tsx`: a glass Back button, inset row groups, and content that blurs in on push but not on Back. History and Plans are one page with a glass switch. Exercises opens with Back and keeps filter and list state when returning from an exercise. Its phone layout uses a floating bottom toolbar with search and equipment or muscle chips. On desktop, `AppShell.tsx` uses the collapsible `@sgym/chat` sidebar for chat threads, Dashboard, Sessions, Workout plans, Exercises, Community, and Profile.

4. **Workout Exercise Pager & Set Editing**
   - **iOS & Android**: Horizontal swipeable `ExercisePager` across the workout's exercises, drag-to-reorder sets (`SetRowReordering`), hold-then-drag `SetValueScrubber`, contextual set suggestions, and native rest timer notifications / Live Activities.
   - **Web**: Live workouts open a full-height exercise pager on phones. Swipe across the exercise or use the arrow controls to switch. Drag the grip to reorder a set or use the set menu. Strength sets use expandable rulers, and timed sets use numeric fields. A successful finish with logged sets opens the workout summary. Background rest timer notifications remain native.

5. **Platform-Exclusive Features**
   - **iOS-only**: Camera **Form Check** with Vision pose tracking and 3D ideal-form ghost (`LiftForm*`), Apple Health export (`FastHealthExport.swift`), Live Activities & Dynamic Island (`WorkoutLiveActivity.swift`), WidgetKit (`FastGymWidgets`), custom app icon picker, and `ScrubLab`. Android home-screen widgets cover the weekly body map, training calendar, streak, and least-trained targets. Android also has an activity color screen.
   - **iOS + Android only**: 5-second session deletion Undo toast/snackbar, `ProfileSettingsSearch`, `WorkoutCoachSearchView`, `ConnectionsScreen` (followers/following management), full `BodyWeightScreen` (180-entry history + 7-day averages), `MCPAccessScreen`, and home section drag-reordering.
   - **Web-only**: owner-only `AppVersionsScreen.tsx` (`/app/admin/app-versions`), which lists each user's platform, app version, build, and last-seen time from `appVersions:adminOverview`. Every client reports its build through `appVersions:report` (see the App version report row); the previous SwiftUI app reports as `ios-legacy`. `AgentLab.tsx` (`/app/labs/agents`) multi-harness AI comparison, `ShadcnChat` vs Classic Coach style switcher, guest preview mode on Dashboard/Coach, and the `sgym.fyi` landing Worker proxy.
