# Coach agent

The native and web Coach run `convex/coach.ts`. They use the same tool schemas
and Convex functions as external SGym MCP clients. `coachTools.ts` selects the
catalog, removes writes for guests, closes schemas to unknown fields, and uses
`@cfworker/json-schema` to validate model arguments without runtime code generation.
The only additional tool is `sgym_edit_latest_session`, an adapter over the
existing session mutation that resolves and pins the latest completed-session ID.

The app retains its SSE activity/chunk/done interface. The tool loop follows the
[AI SDK's multi-step tool and repair pattern](https://ai-sdk.dev/docs/ai-sdk-core/tools-and-tool-calling)
and handles [OpenRouter tool-call completion reasons](https://openrouter.ai/blog/tutorials/tool-calling/).
It permits ten tool rounds plus a final answer, with at most 36 calls. Normal
generations allow 4,000 output tokens; a truncated response can retry with 8,000,
always clamped to the weekly allowance. Every completed model call is accounted.
The legacy Jev single-tool classifier no longer routes normal Coach turns.
Existing clients may still send `useJev`; it is accepted for compatibility.

Coach sends OpenRouter a stable routing session scoped to the account,
conversation, model, and mode. Guest requests reuse a routing session only
within the current turn. Stable instructions and recent history precede
changing context so providers can reuse the matching prompt prefix. When
OpenRouter reports cache and reasoning usage, Coach records those counts in
PostHog. The weekly allowance uses the total prompt and completion tokens.
The dedicated settings mode requests no reasoning on GPT-6 Luna.

## Editing

Read recent sessions to identify the workout, then `sgym_session_details` for
ISO timestamps and the full replacement payload. The detail query checks the
owner and bounds its indexed reads; it fails instead of returning a partial
snapshot for an oversized session. Its exercise payload includes exercise and
set notes, so replacing one item need not silently discard other notes.

Metadata edits do not resend exercises. The latest-session adapter pins the
target for the whole turn, even if changing its start date changes session
ordering. Before editing, Coach reads the current snapshot and removes
timestamps already equal to the stored values. Relative dates use the client's
IANA time zone, detected on each web/native request. Missing or invalid zones
fallback to `America/New_York` (Eastern time with daylight saving), including
older clients. Calendar queries inherit the same zone, and progress chart dates
use it rather than UTC. The prompt includes the current local clock and requires
the target date’s daylight-saving offset for date edits. Offset-free timestamps
from model calls are resolved as local wall-clock time before writes; nonexistent
spring-forward times and ambiguous fall-back times require an explicit offset. Whole-workout moves preserve duration; changes to one endpoint
leave the other endpoint alone.

Malformed JSON, wrong field types, unknown properties, and truncated tool calls
never execute. Errors go back to the model for correction. No call in a
length-limited batch executes, including an apparently complete first call.
Successful identical mutation calls reuse their result within the same turn;
this is not a cross-request idempotency guarantee. Repeated identical failures
end tool use rather than looping indefinitely. Backend ownership and
transactional all-or-nothing exercise resolution remain authoritative.

## Warming Coach reads

iOS and web start an authenticated prewarm when Coach opens and refresh it
while typing, at most once every 30 seconds. The request carries no draft text
and returns no workout data. It warms eight recent sessions and the ranked
recommendation candidates in parallel. Shared Coach takes the requested number
of recommendations from the same cached ranking, with a one-minute clock for
recovery and history windows. Convex invalidates cached reads when their source
data changes.

## Planning and progress

Coach chat and the one-tap session planner use comparable recent workouts to
match the user's split, familiar movements, exercise count, volume, and time.
Both use weekly targets to make a modest change that fits the day and honor
explicit requests for a different focus or workload. Chat saves through
`sgym_plan_workout` when requested.
Plans are distinct from completed workouts. The returned persisted plan drives
the workout card. Plans saved in the current conversation carry an optional
`sourceConversationId` and do not auto-open a second chat. External MCP plans
retain their existing link and auto-surfacing behavior.

PR/progress requests render a chart without requiring the words "chart" or
"graph". Charts derive from actual tool results. The model also receives the
historical sets for trend analysis; rendering a chart no longer discards that
evidence. Heaviest-weight PRs are labelled separately from estimated 1RM or
rep-record coaching claims.

Coach uses text for quick decisions and confirmations, exercise rows for
actionable workout suggestions, and cards for results worth inspecting.
In the live picker, an exercise row can display its prescribed sets and reps
or duration. A single completed strength-set proposal shows a dedicated log
button with the exercise and load in the selected display unit.

Weekly target cards can show the reporting period. For a calendar-week
question, Coach requests completed workout counts from local Monday through
the current time. The live picker can account for its own unsynced sets
separately when recommending what to do next.

`coachToolContexts` stores only bounded tool-resolved references, not model
memories or transcript messages. Reads and writes are indexed by authenticated
user and conversation; references expire after 30 days, with at most 50
references per conversation and 50 retained conversations per user. References
are hints and must be refreshed before edits. New tables/fields are additive.

## Validation

Use the [Coach answer test cases](coach-answer-test-cases.md) to review sample replies, card selection, and tap behavior against synthetic training histories.

### SGym Pi Durable comparison

The web **Compare agents** page includes **SGym Pi Durable**, running
`@earendil-works/pi-durable` through Cloudflare Agents' beta `PiHarness`.
The `SGymPiAgent` class is hosted in the existing `sgym-web` Worker, with
one SQLite-backed Durable Object per comparison attempt. This lane uses
the same selected OpenRouter model, instructions, tool catalog, seven-model-call
limit, 24-tool-call limit, two-minute deadline, and weekly allowance as the
other expanded lanes. Session property edits still require the existing
confirmation checkbox and an explicit request in the prompt.

Convex initiates the private `/api/agent-lab/pi/:attempt/:operation` bridge.
Pi schedules model requests and tools into a durable mailbox; the authenticated
Convex action executes them through its existing metered provider and tool
handlers. The Worker never receives the provider key or user credentials.
Untrusted callers cannot select object IDs or execute tools through a browser
endpoint: every bridge operation requires a shared server secret, and Convex
generates a fresh attempt ID. Model text streams into the existing progress UI.

Pi commits its transcript and mailbox replies to SQLite, permitting recovery
from a Worker eviction within the comparison window. This is a bounded
comparison, not an always-on coach: the Convex action must remain running to
serve model/tool requests, and browser runs do not reconnect after leaving
the page. Interrupted writes use Pi's `unsafe` replay policy and are never
automatically retried. Normal completion/failure deletes the object's data;
a scheduled cleanup runs after three minutes if the action disconnects.
Cloudflare delays can postpone scheduled cleanup. Pi APIs are experimental;
the three Pi packages and Agents SDK are pinned together.

Setup for each environment:

1. Generate a random server secret (at least 32 random bytes). Store the same
   value as `SGYM_PI_BRIDGE_SECRET` on both the target Convex deployment and
   the `sgym-web` Worker. Use `npx convex env set SGYM_PI_BRIDGE_SECRET`
   from the repository root and `npx wrangler secret put SGYM_PI_BRIDGE_SECRET`
   from `web/`, entering the value privately. Never use a `VITE_` variable.
2. Set `SGYM_PI_WORKER_URL` on that Convex deployment to the Worker's HTTPS
   origin (for production, `https://sgym.fyi`). Keep the existing
   `OPENROUTER_API_KEY` on Convex. Pi requires no additional provider key.
3. Deploy the Convex functions to the environment selected by `VITE_CONVEX_URL`,
   then deploy `web/` through its existing workflow or `npm run deploy`.
   The checked-in migration creates the SQLite Durable Object binding.

The Pi option is disabled with **Cloudflare setup required** until the two
Convex settings are present. This is a configuration check; an incorrect
Worker URL or mismatched secret produces a visible lane error when run.
Do not point test Convex at the production Worker with the same secret;
use a separate Worker deployment/secret for a separate environment.

Run `npm run build` in `web/` before the local runtime integration test:

```sh
node ios-legacy/scripts/PiAgentRegression.mjs
```

This starts an isolated local Cloudflare runtime and exercises all five real
loops with synthetic provider/data fixtures, including private bridge auth,
caller-injection rejection, quota/model gates, tool evidence, edit-tool
availability, call limits, and partial-failure accounting. It makes no live
provider calls and changes no real workouts.

```sh
npx tsc -p convex/tsconfig.json --noEmit
node ios-legacy/scripts/CoachAgentRegression.mjs
node ios-legacy/scripts/McpEditSessionHandlerRegression.mjs
node ios-legacy/scripts/McpActiveSessionRegression.mjs
node ios-legacy/scripts/ExerciseProgressQueryRegression.mjs
node ios-legacy/scripts/AgentLabRegression.mjs
python3 ios-legacy/scripts/CoachStreamRegression.py
```

The Coach regression executes the real loop, schemas, SSE parser, ownership
checks, and plan rendering with deterministic provider/domain fixtures. The
comparison lab checks the actual SDK loops against the same fixtures. For an
optional real-provider check, supply `OPENROUTER_API_KEY` in the environment and
run `node ios-legacy/scripts/CoachLiveSmoke.mjs`. It uses synthetic training history and
mocked writes; it incurs model API cost but cannot change user workouts.

Deployment must include the new schema, internal context functions, session-detail
query, and regenerated API bindings together. Run Convex's development deployment
check before production. Web and native time-zone/menu changes require their
respective client builds; older clients continue working with an Eastern US fallback.

## Account Coach memory

Personal accounts have up to 30 typed Coach memories (training reason, preference, or practical constraint), each limited to 240 characters. The server loads these by authenticated account identity on every normal Coach turn; client context is never the memory source. Guest accounts and comparison experiments do not load or update memories. The Coach-only `sgym_remember_coach_memory` tool is outside the MCP catalog and accepts no user identity. Each write requires an exact supporting quote from the current user message, and the prompt excludes inferred facts, assistant/tool/history content, transient requests, diagnoses, secrets, and instructions. Revision checks prevent a running turn from restoring notes changed or cleared in Settings. A full list is left intact rather than silently evicting notes.

The iOS app provides Profile → Training → Coach memory for review, add/edit, individual deletion, and confirmed Clear all. Successful automatic updates emit `memory_updated` after the mutation commits; the iOS stream displays a brief “Coach memory updated” toast. Deleting the account removes the memory document, and server writes reject deleted accounts. Deploy the new schema and `coachMemory` functions before distributing this client.

The iOS app offers Training setup after sign-up and in Profile → Training. The answers use the same memory limit, privacy controls, and account deletion path. Saving setup advances the revision when answers change, so an in-flight Coach turn cannot overwrite them using an older snapshot. The form reloads answers still managed by setup. Editing an answer directly in Coach memory keeps the edited note as a standalone memory. **Ask Coach for a plan** opens a fresh conversation using the saved context and asks for a first-week preview. Saving a workout plan remains an explicit request in Coach.

### iOS settings

Profile search can send an explicit **Ask Coach** request using the settings mode of `coach:chat`. The mode requires an authenticated account and uses the normal model and token limits. It exposes only `sgym_get_app_settings` and `sgym_propose_app_setting`. The first reads the supported device preference values supplied by the app. The second returns one validated proposal for review. The iOS app validates the proposal again and uses its existing preference handlers after the user taps **Apply change**, or when the user changes the setting's own control in the proposal. Deploy the updated Convex action before distributing this version of the iOS app.
