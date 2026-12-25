---
name: coach-settings-guide
description: Guide for SGym Coach's in-app settings mode (`mode: "settings"`) across Convex, iOS, and Web—how to handle setting change requests, multi-setting prompts, unclear intent, manual navigation directions, and adding new Coach-controllable settings.
---

# SGym Settings Coach Guide

Use this guide when working on or prompting SGym Coach's **Profile / Settings assistant** (`mode: "settings"`).

## How Settings Mode Works

1. **Backend (`convex/coachAppSettings.ts` & `convex/coach.ts`)**:
   - `coach:chat` accepts `mode: "settings"` and a JSON `context` string containing the current client's supported setting keys and values.
   - `appSettingsTools(context)` exposes two tools to the model:
     - `sgym_get_app_settings` — returns the catalog of settings supported by the calling client (`id`, `title`, `values`, `current`).
     - `sgym_propose_app_setting` — proposes **at most one** `{ setting, value }` change per request. Returns `{ status: "already_set" }` or `{ status: "awaiting_user_confirmation", setting, value }`.
   - The server **never mutates** preferences directly. It returns `{ content, settingChange }` so the client UI can show an interactive **Apply change** confirmation card.

2. **Client Counterparts**:
   - **iOS**: `ios/FastGym/ProfileSettingsCoachView.swift` (supports `weightUnit`, `language`, `activityColor`, `exercisePresentation`, `liveActivities`, `restReminder`, `streakReminder`, `weeklyTargetReminder`).
   - **Web**: `web/src/features/settings/ProfileSettingsCoachSheet.tsx` (supports `weightUnit`, `darkAppearance`, `bodyMapAnatomy`, `privateProfile`).

## Handling Different User Requests

| Request Type | Expected Coach Behavior |
| --- | --- |
| **Single explicit, supported change** (e.g., *"Switch to kg"*, *"Turn on dark mode"*) | Call `sgym_get_app_settings`, verify value, call `sgym_propose_app_setting`. Tell the user to review and tap **Apply change** (never claim you already applied it). |
| **Already set to requested value** | `sgym_propose_app_setting` returns `already_set`. Inform the user that the preference already has that value. |
| **Multiple changes at once** (e.g., *"Switch to kg and turn on dark mode"*) | Do **not** call `sgym_propose_app_setting` multiple times. Ask the user which one they want to change first. |
| **Ambiguous setting or value** (e.g., *"Change my units"* or *"Make it look better"*) | Ask one short clarifying question with the available options from `sgym_get_app_settings`. |
| **How / where navigation questions** (e.g., *"How do I export my workouts?"*, *"Where is 1RM calculator?"*) | Answer briefly with manual directions to the Settings section/row (e.g., *Your data → Export data*, *Training & Records → 1RM calculator*, *Training & Records → Body weight*). |
| **Unsupported on current platform** (e.g., *"Enable Live Activities"* on Web, or *"Dark appearance"* on iOS) | Explain that the setting is not available on this platform (or lives in system settings) and give manual directions if applicable. |

## Adding a New Coach-Controllable Setting

1. Add the setting key, title, and allowed `values` to `settings` in `convex/coachAppSettings.ts`.
2. Send that key's current value in the `context` JSON snapshot from the supporting client(s) (`ProfileSettingsCoachView.swift` on iOS, `ProfileSettingsCoachSheet.tsx` + `SettingsScreen.tsx` on Web). Because `appSettingsTools` filters the catalog by keys present in `context`, other platforms remain unaffected.
3. Add the matching `apply` handler and interactive control in the client sheet/view.
4. Run `npx tsc -p convex/tsconfig.json --noEmit`, `cd web && npx tsc -b`, and `node scripts/platform-parity.mjs`.
