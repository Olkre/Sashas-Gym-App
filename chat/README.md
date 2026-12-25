# Chat

A minimal chat app built with Vite, React and shadcn/ui (Base UI, Nova preset) with default shadcn styling. Replies stream from [OpenRouter](https://openrouter.ai).

It runs as its own Cloudflare Worker (`sgym-chat`), separate from `web/`. The Worker serves the built app and handles `POST /api/chat`, which forwards the conversation to OpenRouter with the key. The key only lives in the Worker, never in browser code or git.

## Develop

```bash
cd chat
npm install
cp .dev.vars.example .dev.vars   # then set OPENROUTER_API_KEY and SGYM_MCP_TOKEN (.dev.vars is gitignored)
npm run dev
```

`npm run dev` runs Vite with the Cloudflare plugin, so the Worker and `/api/chat` run locally too.

## SGym tools

With `SGYM_MCP_TOKEN` set (a personal access token from the SGym app, Account → MCP connections), the Worker connects to the SGym MCP server (`SGYM_MCP_URL` in `wrangler.jsonc`) and offers its tools to the model. When the model calls one, the Worker runs it, sends the result back, and lets the model continue, up to 8 rounds per reply. The page shows each tool call above the reply. The system prompt asks the model to confirm before any tool that changes data. Without the token the chat works the same, just without tools.

Tool calls and results are not kept in the conversation history the page sends back, so a follow-up question may call the same tool again.

When chat opens, the app prefetches the SGym tool catalog and refreshes it while the chat is visible. A short-lived signed catalog lets subsequent requests reuse that metadata across Worker instances; it contains no credentials or workout data. Each reply starts its own SGym connection alongside the model's first turn, and tool calls still fetch current data with the configured credential. If prefetch fails or expires, the normal connection path remains available. If SGym is unavailable, general chat and local plan previews still work.

Previous-workout requests use `sgym_recent_sessions` to find the workout and `sgym_session_details` to retrieve its full exercises and sets for a session card. Proposed workouts use the local `show_workout_plan` tool to render an unsaved card, including rest notes. Saving remains an explicit action through `sgym_plan_workout`; successful saves render the same card as saved. Displayed session and plan data is included as historical context for follow-up questions.

## Deploy

```bash
npx wrangler secret put OPENROUTER_API_KEY   # once
npx wrangler secret put SGYM_MCP_TOKEN       # once, for SGym tools
npm run deploy
```

The model picker and Worker use the shared Convex `coachModels:listAllowed` catalog, also used by iOS. The Worker derives the Convex deployment from `SGYM_MCP_URL` and validates each requested model against the current catalog. If the catalog is unavailable, chat requests fail rather than using an outdated allowlist.

The deployed URL has no sign-in, so anyone who finds it can spend the OpenRouter key and, with `SGYM_MCP_TOKEN` set, read and change your SGym data. The Worker caps a request at 50 messages and 32k characters, but put it behind Cloudflare Access or set a spending limit on the key before sharing it.

## Files

- `src/App.tsx`: the chat screen, built from the shadcn `message`, `bubble`, `message-scroller`, `input-group`, `empty` and `skeleton` components. The model picker (`src/components/model-picker.tsx`) plays a rainbow [glimm](https://www.npmjs.com/package/glimm) sweep across the composer when you switch to the flagship model. Replies render as markdown with [Streamdown](https://streamdown.ai), which is built for streaming and uses the shadcn theme tokens.
- `src/lib/chat.ts`: posts the conversation and chosen model to `/api/chat` and reads the streamed reply.
- `src/lib/models.ts`: the models the picker offers and the Worker allows.
- `worker.ts`: serves the app and handles `/api/chat`.
- `server/agent.ts`: the reply loop: streams from OpenRouter and runs tool calls.
- `server/mcp.ts`: the SGym MCP client.

Conversations are saved in this browser's localStorage and can be reopened from the sidebar.

## Faster fitness reads

For progress questions, the chat's `sgym_exercise_progress` adapter resolves an approximate exercise name and retrieves history within one tool operation. A clear base exercise is used as the default; when two variants remain close, both histories are fetched and shown as separate charts. Previously logged variants are preferred over unused matches, and the reply states the assumption instead of blocking on a clarification question. The model does not need a separate search/decision turn before fetching progress.

Successful progress reads retain up to 12 exercise IDs and names for follow-ups. The Worker signs these hints with the existing MCP credential, scopes them to the conversation and MCP URL, and expires them after 24 hours. The browser stores the signed context with the reply; the server verifies it before reuse. Workout history is always fetched fresh. Successful writes clear the references. Invalid or expired context falls back to normal name resolution.

Independent tools explicitly marked read-only in the MCP catalog run in groups of up to four. Writes and unknown tools remain sequential, with a barrier before and after each. The MCP connection is initialized once per request, including when the first tool calls run concurrently.

The Convex backend supports an optional `exerciseId` on progress reads and an indexed exact-name shortcut. The chat checks the upstream catalog before sending IDs, so it remains compatible with an older MCP deployment while the backend update rolls out. The catalog cache is scoped to the MCP URL and credential.

Run the focused regression checks from the repository root:

```bash
node chat/scripts/first-pass-regression.mjs
node ios/scripts/McpProgressFastPathRegression.mjs
```

## Clarification questions

The local `ask_question` tool presents a choice card instead of a prose-only clarification. It accepts one to three questions, each with two to six options and a `radio` (one answer) or `check` (multiple answers) type. The card shows one question at a time, includes a custom-answer field, and uses explicit Continue/Send actions. Skip records that the user declined to answer; it never chooses an option automatically.

The agent pauses as soon as a valid question is presented and does not generate unrelated follow-up suggestions. A question in a tool-call batch takes priority over other calls, including writes. Explicit `needs_disambiguation` results also become a card directly from returned exercise names. Existing automatic multi-variant progress charts continue to render normally.

Selecting an answer adds a user reply and continues the original conversation with the question context preserved. Submitted or older cards cannot be resubmitted. Questions and submitted answers persist with the browser's chat history.

```bash
node chat/scripts/question-regression.mjs
```

## Reply layout

Chart, body-map, workout, and insight cards can appear between paragraphs. Each successful card-producing tool gives the model a `[[card:ID]]` marker to place beside its explanation. The renderer resolves only cards attached to that reply, hides incomplete markers during streaming, and displays each card once. Unplaced cards and older saved replies show their cards after the text. Markers are removed from copied text and conversation history sent to the model.

```bash
node chat/scripts/reply-layout-regression.mjs
```

Custom model IDs are disabled by default. To enable them for one account, set the Worker environment variable `SGYM_CUSTOM_MODEL_EMAIL` to that account’s email; the configured MCP token must identify the same account.
