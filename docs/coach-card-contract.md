# Coach card contract

The coach writes cards as `:::sgym-ui <type>` blocks followed by a JSON object. The web client (`web/src/features/coach/card-contract.ts`, rendered by `web/src/components/McpUiRenderer.tsx`) and the iOS client (`ios/FastGym/CoachContent.swift`, rendered by `ios/FastGym/CoachCardViews.swift` and `CoachSessionCardView.swift`) must accept the same types, apply the same defaults, and show the same content. Android (`android/feature/coach`) reads the same blocks and should follow this doc too.

The server decides what the model may emit: `convex/coachInstructions.ts`. Tool data can also produce a `progress-chart` (`convex/coach.ts`, `shared/coach/chat-transport.ts`).

## Card types

| Type (wire name) | Purpose | Required data | Optional fields |
|---|---|---|---|
| `session-overview` | A finished workout to open | `exercises` (may be empty) | `sessionId` (or `id`), `title`, `date`, `duration`, `plannedBy`, `exercises[].details`, `exercises[].exerciseType`, `exercises[].icon` |
| `workout-plan` | A proposed plan the user can edit and add | `exercises[]` with `exerciseName` and `sets[]` | `id`, `title`, `plannedBy`, `comments`, `exercises[].notes`, set fields `reps`, `weightLb`, `durationMinutes`, `distanceMiles`, `durationSeconds`, `notes` |
| `exercise-list` | Exercises to pick from or log | `items[]` | `title`, `items[].id`, `exerciseType`, `icon`, `activationPercent`, `lastUsedAt`, `usageInfo`, `bestPerformance`, `logSet` |
| `progress-chart` | Values over time | `points[]` (or `sessions[]` with `chartType` `workouts` or `working-weights`) | `title`, `metric`, `unit`, `chartType` |
| `muscle-usage` (alias `usage-graph`) | Sets per muscle or exercise | `items[]` or `muscles[]` | `title`, `period`, `items[].sets` or `activationWeightedSets` |
| `weekly-targets` (alias `targets`) | Sets so far against weekly targets | `items[]` | `title`, `period`, `items[].lastTrainedAt` |
| `body-map` | Muscle activation | `muscles[]` | `title`, `muscles[].activation`, `note` |

Session aliases accepted on both clients: `session-summary`, `session`, `workout-overview`, `workout-summary`, `workout`. Plan alias: `planned-workout`. Exercise-list alias: `exercises`. Underscores are read as hyphens.

## Defaults

A card with a missing or blank title still renders, using the default below. A progress chart with no `metric` uses its title. Missing data arrays still reject the card.

| Type | Default title |
|---|---|
| session-overview | Workout |
| workout-plan | Workout plan |
| exercise-list | Exercises |
| progress-chart | Progress |
| muscle-usage | Muscle usage |
| weekly-targets | Weekly targets |
| body-map | Muscle map |

## One session card

`session-overview` and `workout-plan` are one component on each platform, with two modes:

- **Recap** (`session-overview`): planner line (when present), title, date · duration, exercise rows. Tapping a row or the "Open workout" button opens the session. Shown only when `sessionId` is present.
- **Plan** (`workout-plan`): the same header and rows, with each row editable (swap, re-set, remove, restore). The bottom button adds the plan to the workout, and "Open workout" appears once everything is added.

The wire types stay separate, so existing saved messages and the model prompt don't change.

## Streaming

While a block streams, show a skeleton. Web repairs a truncated JSON object so the card can render before it finishes. iOS waits for the block to close, then renders. Both fall back to a "couldn't be displayed" state when the block can't be parsed.

## Shared history

Both clients stream through `/coach/shared/stream` and keep chats in the server's account-scoped history (`convex/sharedCoach.ts`), so a chat started on one shows up on the other.

- **Request:** exactly `message`, `model`, `history`, `conversationId` (the chat ID), `requestId` (the user message ID), `context` (active workout), and `timeZone`. The server rejects any other field.
- **Chats:** listed with `sharedCoach:list`, loaded with `sharedCoach:messages` (newest first), and deleted with `sharedCoach:remove`. iOS still lists chats saved only on the device before shared history; sending in one starts its server history from that turn.
- **Stop:** the server keeps running a reply nobody is watching, so Stop also calls `sharedCoach:cancel`.
- **Retry:** a finished answer can't be regenerated, because the server's history already holds it. Only a turn that failed can be sent again.

## Attachments

CSV and text files (and, on iOS, text read from screenshots) are sent as text after the typed message, each under a `--- name ---` header, capped at 15,800 characters in total. iOS screenshot headers read `--- Screenshot 1 (text read from the screenshot) ---`. The bubble shows the file names only. The server stores the joined text, and both clients split it back into names when they load a chat (`splitAttachmentText` on web, `CoachChatMessage.splitAttachmentText()` on iOS). Images aren't sent as images on either platform.

## Not part of the coach contract

The web chat's insight cards (training load, weekly focus, compare, anomaly, allocation) come from the legacy owner Worker's SSE events, not from these blocks. They are not part of the contract and iOS does not render them. Keep them on the legacy path until it is retired.

## Checks

- Contract and attachments (web side): `node ios-legacy/scripts/CoachCardContractRegression.mjs`
- Web: `cd web && npx tsc -b && npm run build`; chat package: `cd chat && npm run build`
- iOS: build the `FastGym` scheme for the simulator; run `FastGymTests/SharedCoachHistoryTests`, `CoachPlanTests`, `CoachPresentationTests`, `WorkoutCoachSearchTests`.
