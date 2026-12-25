# Sasha's Gym

Sasha's Gym is a workout-tracking application with native iOS and Android apps, a shared Convex backend, a web client, and a separate Jev Chat tool interface.

This repository contains several related applications. Start with the section for the surface you are working on; the commands below are intentionally scoped to each directory.

- [Open-source setup and release checklist](docs/open-source-readiness.md) walks through running the web app on a fresh Convex deployment and tracks what remains before publishing.
- [SGym iOS product overview](docs/fastgym-feature-catalog.md) describes the current app’s features and behavior.
- [Codebase map](docs/codebase-map.md) points to each runtime, feature entry point, backend, and test suite.
- [iOS and web Coach parity tracker](docs/ios-web-coach-parity.md) records flexible response component comparisons and remaining checks.
- [Agent guide](AGENTS.md) covers repository rules, ownership, and validation.

## Repository map

| Directory | Purpose |
| --- | --- |
| `ios-legacy/` | SGym 2.x: the SwiftUI app, widgets, and the `scripts/` regression checks. Kept buildable for emergency 2.x fixes. |
| `ios/` | SGym 3.0 (Fast Gym), the UIKit app that ships on the App Store. It talks to the same Convex backend and does not share code with `ios-legacy/`. See [`ios/README.md`](ios/README.md). |
| `ios/ScrubLab/` | A playground for trying designs and sensitivity models for drag-to-adjust set values. Run it standalone or open Scrub Lab from Fast Gym’s Advanced settings. See [`ios/ScrubLab/README.md`](ios/ScrubLab/README.md). |
| `android/` | Native Android app (Kotlin, Jetpack Compose, Hilt) on the shared Convex backend, with email/password sign-in. See [`android/README.md`](android/README.md). |
| `convex/` | Shared Convex functions, schema, authentication, and generated backend types. |
| `web/` | Vite/React web client deployed to Cloudflare Workers. |
| `landing/` | Astro marketing website for `sgym.fyi`, deployed as the `gymapplanding` Cloudflare Worker. |
| `jev-chat/` | Standalone chat-shaped command bar that connects to tools through MCP. |
| `chat/` | Standalone shadcn/ui chat app that streams replies from OpenRouter through its own Cloudflare Worker. See [`chat/README.md`](chat/README.md). |
| `shared/` | Assets and code shared by the app surfaces. |
| `docs/` | Release notes, implementation notes, research, and operational runbooks. |
| `ios-legacy/scripts/` | Focused Swift, JavaScript, and Python regression checks. |

## Prerequisites

- Node.js for the root and web projects.
- Xcode with the iOS 26 SDK for native iOS builds and TestFlight archives.
- Ruby and Bundler for the Fastlane release lane.
- A Convex account/deployment for local backend development.
- `pnpm` 11 and Node.js 24+ only if working on `jev-chat`.

## Backend setup

Install the root dependencies and start a Convex development deployment:

```sh
npm install
npm run convex:dev
```

See the [open-source setup guide](docs/open-source-readiness.md) for web and authentication setup.

## Fast iOS

[`ios/FastGym.xcodeproj`](ios/FastGym.xcodeproj) is the UIKit app that ships on the App Store as **SGym 3.0** (bundle `com.oleksandrkre.sashasgymconvex`, replacing the SwiftUI app below). It covers the live workout, with on-demand history, saved-plan import, partner set editing, Coach, and exercise editing/icon generation. It also has Live Activities, Home/Lock Screen widgets, and opt-in Apple Health export. Open that project and run the `FastGym` scheme. It uses the production Convex deployment and requires a personal account. It does not build or link the `ios-legacy/` app. The native SGym app now reuses adapted copies of its UIKit workout pages, connected to SGym’s own stores; see [native UIKit integration](docs/native-uikit-workout.md). See [`ios/README.md`](ios/README.md) for feature boundaries, validation and remaining parity gaps.

## Native iOS

SGym 2.x, the SwiftUI app being replaced by `ios/`. Kept buildable for emergency 2.x fixes. Open [`ios-legacy/SGym.xcodeproj`](ios-legacy/SGym.xcodeproj) in Xcode and select the `SGym` scheme. The project also contains the `SashasGymWidgets` extension and an `InstallSmokeTest` scheme.

Active solo workouts use the adapted FastGym UIKit session and exercise-control pages. SGym retains its existing authentication, session stores, write queue, navigation, Live Activities, and completion/summary flow. Linked-partner workouts and completed edits retain their native views. See [native UIKit integration](docs/native-uikit-workout.md) for ownership, validation, and remaining feature gaps.

Swiping to delete a completed workout on the dashboard or Sessions list shows an **Undo** toast for five seconds. Undo restores the session immediately; deletion starts after that window, saving a recovery snapshot (including exercises, sets, and photo references) in Convex’s `recentlyDeletedSessions` table. Backups remain until account deletion. If deletion fails, the session returns to the list with an error message.

The checked-in iOS project currently targets iOS 26. Native builds and the TestFlight workflow therefore require an Xcode installation containing the iOS 26 SDK. Start the Convex backend and use Xcode for native Swift code, widgets, signing, and schemes.

After completing an iOS workout, **Done** leaves the summary immediately while saving continues. A glass toast shows saving progress on the summary and across the main tabs; a failed save keeps the local workout and offers **Retry** or **Back** to editing. Starting, replacing, or editing a workout waits for the pending save to finish. Run `python3 ios-legacy/scripts/SessionSaveNavigationRegression.py` to check dismissal, duplicate saves, and retry behavior.

Native workout Live Activities expire after 25 minutes without app touch interaction. Scrolling and touches anywhere in the app, including sheets, reset the timeout; Live Activity break controls also extend it. Expiry leaves the saved workout intact and passive refreshes do not restart the activity for that session. The app ends expired activities while running and checks again on activation and launch. iOS suspension can delay dismissal until the app runs again; exact background dismissal would require ActivityKit server push support.

During an active iOS workout, open **Session settings → Invite someone** to link with a person who follows you back. Linking starts immediately and reuses their active workout or creates a new draft. Exercise additions appear in both sessions, while weights and reps remain separate for each person. You can record both people’s sets from one phone. The switch at the top of an exercise shows **Me** or the partner’s name and profile photo, with the same set editor for both participants. Either person can stop linking from session settings; their recorded workouts remain intact. Blocking or unfollowing removes access to partner sets.

In **Edit Exercise → Exercise Type → Icon**, choose **Generate an icon** to create artwork from the saved exercise. The current exercise description guides the movement, pose, and equipment; when it is blank, the name and type provide the fallback. Three existing exercise illustrations are sent as style references. Generation runs in a scheduled Convex action, applies automatically, and shows a toast after the sheet is dismissed. If the app is suspended or closed, the result is delivered when it is next opened. This uses in-app completion toasts, not background push notifications. Native and web render the saved artwork.

When creating an exercise in native iOS, select **Generate an icon** in the icon picker and finish creating the exercise. Generation starts after the exercise is saved; the same completion toast appears when the artwork is ready.

Generation uses the existing `OPENROUTER_API_KEY` on the target Convex deployment (the legacy `openrouter` key is also supported). `EXERCISE_ICON_MODEL` optionally overrides `openai/gpt-image-2.5-flare`; the model must support OpenRouter’s Image API, reference images, and PNG output. The server converts black-on-white results into transparent masks for consistent tinting, then trims excess padding and centers the full silhouette at 95% of the canvas’s longest edge for consistent sizing. FastGym applies the same normalization to previously generated images when loading them. Keys stay server-side. Requests are limited to six per user in a rolling 24 hours, with one running request per user and exercise. Failed requests keep the existing icon, and results cannot replace a newer icon selection. Run `node ios-legacy/scripts/ExerciseIconGenerationRegression.mjs` for the background-job and authorization checks. Style-reference thumbnails are generated from existing native artwork by `python3 scripts/build-exercise-icon-references.py` (Pillow required).

## Web client

Configure the Convex endpoint:

```sh
cd web
cp .env.example .env.local
# Edit VITE_CONVEX_URL in .env.local, and set VITE_CONVEX_SITE_URL for a custom HTTP endpoint.
npm ci
npm ci --prefix ../chat
npm run dev
```

Other web commands:

```sh
npm run build
npm run lint
npm run preview
npm run deploy
```

The in-app Coach uses the same authenticated tool catalog as SGym MCP, including completed and active workout edits, saved workout plans, and exercise progress. Its bounded tool loop validates JSON and schemas before executing calls, rejects truncated calls, retains owned session/exercise references between turns, and renders saved plans and PR charts from tool data. Native and web clients send their time zone for date edits. See [Coach agent architecture](docs/coach-agent.md) for workflow details and validation commands.

Web Coach is available to every signed-in account. Each account has a weekly allowance of 10,000,000 AI tokens across model input and output, resetting Mondays at 00:00 UTC. The dashboard shows usage and remaining tokens. The web build also embeds source from `chat/` and requires `npm ci --prefix ../chat` from `web/`.

Native Coach streams new text with a brief fade and blur reveal, keeps short conversations above the composer, and shows skeleton cards while structured content arrives. Scrolling back pauses automatic following. Reduce Motion uses fades without blur or movement. **Show workout components** in the Coach menu replays an offline stream; `python3 ios-legacy/scripts/CoachStreamingPresentationRegression.py` checks partial cards and text arrival behavior on macOS.

The Coach status row pulses a sparkle for general replies and shows the body-map wave for muscle-related requests, tool activity, and results. Tap the row to inspect tool inputs and results, including completed, failed, or interrupted calls. Workout plan generation shows its own progress and training details. Reduce Motion keeps both indicators still. The offline demo includes a simulated tool call and preparation pause.

The production deployment is handled by [`.github/workflows/deploy-web.yml`](.github/workflows/deploy-web.yml). It deploys the `web/` app to Cloudflare Workers when changes land on `main`.

The Astro source for the root `https://sgym.fyi/` marketing site lives in [`landing/`](landing/). It deploys as the `gymapplanding` Worker and is served through the `LANDING` service binding in the `sgym-web` gateway. The gateway serves app assets and client routes under `/app`. Legacy app paths redirect there, and requests on the old domain redirect to `sgym.fyi` with the same path and query. Local web development also uses `/app/`.

To work on the marketing site, initialize its body-map submodule and install its dependencies:

```sh
git submodule update --init --recursive
npm ci --prefix landing/body-map
cd landing
npm ci
npm run dev
```

Build or deploy the landing Worker from `landing/` with `npm run build` or `npm run deploy`. The [landing deployment workflow](.github/workflows/deploy-landing.yml) builds and deploys it when `landing/**` changes on `main`. `PUBLIC_CLOUDFLARE_WEB_ANALYTICS_TOKEN` is optional; when set in the workflow environment, it enables Cloudflare Web Analytics.

Web routes:

| Route | Page |
| --- | --- |
| `/app/` | Training home and sign-in |
| `/app/coach` | AI coach |
| `/app/session` | Current workout and linked partner sets |
| `/app/sessions` | Searchable workout history |
| `/app/sessions/:id/edit` | Edit a completed workout |
| `/app/settings` | Account, preferences, and privacy |
| `/app/planned-workouts` | Saved workout plan library |
| `/app/exercises/new` | Create an exercise |
| `/app/exercises/:exerciseId/edit` | Edit an exercise and generate its icon |
| `/app/labs/agents` | Ask one question and compare agent harnesses |
| `/app/labs/coach-review` | Run and review read-only Coach cases across models |
| `/app/planned-workouts/:id` | Open an owned saved workout plan |
| `/app/dashboard` | Training dashboard |
| `/app/feed` | Community workout feed, personal records, and reactions |
| `/app/leaderboard` | Community rankings; athlete names open profiles |
| `/app/profile` | Signed-in user's profile |
| `/app/users/:userId` | Athlete profile, follow/block controls, weekly training, recent sessions |
| `/app/exercises` | Searchable exercise library with muscle group filters |
| `/app/exercises/:exerciseId` | Exercise progress, workout history, activation map, performer rankings |

Web follows Swift’s Home, Chat, and Settings navigation, preserving visited tab state and scroll position. Workout drafts and partner editing use the shared Convex APIs. See [`web/README.md`](web/README.md) for the architecture mapping, validation, and remaining parity gaps.

Web and Swift profile views include the shared weekly activity calendar, with week navigation and an expandable month view.

Profiles and personal exercise history require sign-in. Guests can browse the exercise library and activation data. These pages use the existing Convex APIs shared with the Swift app.

**Compare agents** is linked from the coach header and account menu. Signed-in users can run SGym's custom loop, SGym Pi Durable on a Cloudflare Durable Object, Vercel AI SDK `ToolLoopAgent`, and OpenAI Agents SDK `Runner` on the same model, instructions, training-history tools, and chosen answer budget. Agent responses stream into their cards as they arrive, and partial text stays visible if a run fails. An unchecked-by-default confirmation enables the expanded agents to edit a completed session's title, notes, start/end time, or duration when the prompt explicitly requests it; exercise and set changes are unavailable. Each selected expanded agent runs independently and may apply the requested edit. The optional current-coach control uses the production Coach prompt and shared read tools, with writes disabled and the same selected output budget. Results show answers, tool evidence, returned model, latency, model calls, and token use; names can be hidden for comparison, and a preferred answer and its evidence can be exported as JSON. Each run uses the existing weekly AI allowance. Comparisons start fresh and stay in page memory until exported.

Set `OPENROUTER_API_KEY` on the target Convex deployment, then deploy the backend before serving this web route. For development, ensure `VITE_CONVEX_URL` points to that development deployment; the checked-in local web configuration may point to production. Keys belong only in Convex environment settings. Codex, Vercel eve, and Cloudflare Think are researched deployment options, not aliases for the SDK lanes. See [Agent harness research](docs/agent-harness-research.md) for findings, tradeoffs, and the evaluation protocol. The lab reuses MCP definitions and authenticated domain reads and mutations locally; it does not benchmark MCP network transport. Live reads can change between independent agent runs.

Production comparisons are at `https://sgym.fyi/app/labs/agents`, using the production Convex deployment. Set `WEB_SITE_URL=https://sgym.fyi/app` in Convex so Google/Apple sign-in can return to the web app; keep `SITE_URL` on the Convex-site origin for existing MCP connection-page redirects. `node ios-legacy/scripts/WebAuthRedirectRegression.mjs` verifies both trusted destinations, mobile routes, and rejection of other origins.

Run `node ios-legacy/scripts/WebAppRoutingRegression.mjs` to verify the app prefix, legacy redirects, landing delegation, static-file errors, and sign-in return paths.

Run `node ios-legacy/scripts/AgentLabRegression.mjs` for fixture-based checks of the four in-process paths, identity enforcement, metadata-only session edits, quotas, provider failures, and accounting. Run `node ios-legacy/scripts/PiAgentRegression.mjs` after building `web/` to also exercise Pi in a local Cloudflare runtime. Pi requires a Worker deployment and two server settings; see [Pi Durable setup](docs/coach-agent.md#sgym-pi-durable-comparison). Development smoke tests successfully exercised the four in-process paths against OpenRouter on an empty-history account; this establishes connectivity, not comparative answer quality on real training history.

The native profile modal includes **Account settings → Labs → Muscle Pills**, a standalone exercise-list demo inspired by the reference pill navigation. Pecs, Lats, Delts, Quads, Biceps, Triceps, Abs, Calves, Hamstrings, Glutes, Traps, and Forearms use a horizontally scrolling row with a tinted Liquid Glass selection that can be dragged across categories; tapping a category or swiping the exercise pages keeps the pill and content synchronized. All is the initial selection and combines the exercises from every muscle category. Chips show text only and size to their labels with a 6-point gap. Labels stay fixed while the glass badge slides independently behind them. Tapping and releasing a chip selects it; dragging from any chip, including the selected one, scrolls the row without selecting it. Holding the selected badge for 0.3 seconds starts drag-to-select; holding it near either screen edge scrolls the category row in that direction, with progressively faster scrolling as it is pulled farther into or beyond the edge. The held capsule expands, leans with the drag, and springs to the nearest category on release. The pills sit above a bottom search field that filters the selected muscle’s demo exercises. Exercise checkmarks are local demo state. The session exercise listing uses the same glass chips above the native search field, including before search is activated. All, Dumbbell, Barbell, Machines, Cable, Smith, Calisthenics, Holds, Cardio, and Activity filter both search results and recommendations by exercise type; Tapping a chip immediately displays its exercise category while the glass badge animates independently; the catalog height does not inherit the badge spring. Horizontal swipes through the results page between exercise types and move the badge in sync. During a page swipe, the chip text slides continuously with the badge using fractional page progress, with no second centering animation after settling. Continuous swipe progress updates only the chip control. The current catalog page and its neighbors are prepared before swiping; the selected category and catalog height update when paging settles. Fast flings stop at the next page so each destination is ready before it appears. Recommended belongs to each category page and slides with its exercises, using that page’s type or muscle filter. Pages and horizontal rows use the full screen width, with 20-point margins before the first card and after the last. All displays horizontal exercise rows grouped by muscle; individual types use a grid. The session badge is 36 points tall and sits close to search. A filter button to the left of search toggles exercise types and muscle categories, resetting selection to All; the create exercise button sits to the right. Search narrows the selected type, and closing search preserves that type.

The native iOS app includes **Account settings → Labs → Weight & Reps**, a standalone preview of the compact set editor. Its expandable rulers support 0–600 lb and 1–50 reps, tap-to-select, editable values, optional presets, tick highlights, and hold-then-drag precision control. The picker follows system appearance, with a blue accent in light mode and orange in dark mode. It is separate from the existing Timer Ruler demo.

The native iOS app includes **Account settings → Labs → Progressive Blur**, with a scrolling exercise-card fixture and four bundled landscape photos selectable from the background menu. A Metal shader smoothly increases the blur over the bottom 220 points of the screen as photos scroll through it. Live sliders adjust blur height, strength, and easing, with the session app’s exercise filter chips above native bottom search for exercise names, section headings, or photo titles and captions. The demo works offline and includes a SwiftUI preview. Photo assets are sourced from Unsplash; see [`ios-legacy/SGym/Features/ProgressiveBlur/README.md`](ios-legacy/SGym/Features/ProgressiveBlur/README.md).

The native session uses one 161-point native blurred backdrop beneath the chips and search, with a separate 25% background fade. It replaces per-tile Metal passes and adapts to Reduce Transparency. The Progressive Blur Labs demo retains its shader. See [Current Session optimizations](docs/current-session-optimizations/README.md) for implementation and validation details.

To replay and record a defined sequence of real ruler gestures in the simulator, see [Ruler recording](docs/ruler-recording.md).

Native strength sessions use compact, expandable set rows with reps and weight rulers. Their session editor uses reusable UIKit rows and ruler cards, allocating rulers on first expansion and publishing scrubbing values after settlement. Exercise removal offers five seconds of Undo before deletion is committed. Strength charts include an estimated 1RM axis with the source set; previous performances expand ten at a time and fetch older history as needed. **Session settings → Legacy set controls** switches back to the previous editor; the preference persists on the device and both editors share the same saved sets. The ruler editor keeps its interactive glass Add set button mounted and inserts new sets immediately at their expanded size, without animating the initial layout. Expanding or collapsing an existing set moves the weight number and “lb” together between the compact summary and the weight card. Existing sets can still expand and collapse, with recent/best markers from exercise history. Rep markers show the latest and best reps at the selected weight. Crossing a historical record celebrates once; further edits above it update the existing banner without replaying confetti. Tap the trophy to replay the celebration. Timed activities keep their existing editor.

Planner-provided set suggestions replace contextual history suggestions for that exercise. Accepting or declining planned rows does not add contextual rows, including after the last planned row is resolved. Once the plan is resolved, the sparkle button can explicitly enable contextual suggestions again.

The native exercise pager uses FastGym's UIKit paging approach, hosting the existing SGym editors in reusable controllers keyed by exercise ID. It prepares the current editor and adjacent pages before a swipe, retains editor state when exercises are added or reordered, and commits selection when scrolling settles. Suggestion beams pause while paging and on neighboring pages. Progress charts use FastGym's layer-backed column rendering with SGym's existing history, metrics, colors, and record policy; unchanged column inputs retain their layers and labels. See [Current Session performance](docs/current-session-optimizations/README.md) for validation and profiling limits.

## Mockup Studio

[`tools/mockup-studio/`](tools/mockup-studio/README.md) is a standalone local Three.js tool for making phone mockup videos from screen recordings, with camera, lighting, and depth-of-field controls. Run `npm install` and `npm run dev` inside that directory. Local recordings and rendered outputs are ignored by Git.

## Import and export workout history

On iOS, Android, and web, open **Profile → Import data** and choose an SGym CSV or JSON export. Review workout dates, weight units, exercise matches, and possible duplicates before confirming. Workouts with unmatched exercises and possible duplicates are skipped. Coach remains available for screenshots and notes.

Use JSON for the most complete backup. Older CSV exports use the device time zone on iOS and Android and UTC on web. Select the export's time zone during review. Each file can contain up to 1,000 workouts and be up to 2 MB.

## Jev Chat

Jev Chat is an independent pnpm monorepo under `jev-chat/`. It is documented in detail in [`jev-chat/README.md`](jev-chat/README.md).

```sh
cd jev-chat
corepack enable
pnpm install
cp .env.example .env
pnpm dev
```

The Jev classifier requires `TYPESAFE_API_KEY`. The optional Sasha's Gym MCP connection uses `SGYM_MCP_URL` and `SGYM_MCP_TOKEN`. Never commit secrets from `.env`.

Common checks:

```sh
pnpm test
pnpm typecheck
pnpm lint
pnpm format:check
```

## Testing and validation

Run the checks relevant to the surface you changed. The native regression scripts are not all wired into an Xcode test target yet, so run them directly when applicable:

```sh
# From the repository root
for script in ios-legacy/scripts/*Regression.swift; do swift "$script"; done

python3 ios-legacy/scripts/LiveActivityInactivityRegression.py
node ios-legacy/scripts/SessionInviteRegression.mjs

# Session deletion Undo (compile the production coordinator with its regression)
swiftc -parse-as-library ios-legacy/SGym/Other/Workout/SessionDeletionUndo.swift ios-legacy/scripts/SessionDeletionUndoRegression.swift -o /tmp/sgym-session-deletion-regression
/tmp/sgym-session-deletion-regression

```

Some regression scripts are JavaScript or Python rather than Swift; run those with their respective runtimes. Before a release, also run the relevant build and type checks for the client and backend. [`docs/code-review-follow-up.md`](docs/code-review-follow-up.md) contains the fuller validation gate and outstanding testing plan.

Native workout UI regressions include a real SwiftUI/UIKit input and pager harness
(requires Xcode and a booted iPhone simulator running iOS 26 or newer) and a rapid-edit persistence check:

```sh
python3 ios-legacy/scripts/MusclePillInteractionRegression.py
python3 ios-legacy/scripts/GlassPillEdgeScrollRegression.py
python3 ios-legacy/scripts/SessionExerciseCatalogRegression.py
python3 ios-legacy/scripts/SessionCatalogCacheRegression.py
python3 ios-legacy/scripts/WorkoutInputAccessoryRegression.py
python3 ios-legacy/scripts/WorkoutRowsSaverRegression.py
python3 ios-legacy/scripts/PartnerSetEditorRegression.py
python3 ios-legacy/scripts/PRToastRegression.py
python3 ios-legacy/scripts/SessionRulerEditingRegression.py
python3 ios-legacy/scripts/SessionRulerAddSetRegression.py
python3 ios-legacy/scripts/SessionRulerRecordsRegression.py
python3 ios-legacy/scripts/BestRepsAtWeightRegression.py
python3 ios-legacy/scripts/SessionExercisePagerRegression.py
python3 ios-legacy/scripts/ProgressChartColumnRegression.py
python3 ios-legacy/scripts/NativeWorkoutSetRowRegression.py
```

On a Mac with a booted iPhone simulator, add `--simulator` to the exercise-pager regression to check actual page mounting, view reuse, effect pausing, page jumps, and removal handling. Without that flag it compiles the production pager against the simulator SDK. The chart-column regression requires a booted iPhone simulator and checks retained layers, data updates, strength/timed metrics, and rendering.

See [`docs/workout-ui-performance-research.md`](docs/workout-ui-performance-research.md)
for layout tradeoffs, fixes, and the physical-device profiling procedure.

## Convex data and environments

The app uses Convex for authentication and application data. Keep development and production deployments separate. The web client uses `VITE_CONVEX_URL`.

The same Convex deployment serves a read-only gym snapshot for the tvOS app at `GET /dashboard/gym`. It returns one configured user's weekly muscle sets, muscle-group totals, latest completed session, and any unfinished session. Requests use `DASHBOARD_READ_TOKEN`. Setup and the payload are in [`docs/dashboard-api.md`](docs/dashboard-api.md).

## Releases

See the [deployment guide](docs/DEPLOY.md) for how to deploy each part (Convex, web, landing, chat, iOS and Android), the secrets each one needs, and known CI issues.

- Web deployment is manually triggered using [`.github/workflows/deploy-web.yml`](.github/workflows/deploy-web.yml).
- The Astro marketing site deployment is manually triggered using [`.github/workflows/deploy-landing.yml`](.github/workflows/deploy-landing.yml).
- Xcode Cloud archives `ios/` (through the root `SGym.xcodeproj` symlink) on every push to `main` and `prod`; see [`docs/testflight-release.md`](docs/testflight-release.md). The GitHub TestFlight workflow runs only on demand. The workflow requires App Store Connect credentials, distribution signing assets, and Xcode 26.x.
- The install smoke-test build shares the production bundle ID and can replace the installed production app. Read [`docs/install-smoke-test.md`](docs/install-smoke-test.md) before using that scheme.

## Environment files and secrets

Use the checked-in examples as templates:

- [`web/.env.example`](web/.env.example)
- [`landing/.env.example`](landing/.env.example)
- [`jev-chat/.env.example`](jev-chat/.env.example)

Keep local environment files, Convex tokens, MCP tokens, API keys, signing certificates, and provisioning profiles out of git.

## Further documentation

- [`docs/DEPLOY.md`](docs/DEPLOY.md) — deploying every part of SGym, required secrets and known CI issues
- [`docs/testflight-release.md`](docs/testflight-release.md) — TestFlight CI and local Fastlane release
- [`docs/install-smoke-test.md`](docs/install-smoke-test.md) — install smoke-test workflow and safety notes
- [`docs/exercise-history-cache.md`](docs/exercise-history-cache.md) — exercise history caching behavior
- [`docs/muscle-training-guide.md`](docs/muscle-training-guide.md) — training-domain guidance
- [`docs/mcp-ui.md`](docs/mcp-ui.md) — MCP UI notes and reusable body-map app; [MCP examples](convex/MCP.md#visual-bodymap-ui-mcp-apps) cover supplied data, comparisons, and muscle selections
- [`docs/dashboard-api.md`](docs/dashboard-api.md) — read-only `GET /dashboard/gym` snapshot for the tvOS app
- [`docs/code-review-follow-up.md`](docs/code-review-follow-up.md) — testing and review follow-up plan

### Profile privacy

Account settings include **Private profile** on web (`/settings`) and native apps. The setting is stored on the Convex profile and defaults to public for existing accounts. Private training is visible only to its owner, including when another member follows them. The backend omits private activity from community feeds, leaderboard responses, exercise performers, and other members’ muscle summaries. Visitors can still see the profile name and photo, with a private-profile notice. Mutual followers in a linked workout can view and record each other’s sets within that session.

## License

Sasha’s Gym’s own code is licensed under the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0-only). Third-party components, assets, and the body-map submodule may be subject to their own licenses and notices. Redistribution rights for bundled assets are still being reviewed.
