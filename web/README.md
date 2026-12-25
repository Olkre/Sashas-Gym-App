# SGym web

Vite/React client for the shared SGym Convex backend. Copy `.env.example` to
`.env.local` and set `VITE_CONVEX_URL`. Set `VITE_CONVEX_SITE_URL` if your
deployment serves HTTP actions on a separate address outside the standard
Convex Cloud URL convention. Run `npm ci`, then `npm run dev`. The app runs under `/app/`. The root site belongs to `landing/`.

For the legacy owner-only Coach endpoints or generated exercise icons in local
development, build once with `npm run build`, copy `.dev.vars.example` to
`.dev.vars`, configure your own backend and credentials, and start
`npm run dev:worker` in a second terminal. Vite proxies those API requests to
the local web Worker. The shared Coach uses Convex directly.

The hosted deployment supplies its URL in the web build environment. For a new
backend, follow the [fresh deployment guide](../docs/open-source-readiness.md#run-the-web-app-on-your-own-development-backend).

## Structure shared with Swift

| Swift responsibility | Web counterpart |
| --- | --- |
| `MainTabBarController` and `CompactTabMenu` | `src/App.tsx`, `src/app/AppShell.tsx`, and `src/app/CompactTabMenu.tsx`: floating Home, Coach, and Profile tabs on phones, with a collapsible sidebar on desktop. Home and Profile retain view state and scroll position, and Coach returns to the last open chat. |
| Home dashboard and weekly training views | `src/features/home/HomeScreen.tsx`, `HomeWeekCalendarView.tsx`, `HomeHighlightsStripView.tsx`, `HomeSections.tsx` |
| `WorkoutSessionStore` draft models and reconciliation | `src/features/sessions/workout-session.ts` and `useSessionDraft.ts` |
| Current session and completed session editing | `src/features/workout/SessionScreen.tsx`, `ExercisePager.tsx`, `ExerciseLogSheet.tsx`, `SetRowView.tsx`, `SetRowReordering.tsx` |
| Completed workout summary | `src/features/workout/SessionSummaryView.tsx` |
| `PartnerSetEditor` and session invitations | `src/features/workout/LinkedWorkout.tsx`, using `sessionInvites.state`, `invite`, `remove`, and `savePartnerSets` |
| Exercise library and workout exercise picker | `src/features/exercises/ExerciseLibraryScreen.tsx`, `ExerciseCardView.tsx`, and `ExerciseCatalog.ts` share catalog data, card layout, and filter mode with the workout picker. |
| Exercise create/edit sheets and background artwork | `src/features/exercises/`, using the existing exercise and icon-job APIs |
| History & saved workout library | `src/features/history/` (`HistoryScreen.tsx`, `PastWorkoutScreen.tsx`, `WorkoutLibraryScreen.tsx`, `PlannedWorkoutDetailScreen.tsx`, `SavedWorkoutEditorScreen.tsx`) |
| Account settings | `src/features/settings/SettingsScreen.tsx` |
| Coach presentation & workout actions | `src/features/coach/CoachHome.tsx`, `ShadcnChat.tsx`, `SharedCoachChat.tsx`, `useCoachWorkoutActions.ts` |

Keep view state inside features, workout serialization and merge rules inside the
session model, and authorization/domain rules in the existing Convex modules.
Do not create a second web backend. Plan and workout libraries use the indexed, paginated owner queries
`plannedWorkouts.listMine` and `sessions.listMineSummaries`.

The session model preserves stable client set IDs across retries. Three-way
reconciliation brings in remote exercises and sets, preserves pending removals,
and merges remote weight edits with local rep edits. Partner saves also send
baseline metrics to the existing server conflict handler.

## Routes and behavior

- `/app/` and `/app/dashboard`: Home, with weekly activity, targets, muscle map,
  recent workouts, weight logging, and community activity.
- `/app/coach`: Chat, with streaming responses and actions to open workouts or
  exercises and add exercises to the active workout. The **Chat style** selector
  offers Classic chat and shadcn chat. Both share the current thread, models,
  history, and workout actions. The shadcn view uses Message Scroller, Trace,
  and Code Block for streaming replies and expandable tool input/output. Its
  layout follows the upstream shadcn Chat example, with unmodified Base Maia
  primitives in `src/features/coach/shadcn-ui/`, isolated from the existing
  Coach styles. SGym visualizations render inside assistant messages; the
  selected style is saved in this browser.
- `/app/settings`: name, shared appearance preference, body-map account preference,
  private profile, blocked athletes, profile photos, account deletion, Labs, and sign-out.
- `/app/session`: current workout, autosave, rest timer, linked workouts, partner
  set editing, and finish/discard controls.
- `/app/sessions`: paginated workout history (search filters loaded pages).
- `/app/sessions/:id` and `/app/sessions/:id/edit`: summary and completed editing.
- `/app/planned-workouts`: paginated saved plans.
- `/app/planned-workouts/:id`: plan details and **Use in current workout**.
- `/app/exercises`, `/app/exercises/new`, `/app/exercises/:id`, and
  `/app/exercises/:id/edit`: library, creation, progress, and editing.
- `/app/profile`, `/app/users/:id`, `/app/leaderboard`: profiles and community.
- `/app/labs/agents`: agent comparison.
- `/app/labs/coach-review`: run read-only Coach test cases against live account data, switch between model results, inspect rendered cards and tool traces, and export reviews. Results remain in page memory until exported. This uses the production prompt with writes disabled, not controlled fixtures or the iOS settings/picker modes.

In-app navigation waits for pending workout saves and stays in the editor if a
save fails. Browser Back also attempts to flush pending edits on unmount.

Chat workout-plan cards include per-exercise accept/reject controls and a button
to add the remaining exercises to the current workout (or start one). Rejected
exercises are excluded. Both Chat styles and the saved-plan detail page use the
same import flow. Accepted exercises retain planned values as suggestions;
importing does not log completed sets.

Starting a plan adds its exercises to the existing active workout or creates one.
Suggested sets are logged only when explicitly accepted. Plan selection and
resolved suggestions persist in browser session storage for that session; they
are not synced between devices. Exercise icon generation uses the saved exercise
and continues in the backend after leaving the page. Completion notices appear
across web screens and can be dismissed.

Liquid Glass comes from [Liquid Glass UI](https://liquidglass.onemorethink.dev/docs),
installed with `npx shadcn@4.24.1 add https://liquidglass.onemorethink.dev/r/liquid-glass.json`
into `src/components/liquid-glass/`. Those files are copied verbatim (and left out
of ESLint): customize glass only through props and classes. The phone tab bar
(`CompactTabMenu`) and Home's Start session button use it so far.

## Remaining differences from Swift

This is substantial feature alignment, not complete parity. Native Live
Activities, widgets, haptics, and simulator Labs remain native.
Strength sets use collapsible reps and weight rulers, an lb/kg plate-loading editor, and previous-workout charts. Holds, cardio, and activity sets have minute/second inputs and a stopwatch; holds also support added weight. Workout rows, history suggestions, and charts use the selected weight unit while saves remain in pounds. Sign-in-provider linking and MCP-token settings still need corresponding web flows. Body-map preference is saved to the shared
profile, but the web map currently uses its existing silhouette. The Coach presentation remains in the existing
`HomeDashboard.tsx` module and can be extracted independently later.

## Validation and deployment

```sh
npm run build
npm run lint
# From the repository root:
npx tsc -p convex/tsconfig.json --noEmit
node scripts/regression/WebSwiftParityRegression.mjs
node scripts/regression/WebCoachPlanActionsRegression.mjs
node scripts/regression/WebNavigationSaveRegression.mjs
node scripts/regression/WebAppRoutingRegression.mjs
node scripts/regression/SessionInviteRegression.mjs
```

Deploy the updated Convex functions to the environment used by
`VITE_CONVEX_URL` before releasing the saved-plan library. Development validation
does not deploy production. Web deployment remains the existing
`.github/workflows/deploy-web.yml` workflow.
