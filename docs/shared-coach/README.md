# Shared Coach implementation and handoff

The web app defaults to authenticated Convex Coach with account-scoped cloud history and the shared weekly AI token allowance. The native host remains pending. The October implementation log below records the original opt-in rollout.

## Goal and decisions

Use the web chat UI in a chat-only iOS WKWebView, backed by the same authenticated Coach engine and account-scoped conversations on web and iOS. Workout tracking stays native. Keep the existing native Coach available until the replacement passes device acceptance.

Canonical backend: Convex `coach.ts`, with per-user authorization, model allowlist, usage accounting, and direct domain tool execution. The current standalone chat Worker remains available during migration. Its configured owner's MCP token must never become the authentication mechanism for embedded iOS or other accounts.

UI: reuse `chat/src/`, with an embed presentation that hides the web application sidebar. Native actions cross a versioned, allowlisted bridge. Auth tokens stay out of URLs, logs, and persistent web storage. The embed must fail closed if auth/bridge setup fails.

History: account-scoped server threads and messages, not a shared browser-local transcript. Evaluate `@convex-dev/agent` before adding message storage. Existing browser localStorage and native UserDefaults histories require explicit, idempotent import with stable legacy IDs; preserve local copies until import is verified.

## Implementation sequence and acceptance gates

1. **Transport seam and backend adapter (implemented behind opt-in).** Make the reusable chat accept a host-provided streaming implementation. Adapt Convex SSE into the UI's event contract, covering text, errors, tool activity, completion, cancellation, and rich cards. Keep the Worker as the default until parity is verified. No silent dropping of structured content or image attachments.
2. **Shared authenticated models and engine (implemented behind opt-in; full browser/account acceptance pending).** Web and iOS use Convex auth, the same model catalog, prompt, tools, and allowance. Remove the owner-only restriction only for the authenticated shared path; retain it on the legacy Worker path. Gate: two accounts cannot access each other's data; token expiration refreshes or asks for sign-in; image support is explicitly implemented or unavailable in the UI.
3. **Synced threads and server runs.** Install/evaluate the Agent component against the existing tool loop. Store messages/cards, model per thread, run state and stable IDs. Paginate history; scope all access to caller identity. Gate: concurrent tabs/devices cannot overwrite transcripts, duplicate retries do not rerun writes, deleted threads do not resurrect, streams recover after app suspension. Add auth/deletion regressions and dev deployment check.
4. **Embedded web presentation and bridge.** Create an explicit chat-only route and versioned native handshake. Bridge only supported actions (session/exercise navigation, adding planned sets/workouts); validate message shape and trusted origin/main frame in native. Gate: no web sidebar, safe areas and keyboard work, system theme follows native, auth is never placed in navigation URLs. Browser preview alone cannot establish native parity.
5. **Native opt-in host.** Add WKWebView wrapper behind a development switch with native Coach fallback. Reuse existing workout callbacks and signed-in session. Gate: Xcode build plus simulator/device checks for token refresh, account switching, attachments, back navigation, native card actions, VoiceOver, Dynamic Type, Reduce Motion and reconnect.
6. **Migration and rollout.** Import legacy histories once per account, compare representative answers/cards, then enable shared chat incrementally. Deploy Convex before compatible clients, then web/Worker as needed; native binary requires normal release. Keep rollback and old local history until verified.

## Repository entry points

- `chat/src/lib/chat.ts`, `chat/src/lib/sse.ts`: web request/event contract.
- `chat/src/lib/host.ts`, `chat/src/embed.tsx`, `chat/src/App.tsx`: host configuration and UI.
- `chat/src/lib/history.ts`: current browser-local threads.
- `web/src/app/chat-access.tsx`: sign-in requirement and legacy rollback access.
- `web/src/main.tsx`, `web/src/app/AppShell.tsx`: embedded React setup.
- `web/src/HomeDashboard.tsx`: existing Convex SSE consumer and legacy rich-card protocol.
- `convex/coach.ts`, `coachTools.ts`, `coachModels.ts`, `http.ts`: canonical engine, models and SSE endpoint.
- `ios-legacy/SGym/Other/App/Views/CoachChatView.swift`: native UI, UserDefaults history, current stream client.
- `ios-legacy/SGym/Other/App/Views/AuthenticatedHomeView.swift`: native Coach entry and workout callbacks.

## Progress log

- **2026-11-18 — Native iOS on the shared backend:** the iOS app’s native Coach (`ios/FastGym/features/coach/CoachViewController.swift`) now streams through `/coach/shared/stream` with the user message ID as `requestId`, instead of the legacy `/coach/stream`. It lists, loads, and deletes chats through `sharedCoach:list`, `sharedCoach:messages`, and `sharedCoach:remove`, and calls `sharedCoach:cancel` on Stop, so web and iOS show the same chats. Chats saved only on the device stay listed; the read-only workout exercise search keeps the legacy route. Finished answers are no longer regenerated on iOS, matching web. Web gained CSV/text attachments in the iOS format. Both clients now share the card contract in [`docs/coach-card-contract.md`](../coach-card-contract.md). This is a native client, not the WKWebView host planned below.
  - Passed: iOS build and test build, chat and web builds, the shared transport/stream/history regressions, and the new `CoachCardContractRegression.mjs`. The iOS unit tests (including the new `SharedCoachHistoryTests`) compiled but could not run: the shared simulator's test runner hung before connecting. Not yet checked on a device or simulator against production.

- **2026-10-27 — Component-backed cloud storage:** installed Agent 0.7.8 and its required Convex/convex-helpers peers. `sharedCoach.ts` owns paginated, authenticated thread/message APIs, component transcript storage, bounded in-flight snapshots, idempotent request IDs, per-thread run exclusion, cancellation and deletion tombstones. Expired runs become interrupted and are never automatically replayed. Account deletion schedules paginated component/run cleanup. Shared HTTP turns now load server-owned context/history and save progress/completion; browser history cannot overwrite another device's transcript. Client request IDs are stable across retries of the same message.
  - Six `convex-test` scenarios using the real Agent component pass: auth/ownership, canonical context, duplicate requests/concurrent chats, partial/cancel recovery, delete/no resurrection, pagination/expiry, and account cleanup. Backend type check and chat/web builds pass; existing stream/HTTP/adapter checks pass. UI reactive integration is in progress. A separate scheduled worker is still needed for an explicit lifetime independent of HTTP; this checkpoint does not claim crash-resumable model execution.

- **2026-10-27 — Opt-in shared web Coach:** `shared/coach/chat-transport.ts` adapts canonical text/tool/chart/follow-up events into the reusable chat. `SharedCoachChat.tsx` uses the Convex model catalog and existing SGym rich-card renderer/workout actions. Rich `:::sgym-ui` blocks and charts remain in saved text; call IDs correlate parallel tools, including repeated provider IDs across rounds. Old deployments without IDs omit arguments instead of associating them with an ambiguous same-name result. Interrupted tools show an error; no turn is replayed automatically.
  - Explicit transport bypasses all legacy Worker chat/warm calls. Images are unavailable with a clear paste error; old image/Worker-specific context histories are rejected. Shared history uses deployment/user namespaces and never imports legacy browser messages. A stale `me` result during account change fails closed using token-claim coherence (not signature verification); Convex remains the authorization boundary. The chat remounts/aborts on account changes. Guests get an isolated disabled chat shell rather than the owner's browser history. Workout-action notices render once in the chat shell.
  - Enable with `VITE_SHARED_COACH=true`, or **Vite dev only** `?coach=convex` on `/app/chat` or `/app/coach-embed`. Normal production/default mode remains the legacy owner-only Worker. Host chat navigation preserves the dev query switch. No native host or cloud history yet.
  - Passed chat/web builds and focused lint (the pre-existing Fast Refresh warning in `chat-access.tsx` remains), shared stream/HTTP/transport regressions, scoped-history/host-transport regressions, and all **31** canonical Coach scenarios including provider tool-call ID preservation. Browser verified the reactive Convex catalog (Muse Spark/Solar Mini), zero sidebars and a visible composer without overflow.
  - **Live development:** authenticated adapter completed an actual `openai/gpt-5.4-nano` response (14 text deltas and `done`) on a disposable empty fixture account. No production data used. Earlier auth smoke also proved 401 without sign-in, 400 for caller identity injection, and authenticated model validation. Two tagged development smoke-fixture accounts remain; no credentials were committed or printed.

- **2026-10-27 — Authenticated stream route:** added `/coach/shared/stream` POST/OPTIONS using a shared HTTP handler. It requires a server-resolved user and identity before entering the guest-capable engine, rejects caller-supplied identities and unsupported/image request fields, and keeps legacy `/coach/stream` guest behavior. Tool start/done activities now include optional provider call IDs for precise concurrent-call mapping; old native clients ignore the additive field. The reader/client now targets the authenticated route.
  - Passed backend TypeScript, `SharedCoachHttpRegression.mjs`, `SharedCoachStreamRegression.mjs`, and all 30 `CoachAgentRegression.mjs` scenarios. Convex CLI regenerated `api.d.ts` and deployed development `giant-bat-945` successfully. Live development POST without sign-in returned 401/no-store, OPTIONS returned 204. A disposable development fixture signed in successfully; caller identity injection returned 400 and a valid authenticated request reached the model allowlist (invalid fixture model, no LLM call). No production deployment.

- **2026-10-27 — Host capabilities and isolated history:** reusable ChatApp now accepts an explicit transport, model catalog, rich-reply renderer, image capability and HistoryStore. Explicit transport is captured per run and used for warm-up; switching accounts can remount/abort all old runs without rebinding them to new credentials. `createHistoryStore` captures its namespace, keeping delayed writes and deletes in their original account/deployment. Legacy browser exports remain compatible; no history has been imported or migrated.
  - Passed `node chat/scripts/history-scope-regression.mjs`, transport regression, chat build and web TypeScript check. Model selection now accepts custom server IDs and handles an empty/changed catalog without falling back to the static Worker list.

- **2026-10-27 — Convex stream foundation:** `shared/coach/stream.ts` provides a UI-independent authenticated client and named-SSE reader for the existing `/coach/stream` endpoint. The host supplies a fresh token for every request. Requests reject unsupported fields/images, require an HTTPS origin, omit cookies, reject redirects, and never automatically retry writes. The reader preserves complete activity/chart and completion payloads, handles UTF-8/CRLF/multiline frames, cancels readers, bounds frame size, and fails on EOF without `done`.
  - The legacy `web/src/HomeDashboard.tsx` Convex consumer now uses this parser, preserving its existing auth/guest request flow. The primary `/app/chat` and embedded preview still use the Worker; `createCoachClient` is ready for their future transport adapter but is not wired to them.
  - Moved reusable message types into `chat/src/lib/message.ts` so the web host can import transport types without importing the chat runtime's private aliases. Existing imports from `lib/chat` remain compatible.
  - Passed `node ios-legacy/scripts/SharedCoachStreamRegression.mjs` and `node chat/scripts/transport-regression.mjs`, chat/web builds, chat focused ESLint, and shared client lint via web's config/stdin. Web HomeDashboard has seven existing lint errors; baseline comparison distinguishes existing errors from this change. No native source or Convex functions changed in this migration.
- **2026-10-27 — Embedded preview:** added `ChatApp presentation="embedded"` and `/app/coach-embed[/thread-id]`. Preview hides all sidebar navigation, retains chat title/new-chat/composer, uses the existing auth/owner gate and Worker transport. It does not yet accept native credentials or sync history. Normal `/app/chat` is unchanged.
  - Passed chat/web production builds and focused lint. In-app browser confirmed `data-chat-presentation=embedded`, zero sidebar nodes, visible composer, and no horizontal overflow. Native keyboard/safe-area behavior still requires device testing.
  - Route: open `http://127.0.0.1:5173/app/coach-embed` signed in as the existing chat owner. This is a UI preview, not an enabled iOS replacement.
- **2026-10-27 — Transport seam:** `chat/src/lib/transport.ts` defines the host request/stream contract. `configureChatHost({ transport })` routes sends and optional metadata warming to the supplied backend. No custom-transport error falls back to the legacy owner-token Worker. Existing Worker remains the default. Exported transport/message/event types from `chat/src/embed.tsx`. This is an integration seam, not yet a Convex adapter or backend cutover.
  - Passed: `node chat/scripts/transport-regression.mjs` (request fields/time zone, images preserved for adapters, event errors, abort, warm isolation, legacy compatibility); `npm run build --prefix chat`; focused ESLint for changed transport files.
  - Prior feature work saved separately in `e118bf3`; chat/web builds, first-pass regression, warm auth regression, exercise performance regression, backend TypeScript and diff whitespace checks passed before checkpointing.
- **2026-10-27 — Plan checkpoint:** inspected runtime boundaries and current auth/history flows. Recorded phased rollout and acceptance gates. No migration or production deployment performed.

## Next-machine resume

1. Read this file, root `AGENTS.md`, and `git status --short`.
2. Prior sidebar/dashboard, MCP warm-up, muscle cards and exercise-query work is checkpointed in `e118bf3`. Concurrent edits appeared during migration in session-card/workout-title, Convex session/delete/schema/user files and the root README; these belong to other work. Preserve them and keep migration commits scoped. Neither those edits nor the embed preview establish backend parity.
3. **Next concrete implementation:** evaluate/install `@convex-dev/agent` for account-scoped cloud threads and messages while preserving the current canonical tool loop. Add paginated thread/history APIs, server run state, idempotency and migration/import IDs. Cover cross-account ownership, deleted/background thread resurrection, retries of write tools and reconnect-after-suspension before changing the default. Local namespacing is only an interim device store; multi-tab synchronization and durable/background runs are still absent.
4. Then add the versioned native auth/action bridge and WKWebView host behind a development switch. Keep native Coach available. No Swift source changed in this migration. Full browser account-switch, rich-card interaction, image rejection and concurrent-run acceptance still need end-to-end coverage. Completion usage/model metadata is retained by the raw client but not yet exposed by the UI adapter. Update this README in each implementation commit.
5. Development Convex is `giant-bat-945`; current chat MCP uses production `cheerful-egret-677`. Verify targets before deployment; no production data imports are part of this work. Local web normally runs at `http://127.0.0.1:5173/app/`, chat Worker dev at port 5180. Environment files/keys are machine-local and must not be committed.

## Running the development integration

Run a separate Vite instance from `web/` with both URLs pointing at the development deployment, then sign in to a development account:

```sh
VITE_CONVEX_URL=https://giant-bat-945.convex.cloud VITE_CONVEX_SITE_URL=https://giant-bat-945.convex.site npm run dev -- --host 127.0.0.1 --port 5174
```

Open `http://127.0.0.1:5174/app/coach-embed`. Shared conversations are stored in the selected Convex deployment and scoped to the signed-in account. Legacy browser-local transcripts stay in their original store.

## Transfer and rollback

Build with `VITE_SHARED_COACH=false` to temporarily restore the owner-only web Worker. For the initial Convex rollout, deploy the authenticated backend before the web client.

## Validation record

Implementation checks and remaining gaps are listed in each progress entry. Browser preview confirms layout only; backend account-isolation tests, live adapter smoke tests and native builds/device acceptance remain pending. Required gates: relevant chat/web builds and lint, focused behavior/auth regressions, `npx tsc -p convex/tsconfig.json --noEmit` and `npx convex dev --once` for backend changes, native build for iOS changes, and `git diff --check` before handoff.
