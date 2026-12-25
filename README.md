# Sasha's Gym

A workout tracker for iOS, Android, and the web. Log your sets, follow your progress, and see how your training adds up over time.

Sasha's Gym combines native mobile apps with a shared [Convex](https://www.convex.dev/) backend. The repository also includes the web app, marketing site, and tools behind the AI coach.

![Sasha's Gym on iPhone: home, exercise library, set logging, and exercise progress](docs/showcase/sgym-current-screen-collage.png)

## What you can do

- **Log workouts:** track exercises and sets, use rest timers, and revisit previous sessions.
- **Follow your progress:** explore exercise history, personal records, streaks, and weekly training targets.
- **See your training:** use a body map to explore muscle activity across your workouts.
- **Plan and train together:** save workout plans and link an active workout with a training partner.
- **Ask Coach:** explore your training with an AI assistant that can use your workout data and supported app tools. AI features require additional configuration.
- **Make it yours:** create exercises, choose your units and appearance, and import or export workout history.

Features and availability vary by platform. The [iOS feature catalog](docs/fastgym-feature-catalog.md) has a detailed tour.

## Try it

- **iOS:** [Sasha's Gym on the App Store](https://apps.apple.com/us/app/sashas-gym-convex/id6759359272)
- **Web:** [sgym.fyi/app](https://sgym.fyi/app/)
- **Website:** [sgym.fyi](https://sgym.fyi/)

## Run your own copy

The quickest way to explore the code is the web app with your own Convex development deployment. Use Node.js 22 and npm, and create a [Convex account](https://www.convex.dev/).

### 1. Start the backend

From the repository root:

```sh
npm ci
npm run convex:dev
```

Choose a new development deployment that you control. Leave the command running and note its Convex URL.

### 2. Set up authentication

Follow the [Convex Auth manual setup](https://labs.convex.dev/auth/setup/manual) to generate signing material and configure your deployment. The [setup guide](docs/open-source-readiness.md#run-the-web-app-on-your-own-development-backend) lists the required environment variables and local redirect URLs.

### 3. Start the web app

In a second terminal, from the repository root:

```sh
npm ci --prefix chat
npm ci --prefix web
cp web/.env.example web/.env.local
```

Set `VITE_CONVEX_URL` in `web/.env.local` to your deployment URL, then run:

```sh
npm run dev --prefix web
```

Open [localhost:5173/app/](http://localhost:5173/app/). On an empty backend, create an exercise before adding it to your first workout.

The backend setup and first-run workflow are still being improved. See the [setup and release checklist](docs/open-source-readiness.md) for current limitations and optional services. Keep API keys and signing material in the backend environment, not in client-side `VITE_` variables.

### Mobile apps

| Platform | Getting started |
| --- | --- |
| **iOS** | Open [`ios/FastGym.xcodeproj`](ios/FastGym.xcodeproj) in Xcode. Configure distinct `SGYM_CONVEX_URL` and `SGYM_CONVEX_TEST_URL` build settings before running the `FastGym` scheme. Requires an Xcode installation with the iOS 26 SDK. [iOS setup](ios/README.md) |
| **Android** | Configure distinct `sgym.convexUrl` and `sgym.convexTestUrl` values in `android/local.properties`, then build with the Gradle wrapper. Requires JDK 17+ and Android SDK platform 37. [Android setup](android/README.md) |

The iOS app also has an [account-free workout log](ios/README.md#account-free-workout-log). Platform builds require their own signing and provider configuration where applicable.

### Marketing site

The Astro site uses the separately licensed body-map submodule:

```sh
git submodule update --init --recursive
npm ci --prefix landing/body-map
npm ci --prefix landing
cp landing/.env.example landing/.env
```

Set `VITE_CONVEX_URL` in `landing/.env`, then run `npm run dev --prefix landing`. See the [landing README](landing/README.md) for details.

## Project structure

| Directory | What's inside |
| --- | --- |
| [`ios/`](ios/) | Fast Gym, the current native iOS app, and its widget extension. |
| [`android/`](android/) | Native Kotlin and Jetpack Compose app. |
| [`web/`](web/) | Vite and React training app. |
| [`convex/`](convex/) | Shared backend, schema, authentication, and MCP tools. |
| [`landing/`](landing/) | Astro marketing site and body-map demo. |
| [`chat/`](chat/) | Standalone chat app and embedded Coach UI. |
| [`ios-legacy/`](ios-legacy/) | Previous SwiftUI app and focused regression scripts. |
| [`shared/`](shared/) | Shared assets and Coach code. |

For feature entry points, data flows, and focused checks, see the [codebase map](docs/codebase-map.md).

## Development and checks

Run the checks that match the area you change:

```sh
# Backend
npx tsc -p convex/tsconfig.json --noEmit

# Web
npm run build --prefix web
npm run lint --prefix web

# Android (after configuring the SDK and deployment URLs)
cd android && ./gradlew testDebugUnitTest :core:model:test :app:assembleRelease
```

For iOS, build the `FastGym` Xcode scheme and run the relevant tests in `ios/FastGymTests/`. The [agent guide](AGENTS.md) lists checks for each runtime. Private form-check video fixtures are not included; see the [iOS README](ios/README.md#optional-form-check-video-fixtures).

Deployment workflows in this public repository are manually triggered. See the [deployment guide](docs/DEPLOY.md) before configuring your own services.

## More documentation

- [Open-source setup and release checklist](docs/open-source-readiness.md)
- [iOS feature catalog](docs/fastgym-feature-catalog.md)
- [Coach architecture](docs/coach-agent.md)
- [MCP tools and integration](convex/MCP.md)
- [Cross-platform feature alignment](docs/cross-platform-alignment.md)
- [Deployment guide](docs/DEPLOY.md)

## License

Sasha's Gym's own code is licensed under the [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0-only). The body-map submodule is MIT licensed. Third-party components and assets may have separate terms; see [third-party notices](THIRD_PARTY_NOTICES.md).
