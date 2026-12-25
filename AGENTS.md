# Agent guide

This repository is a multi-app fitness product. Before editing, identify which runtime owns the behavior and keep the change inside that boundary unless the feature clearly crosses it.

## Start here

1. Read the root [`README.md`](README.md) for setup and the repository map.
2. Check `git status --short` before changing anything; preserve unrelated user work.
3. Read the [codebase map](docs/codebase-map.md) to identify the owning runtime, feature entry point, related Convex functions, and focused checks before searching implementation details.
4. Read the [iOS product overview](docs/fastgym-feature-catalog.md) when changing user-visible behavior or checking parity with Fast Gym.
5. Search for existing types, Convex functions, adapters, and regression scripts before adding new abstractions.

## Ownership boundaries

### iOS

Current iOS features live in `ios/FastGym/`. Its widget and Live Activity extension lives in `ios/FastGymWidgets/`. The previous SwiftUI app and its extension live in `ios-legacy/`. Use the affected Xcode scheme and the focused checks in `ios/FastGymTests/` or `ios-legacy/scripts/` that cover the behavior.

### Convex

`convex/schema.ts` is the source of truth for the database model. Public queries and mutations are spread across domain files such as `sessions.ts`, `exercises.ts`, `home.ts`, `goals.ts`, `users.ts`, and `coach.ts`. `convex/http.ts` owns HTTP routes; `convex/mcp.ts` owns the authenticated MCP gateway, including read and write tools and body-map resources.

When changing a Convex function:

- Preserve ownership and authentication checks.
- Update validators and client call sites together.
- Run the relevant TypeScript check and a Convex development deployment check.
- Do not hand-edit `convex/_generated/`; regenerate it with the Convex CLI.

### Web

`web/` is a separate Vite/React client. Its only runtime Convex configuration is `VITE_CONVEX_URL`; do not assume Expo environment variables are available there. Its production deployment is Cloudflare Workers via `.github/workflows/deploy-web.yml`.

### Jev Chat

`jev-chat/` has its own instructions in [`jev-chat/AGENTS.md`](jev-chat/AGENTS.md). Those instructions apply to all files below that directory and take precedence over this guide. In particular, Jev must choose among code-defined options; do not add free-text model generation to the tool pipeline.

### Marketing website

`landing/` is the Astro source for the public marketing site at `sgym.fyi`. It deploys as the `gymapplanding` Cloudflare Worker, which the `web/` gateway routes through its `LANDING` service binding. Its body-map demo imports code from the `landing/body-map` submodule; initialize submodules and install that submodule's dependencies before building the landing app. Keep this Worker deployment separate from the `sgym-web` app gateway.

## Validation by change area

Use the smallest relevant checks during iteration, then run a broader gate before handoff.

```sh
# Backend types
npx tsc -p convex/tsconfig.json --noEmit

# Web
cd web && npm run build && npm run lint

# Astro marketing website (after initializing submodules)
npm ci --prefix landing/body-map && cd landing && npm ci && npm run build

# Native Android (from android/)
cd android && ./gradlew testDebugUnitTest :core:model:test :app:assembleRelease

# Standalone chat
cd chat && npm run build && npm run lint

# Jev Chat — follow jev-chat/AGENTS.md
cd jev-chat && pnpm format && pnpm lint:fix && pnpm test && pnpm typecheck
```

For behavior covered by a focused script, run it directly from the repository root. The scripts use multiple runtimes, so do not invoke every file as Swift:

```sh
swift ios-legacy/scripts/WorkoutStreakRegression.swift
node ios-legacy/scripts/ExerciseProgressQueryRegression.mjs
python3 ios-legacy/scripts/CoachStreamRegression.py
```

For native changes, build the affected Xcode scheme on a Mac with the required SDK. The full release and smoke-test procedures are in [`docs/testflight-release.md`](docs/testflight-release.md) and [`docs/install-smoke-test.md`](docs/install-smoke-test.md).

## Simulator testing with test users

The simulator accounts are test users, even when connected to the production Convex deployment. Agents may use the existing simulator and freely start, edit, complete, or cancel its workouts and modify test-user data as needed without asking. An existing active workout may be used or changed for testing; a separate simulator is not required. Clean up test data when it is no longer useful.

Fast Gym DEBUG builds accept `-FastGymStartOnLaunch` (presses Start session after launch; `-FastGymStartDelay <seconds>` changes the default 2.5 s wait) and `-FastGymCancelEmptyOnLaunch` (cancels a live workout that has no exercises), e.g. `xcrun simctl launch <udid> com.oleksandrkre.sashasgymconvex -FastGymStartOnLaunch`.

## Data, secrets, and generated files

- Never commit `.env`, `.env.local`, API keys, MCP tokens, Convex tokens, signing material, or production exports.
- Use `.env.example` / `.env.local.example` as the template for new local settings.
- Do not edit `convex/_generated/` by hand.
- Avoid changing lockfiles or package-manager choice unless dependency work requires it. The root and web use npm, and Jev Chat uses pnpm.

## Change discipline

- Prefer the existing domain file and data flow over creating a new `utils` or catch-all abstraction.
- Keep user-visible behavior consistent across native iOS, Android, and web when the feature exists on those surfaces.
- Keep `web/src/features/<domain>/` and `android/feature/<domain>/` aligned (`auth`, `home`, `workout`, `history`, `exercises`, `coach`, `settings`) with matching component/screen file names to `ios/FastGym/`. When adding or renaming a screen or section, update [`docs/cross-platform-alignment.md`](docs/cross-platform-alignment.md) and run `node scripts/platform-parity.mjs`.
- For auth, privacy, ownership, deletion, or MCP changes, add or update a regression check; these are security-sensitive boundaries.
- Keep documentation and the relevant README in sync when setup, routes, environment variables, or architecture changes.
- Before handoff, run `git diff --check`, inspect the diff, and report tests that could not run because they require macOS, credentials, a device, or a live Convex deployment.
