# Sasha's Gym MCP Gateway

Auth-aware MCP endpoint for this Convex deployment, using
[`convex-mcp-gateway`](https://www.npmjs.com/package/convex-mcp-gateway).

## Endpoints (production)

| URL | Purpose |
|---|---|
| `https://your-deployment.convex.site/mcp` | MCP Streamable HTTP |
| `https://your-deployment.convex.site/.well-known/oauth-protected-resource/mcp` | OAuth protected-resource discovery |

Anonymous calls receive `401` with:

```http
WWW-Authenticate: Bearer resource_metadata="https://your-deployment.convex.site/.well-known/oauth-protected-resource/mcp"
```

## Tools

All tools require a signed-in Convex Auth identity.

### App links

Workout reads and successful workout edits return a `link` for the referenced
session. Recent workouts and exercise history include a link per session. The
unfinished-workout lookup includes a link when a workout is active.
`sgym_start_session` returns a link to the workout it started or resumed. Exercise
search, list, details, progress, creation, and recommendations return links
alongside the exercise. Saving or revising a plan returns a link to that plan.

Share the returned URL with the record's name as the link text. The
`https://sgym.fyi/app/…` URLs open Fast Gym on supported iOS devices and
otherwise open the web app. Access to workouts and plans follows the destination
app's existing sign-in and ownership checks.

### Read

- `sgym_whoami`
- `sgym_app_versions` — owner only (`convex/ownerAccess.ts`); every other account gets `Forbidden`. Returns `rows` (one per user and client app: `name`, `email`, `platform`, `app`, `appVersion`, `buildNumber`, `osVersion`, `lastSeenAt`, `joinedAt`), `summary` (distinct users per platform, app, and version), `platforms`, and `totalUsers`, `trackedUsers`, `unknownUsers`, `truncated`. Users whose app predates version tracking appear with `null` platform and version (unknown / pre-tracking). Registered on the internal `mcp:appVersions` handler, so a client cannot supply its own caller. Clients report builds through `appVersions:report`; run `npm run test:app-versions`.
- `sgym_recent_sessions`
- `sgym_calendar_summary`
- `sgym_get_body_weight` — the signed-in user's logged weigh-ins (`userWeightEntries`, the data behind the app's weight progress), newest first. Optional `unit` (`lb` or `kg`, default `lb`; Coach fills in the user's preferred unit from the app settings snapshot) and `limit` (default 5, max 30). Returns `hasEntries`; when true, `latest`, `previous`, `changeSincePrevious`, `changeSinceOldestReturned`, and `entries`. Each entry has `weight` and `unit` (as requested), `weightLb`, `weightKg`, and an ISO-8601 `recordedAt`. With no weigh-ins it returns `hasEntries: false` and a message instead of guessing. Use it for BMI and other calculations that need body weight.
- `sgym_unfinished_session` — active workout summary (`hasUnfinished`, and when true `session.id`, `startedAt`, `durationMinutes`, `status`) plus `title`, `notes`, and `exercises` in order. Each exercise has `sessionExerciseId`, `exerciseId`, `name`, `exerciseType`, `order` (1-based position), `notes`, and `sets`. Each set has `setId`, `order` (1-based position), `kind`, `reps`, `weightLb` (pounds), `durationMinutes`, `durationSeconds`, `distanceMiles`, `calories`, `effort`, `quality`, `completed`, and `notes`. `completed` is true when the set has logged work. No active workout returns `{ hasUnfinished: false }`. Call `sgym_start_session` to begin one.
- `sgym_exercises`
- `sgym_exercise_list`
- `sgym_exercise_details`
  - Unique lexical matches skip workout-history ranking, including names that differ only in capitalization or punctuation. Usage only breaks ties between equally good name matches. Muscle details fetch the linked muscle records and shared categories directly rather than scanning the entire taxonomy.
- `sgym_exercise_progress`
  - Accepts an optional `exerciseId` returned by an earlier tool result, alongside `exerciseName`. IDs skip fuzzy name resolution and remain stable if the exercise is renamed. Archived or missing exercises return `null`; session history remains scoped to the authenticated caller. Canonical names also use an indexed exact-name shortcut before fuzzy matching.
- `sgym_training_load`
- `sgym_weekly_focus`
- `sgym_muscle_overview`
- `sgym_workout_recommendation`
- `sgym_bodymap`

### Write

- `sgym_create_exercise` — create a library exercise after confirming it is not a duplicate
- `sgym_set_body_weight` — log a weigh-in for the signed-in user through the same validation as the app (`home.addWeightEntry`: stored in pounds rounded to 0.1, above 0 and at most 1400 lb). `weight` plus optional `unit` (`lb` or `kg`, default `lb`) and optional ISO-8601 `recordedAt` (default now, no more than a day ahead). An identical undated call within a minute returns the existing entry with `created: false`. Output: `created` and `entry` (`id`, `weight`, `unit`, `weightLb`, `weightKg`, `recordedAt`). Coach calls it only when the user states their weight. Not available to guests.
- `sgym_start_session` — start the signed-in user's active workout the same way the app's Start session button does (`home.createSession`). Optional `title` (up to 120 characters) and `notes` (up to 2000) are stored only when a new workout is created; longer text is shortened. Optional `startedAt` is a unix millisecond timestamp, otherwise the workout starts now. If an active workout already exists, the tool returns that session unchanged, so a linked workout and its partners stay attached. It does not log sets or edit completed history. Output: `sessionId`, `startedAt`, `status` (`active`), `title`, `notes`, `created`, and `link`.
- `sgym_add_exercise_to_unfinished_session` — add an exercise with a blank starter set to the signed-in user's latest active session; call `sgym_unfinished_session` first and use an exact `exerciseName` from `sgym_exercises`. If there is no active workout, call `sgym_start_session` first. It does not start a session, is safe to retry, and mirrors the exercise to an active linked workout.
- `sgym_suggest_sets_in_unfinished_session` — send pending set suggestions directly to Fast Gym's active workout. Pass the `sessionExerciseId` from `sgym_unfinished_session` and an ordered `sets` array. Each set takes `reps` and optional `weightLb` for strength, `durationSeconds` for holds, `durationMinutes` for activity, or `durationMinutes` and optional `distanceMiles` for cardio. Use `role: "warmup"` for warm-ups. The response contains the queued `suggestions` with their IDs. The active-session read exposes pending suggestions under `setSuggestions`. The user accepts or dismisses each suggestion in Fast Gym. This tool only appends suggestions. It creates no plan and logs no sets.
- `sgym_add_set_to_unfinished_session` — add a set to an exercise already in the active workout. Input: `sessionExerciseId` or exact `exerciseName`, plus optional `reps`, `weightLb` (pounds), `durationMinutes`, `distanceMiles`, `calories`, `effort`, `durationSeconds`, `quality`, and `notes`. Output: `sessionId`, `sessionExerciseId`, `exerciseId`, `exerciseName`, `inserted`, and `set` (same set fields as `sgym_unfinished_session`). A trailing blank set is reused. Filling a strength set also leaves the app's blank trailing set.
- `sgym_update_set_in_unfinished_session` — change one set in the active workout. Input: `setId`, or an exercise (`sessionExerciseId` or exact `exerciseName`) plus `setOrder` (1-based), and any of the set value fields, `notes`, or `completed` (`false` clears the set). Output: `sessionId`, `sessionExerciseId`, `exerciseId`, `exerciseName`, `appendedEmptySet`, and `set`.
- `sgym_remove_set_from_unfinished_session` — remove one set from the active workout. Input: `setId`, or an exercise plus `setOrder`. Output: `ok`, `sessionId`, `sessionExerciseId`, `setId`.
- `sgym_update_unfinished_exercise_notes` — replace one exercise's notes. Input: `sessionExerciseId` or exact `exerciseName`, and `notes` (empty string clears it). Output: `sessionId`, `sessionExerciseId`, `exerciseId`, `exerciseName`, `notes`.
- `sgym_remove_exercise_from_unfinished_session` — remove one exercise and its sets. Input: `sessionExerciseId` or exact `exerciseName`. Output: `ok`, `sessionId`, `sessionExerciseId`, `exerciseId`, `exerciseName`.
- `sgym_reorder_unfinished_session` — reorder the active workout. Input: `sessionExerciseIds` or `exerciseNames`, listing every current exercise exactly once in the desired order. Output: `sessionId` and `exercises` (`sessionExerciseId`, `exerciseId`, `name`, `order`).
- `sgym_finish_unfinished_session` — finish the active workout the same way the app does (empty sets are dropped). Input: none. Output: `sessionId`, `status` (`completed`), `startedAt`, `endedAt`, `totalSets`, `totalDurationMinutes`.

These active-workout tools, other than `sgym_start_session`, only change the signed-in user's latest active session. They error with `No active workout. Call sgym_start_session first.` when there is no active workout, and they do not create a session or edit completed history.
- `sgym_log_session` — append a completed historical workout (never touches the active session)
- `sgym_session_details` — fetch one owned workout by exact `sessionId`, with ISO start/end timestamps, notes, and the complete exercises/sets payload. Read this before replacing exercises so unchanged entries and notes are preserved.
- `sgym_delete_session` — delete one owned workout by exact `sessionId` (completed, active, or cancelled), only after the user requests deletion. Returns `{ ok: true, sessionId, backupId }`. The authenticated internal handler saves the session's original document, exercise entries, and sets to `recentlyDeletedSessions` before removing live records, unlinking any partner workout, and clearing its recommendation-cache entry. Partner workouts remain intact. App deletions use the same backup path. Original IDs, timestamps, notes, metrics, and photo storage references are retained with `userId`, `originalSessionId`, and `deletedAt`. Backups have no automatic expiry and are available for manual recovery through the Convex dashboard; no restore UI or MCP restore tool is included. Account deletion erases these backups and their photos. If backup or deletion fails (including snapshot size limits), the transaction leaves the workout intact. Run `node scripts/regression/McpDeleteSessionRegression.mjs` for regression checks.
- `sgym_edit_session` — edit a completed historical workout in place by `sessionId` from `sgym_recent_sessions`. Use `startedAt` and `endedAt` (ISO-8601 timestamps) to change the start and end date/time independently; for a date-only change, preserve that endpoint's existing time-of-day. Metadata-only edits do not require resending exercises. `exercises` lists only the exercises to change; omitted exercises stay as they are. Per exercise, `addSets` appends sets, `updateSets` edits or removes (`remove: true`, `set: null`) single sets by 1-based `setNumber` from `sgym_session_details`, `sets` replaces all sets or adds a new exercise, and `remove: true` with `sets: null` deletes the exercise. Any unknown name or invalid change aborts the whole edit. Never touches the active session or another user's workouts.
- `sgym_plan_workout` — save a planned workout and agent comments for display in the signed-in user's coach chat; pass `userQuestion` with the user's request (for example, `Plan a workout for today`) to show before the workout card, and pass `plannedBy` (for example, `Claude Agent`) when known. The result includes a `link` to the plan. After a successful save, give the user that link so they can open the saved plan in SGym. This does not create a workout session.
- `sgym_revise_plan` — change part of an owned saved plan in place by `planId`, without resending it. `changes` lists only the exercises to change, matched by current `exerciseName`: `replaceWith` swaps the exercise in the same position, `sets` replaces its sets, `notes` its notes, and `remove: true` deletes it. A swap without `sets` keeps the rep scheme and drops the old weights. `addExercises` appends exercises or inserts each after `afterExerciseName`. `title` and `comments` are optional. Unknown names, an empty result, invalid set metrics, or another user's plan abort with no change. Covered by `node scripts/regression/CoachAgentRegression.mjs`.

## Per-muscle overview

`sgym_muscle_overview` returns every muscle group in the library for a rolling window. `sgym_weekly_focus` reports muscle categories only. Its default is a rolling seven-day window. Pass `period: "thisWeek"` and an IANA `timeZone` to count completed workouts since Monday at local midnight.

Arguments:

| Argument | Default | Meaning |
| --- | --- | --- |
| `days` | `7` | Window length. Clamped to 1–365. |
| `directSetThresholdPercent` | `50` | Activation cutoff for `directSets`. Clamped to 0–100. |
| `includeUnfinishedSession` | `false` | When true, the latest active workout is included even if it started before the window. |

A set counts only when it is non-blank: strength with reps or weight above 0, a hold with duration, cardio with duration or distance, or activity with duration. Sets with 0 reps and 0 weight are skipped.

Output:

```json
{
  "days": 7,
  "since": "2026-10-01T18:00:00.000Z",
  "directSetThresholdPercent": 50,
  "includeUnfinishedSession": false,
  "unfinishedSessionIncluded": false,
  "perMuscleTargetsSupported": false,
  "categoryTargetPeriodDays": 7,
  "lastTrainedOlderSessionLimit": 120,
  "targetsNote": "Weekly set targets are stored on muscle categories, not individual muscles. ...",
  "muscles": [
    {
      "id": "<muscleGroups id>",
      "name": "Rear Delts",
      "categoryId": "<muscleGroupCategories id>",
      "categoryName": "Shoulders",
      "directSets": 4,
      "weightedSets": 3.2,
      "targetSets": null,
      "remainingSets": null,
      "categoryTargetSets": 10,
      "categoryCurrentSets": 4,
      "categoryRemainingSets": 6,
      "lastTrainedAt": "2026-10-08T18:00:00.000Z",
      "exercises": [
        {
          "exerciseId": "<exercises id>",
          "exerciseName": "Face Pull",
          "activationPercent": 80,
          "directSets": 4,
          "weightedSets": 3.2
        }
      ]
    }
  ]
}
```

- `directSets` counts non-blank sets in the window whose activation for that muscle is at least the threshold.
- `weightedSets` is non-blank window sets multiplied by activation percent, including muscles under the threshold. Values are rounded to two decimals.
- Muscles with no work are included with `0` sets and an empty `exercises` array.
- `exercises` lists only window contributors (and the active workout when it is included), sorted by weighted sets.
- `lastTrainedAt` is the newest session start, inside or outside the window, that gave the muscle activation above 0 on a non-blank set. After the window, at most `lastTrainedOlderSessionLimit` older completed sessions are searched, newest first, and the search stops once every muscle that the library can train has a timestamp.
- `targetSets` and `remainingSets` are always null. Set goals are stored on categories. `categoryTargetSets` is the user's active muscle goal for that category, or the category default. `categoryCurrentSets` uses the same primary-category credit as `sgym_weekly_focus` (each exercise's sets go to its highest-activation category) and is compared with that weekly goal even when `days` is not 7.
- Unknown callers get `null`.

## Workout recommendations

`sgym_workout_recommendation({maxExercises?: number})` returns broad evidence for
the receiving agent to prioritize. It includes **all muscle categories**, their
seven-day targets, deficits, priority scores, and recent-training flags, plus
**up to 100 exercise options by default**. Set `maxExercises` to an integer from
1–200 to adjust this cap. `coverage` reports `totalCandidates`,
`returnedCandidates`, and `truncated`; increase the cap when needed.

Options are deduplicated across categories and include every exercise with at
least 25% activation in any category, subject to the response cap. Archived
exercises are excluded. Recently trained and zero-target categories remain
available; the receiving agent decides the final workout, volume, and priorities.
Each option includes all positive `categoryActivations`, `exerciseType`,
`trainedRecently`, `hasHistory`, `sessionCount` over 90 days, `lastPerformedAt`,
and the latest meaningful logged set metrics in `lastPerformance`.

Weekly volume credits the highest-activation category, matching weekly focus.
The 48-hour recent-training signal also considers secondary categories with at
least 50% activation. This is a history heuristic, not a measurement of physical
recovery. Explicit user goals override defaults. Only the caller's completed
workouts within the last 90 days contribute; active, cancelled, future, blank,
and other users' workouts do not contribute.

Starting strength suggestions keep the logged set count (capped at six), use the
most common working weight, and base reps on the lowest working set at that
weight. Every working set must reach 12 reps before suggesting a load increase
and a return to eight reps. Bodyweight progression adds one rep. Without usable
strength history, weight stays `null`. Cardio/activity use
`suggestedDurationMinutes`; holds use `suggestedDurationSeconds`, with `null`
reps/weight. Timed suggestions repeat the shortest logged duration, or suggest an
easy starting duration when no usable duration is logged. The receiver should
adapt these suggestions to the user's constraints rather than treating every
option as part of one workout.

The result includes `historyDays`, `completedSessionsAnalyzed`, `recoveryHours`,
and `warnings` alongside `windowDays`, `focus` (all categories), and `plan`
(exercise options). Reads fail explicitly if history exceeds 120 completed
sessions, 100 exercises/session, 1,000 sets/session, or 12,000 total rows. Library
limits are 256 categories, 256 active goals, 512 muscles, 4,000 activations, and
1,000 exercises. History reads never silently truncate. Reads run once per owned
session; no cross-user exercise-history scans are used. The handler is internal
so the authenticated MCP gateway or signed-in coach supplies the caller identity.

Run `node scripts/regression/McpRecommendationRegression.mjs` for recommendation,
coverage, and caller-isolation checks.

## Visual bodymap UI (MCP Apps)

`sgym_bodymap` uses one reusable, map-focused app at `ui://sgym/bodymap`,
retrieved with `resources/read` as `text/html;profile=mcp-app`. `resources/list` exposes the
resource, and the tool's `_meta.ui.resourceUri` points to it. The template
contains both anatomy variants and no user data or external assets. The app
displays one map, preferring male anatomy when present; female-only results
display their first map. It omits headings, legends, labels, and detail text so
the body map fills the UI. The host supplies this call's configuration through
`ui/notifications/tool-result` after the app's `ui/initialize` handshake. Tool
results still include every requested map and all muscle data in JSON text and
`structuredContent` for the agent to interpret. Clients without UI support can
analyze the same full result.

This follows the [official MCP Apps resource and communication conventions](https://apps.extensions.modelcontextprotocol.io/api/documents/overview.html).
A connector exposing only tools cannot fetch or display resources merely because
a tool returns a URI; its host must implement MCP resource retrieval and MCP Apps.

```json
{
  "visualization": "comparison",
  "maps": [
    { "title": "Today", "gender": "male", "period": { "start": "2026-10-12", "end": "2026-10-13" } },
    { "title": "Previous week", "gender": "female", "period": { "start": "2026-10-05", "end": "2026-10-12" } }
  ],
  "options": { "view": "both", "normalization": "perDay", "showLegend": true, "syncSelection": true }
}
```

Each map uses exactly one source: caller-supplied `data`, library `exerciseName`,
or connected `period` (or rolling `days`, default 7). All connected reads belong
to the authenticated caller. The Convex handlers are internal; caller identities
are injected by the authenticated MCP gateway or the signed-in coach, not
accepted through public client queries. UTC date-only values mean midnight; timestamps must
include `Z`. Starts are inclusive and ends exclusive. Windows must be positive
and at most 31 days. Only completed sessions contribute. A meaningful set credits
each activated muscle by `activationPercent / 100`, using the existing countable
set rules and a default activation of 100% for legacy missing values. Returned
`lastTrainedAt` and `mostCommonExercise` describe the chosen window only.

The data tools work independently of UI:

- `sgym_get_muscle_activation({period?, days?})`: weighted sets, period length,
  workout count, and per-muscle metadata.
- `sgym_get_exercise_muscles({exerciseName})`: activation percentages with stable
  region IDs.
- `sgym_get_training_comparison({baseline, comparison, options?})`: signed
  comparison-minus-baseline values, including normalization when requested.

For visualization, `single` accepts one map; `comparison` accepts two to four
maps; `difference` accepts exactly two maps, baseline first. Difference values
are calculated after normalization and include both source values in metadata.
`perDay` divides by the precise elapsed days. `perWorkout` divides by completed
workouts and rejects an empty window instead of inventing a denominator. Supplied
maps must provide positive `days` or `workouts` when requesting that normalization.
Read limits fail explicitly rather than silently truncate a comparison (100
sessions, 100 exercises/session, 1,000 sets/session, 6,000 reads/map and 12,000
reads/request for connected activation data).

```json
{
  "maps": [{
    "title": "Planned activation", "gender": "female",
    "data": [
      { "muscleId": "pectoralis_major", "value": 0.8 },
      { "muscleId": "biceps_brachii", "value": 0.5 },
      { "muscleId": "quadriceps", "value": 0.9 }
    ]
  }],
  "options": { "mode": "activation", "minValue": 0, "maxValue": 1, "showLabels": true }
}
```

Options support `front`, `back`, or `both`; activation, trainingVolume, recovery,
strength, or anatomy modes; heatmap, diverging, categorical, status, or monochrome
scales; explicit increasing min/max bounds; initial selection, interactivity,
and synchronized selections. Legacy `showLabels` and `showLegend` fields remain
accepted for compatibility but do not add text to the compact UI. Recovery
defaults to status colors
(low red, high green); anatomy defaults to monochrome. Recovery/strength are
supplied metrics, not inferred medical readiness or a strength score. Difference
uses a diverging scale (blue decreased, gray unchanged, orange increased). Side by
side maps share one color domain and ignore per-muscle maximums for consistent
comparisons. Single maps may use positive per-muscle `maxValue` to color relative
to a target; `label` and `metadata` remain caller-provided display information.
Missing values stay gray. Unknown muscle IDs, duplicate overlapping aliases,
non-finite values, and more than 100 supplied muscle entries fail validation.

`convex/bodymapModel.ts` owns stable IDs, aliases, comparison math, and colors;
`bodymapApp.ts` owns the browser renderer/interaction bridge; `bodymapUi.ts`
packages the resource and legacy adapters; `bodymapData.ts` provides SGym training
values. Geometry stays in the generated `bodymapPaths.ts`, whose source of truth
is the existing web `BodySvg.tsx`; regenerate it with
`node scripts/extract-bodymap-svg.mjs`. No parallel set of SVG assets is introduced.
The renderer and color function are compiled into the checked-in
`bodymapBrowserBundle.ts` with `npm run bodymap:build`. Run it after editing either
browser source; the root Convex dev/deploy scripts run it automatically. The HTML
embeds this complete browser bundle as data. Do not serialize server-bundled
functions with `Function.toString()`: Convex's name-preserving minifier injects
helpers outside those functions, causing a runtime `ReferenceError` in the iframe.
`node scripts/regression/McpBodymapRegression.mjs` checks bundle freshness and executes
the resource script after a minified, name-preserving server build.

Chest expands to `pectoralis_major_lower` and `pectoralis_major_upper`.
`biceps_brachii`, `triceps_brachii`, `latissimus_dorsi`, `deltoid_anterior`,
`deltoid_lateral`, `deltoid_posterior`, `rectus_abdominis`, `obliques`, `forearms`,
`hamstrings`, `quadriceps`, `gluteus_maximus`, `trapezius`, `calves`, and
`erector_spinae`, and `neck` are the other region IDs. SGym display names remain accepted.
The female SVG combines upper/lower chest and front/side delts; each combined
region uses the supplied value with greatest absolute magnitude and highlights
when either represented region is selected. The UI explicitly states this
geometry limitation. Labels allow selection of each logical muscle separately.

Click/keyboard activation toggles selection; hover/focus shows values and
metadata. Local events are `sgym:muscle-click`, `sgym:muscle-details`, and
`sgym:selection-change`. Compatible hosts receive selected muscles, map titles,
and selected values via `ui/update-model-context`, so the next assistant turn
can address them. No message or assistant turn is triggered automatically.
Host capabilities are checked, non-parent messages are ignored, requests time
out, resizing is reported, and teardown removes the bridge. `interactive:false`
disables selection and detail interactions.

Legacy `mode:weekly`/`mode:exercise`, `gender`, `days`, and `exerciseName` arguments
remain accepted, with the same new configuration result shape. Weekly visualization
now uses per-muscle weighted sets; category target progress remains available from
`sgym_weekly_focus`. Do not mix legacy arguments with `maps`. The female weekly and
male/female exercise resource URIs still work through adapters to this renderer.
The main resource now waits for a tool result instead of reading weekly user data.
The existing web `<sgym-bodymap>` and native components are unchanged; this work
refactors the MCP renderer rather than replacing those runtimes with an iframe.

Run `node scripts/regression/McpBodymapRegression.mjs` for resource/auth, output schema,
standalone data, normalization/difference, query bounds, and escaping checks.

## Personal access tokens

Signed-in users can open **Account → MCP connections** in the iOS app and
create a personal MCP access token. The raw token is shown only once, stored
hashed in Convex, expires after 90 days, and can be revoked from the same
screen.

The same token manager is available on the web at:

`https://your-deployment.convex.site/mcp/connect`

Sign in with the existing email/password account, then use **Create access
token** and **Copy token**.

### Usage counter

Every authenticated `tools/call` for a catalog tool adds one to the caller's
counters in [mcpUsage.ts](mcpUsage.ts). Only the tool name, connected client
label, UTC day, count, and last-used time are stored, never arguments or
results. Handshakes, listings,
and requests the gateway rejects are not counted. Daily rows are kept for 90
days, the all-time total stays, and both are erased with the account. The iOS
MCP connections page reads the signed-in user's own numbers through
`mcpUsage:mine`. Run `npx vitest run convex/mcpUsage.test.ts` after changes.

## Gemini OAuth setup

Gemini requires standard OAuth client credentials. In Gemini, enter the MCP
URL and copy its **redirect URI**. Open the web page above, paste that redirect
URI into **Register a Gemini client**, and click **Generate Gemini
credentials**. Paste the resulting client ID and secret back into Gemini.
Gemini will then open the Sasha's Gym sign-in page. After sign-in, approve the
consent screen before Gemini receives a user-scoped MCP access token and
refresh token.

OAuth access tokens expire after one hour. Gemini can use the refresh token to
obtain a new access token without asking the user to sign in again. The
`/oauth/revoke` endpoint is available for unlinking and revocation.

For an MCP client that supports manually supplied bearer tokens, use:

```http
Authorization: Bearer <token-created-in-the-app>
```

The token is scoped to the user who created it and authorizes the tools listed
above for that user only. Write tools still enforce ownership checks
server-side. It is not a Convex signing key and must not be committed to
source control.

## Cursor / Claude config

```json
{
  "mcpServers": {
    "sgym": {
      "url": "https://your-deployment.convex.site/mcp"
    }
  }
}
```

## Auth notes

- JWT validation uses `auth.config.ts` (issuer = `CONVEX_SITE_URL`).
- OAuth discovery is configured via `mcp.setupOAuth`.
- Convex Auth exposes JWKS + an advertised authorize URL, but **not** a
  full OAuth token endpoint / Dynamic Client Registration surface.
- MCP clients that already have a Convex Auth access token can send
  `Authorization: Bearer <token>`.
- Browser clients that require OAuth client registration (such as the Gemini
  screen) still need a complete external OAuth AS (Clerk, Auth0, Pocket-ID).
  The in-app token is for clients that let you supply a bearer token directly.
  Re-run the canonical production setup with:

```sh
npx convex run mcp:setupOAuth '{}' --prod
```
