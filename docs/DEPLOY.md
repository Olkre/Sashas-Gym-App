# Deploying SGym

This guide covers how each part of SGym gets to production: the Convex backend, the web app and its gateway Worker, the chat Worker, the landing site, the iOS app and the Android app. Each section lists prerequisites, the secrets it needs (names only, never values), the commands, the CI workflow that runs it, and known issues.

Status notes are as of 2026-11-28. Anything marked **Unconfirmed** could not be checked from the repository alone.

## At a glance

| Part | Where it runs | How it deploys | CI status |
| --- | --- | --- | --- |
| `convex/` | Convex, production `cheerful-egret-677`, test `giant-bat-945` | `npm run convex:deploy` from the repo root | No workflow; deployed by hand |
| `web/` | Cloudflare Worker `sgym-web` on `sgym.fyi` (gateway) | `npm run deploy` in `web/` | [Deploy web](../.github/workflows/deploy-web.yml) never succeeded: token blocks runner IPs |
| `landing/` | Cloudflare Worker `gymapplanding` | `npm run deploy` in `landing/` | [Deploy landing site](../.github/workflows/deploy-landing.yml) never succeeded: same token |
| `chat/` | Cloudflare Worker `sgym-chat` | `npm run deploy` in `chat/` | No workflow; deployed by hand |
| `ios/` | App Store, bundle `com.oleksandrkre.sashasgymconvex` | Xcode Cloud, or fastlane `beta` / `app_store` | Xcode Cloud on `main` and `prod`; GitHub [TestFlight](../.github/workflows/testflight.yml) and [App Store Release Build](../.github/workflows/app-store-release.yml) workflows not set up |
| `android/` | Google Play app Sashas Gym (`com.sgym.app`), internal testing | `bundle exec fastlane android internal` in `android/` | [Android to Play (internal)](../.github/workflows/android-play-internal.yml), manual, on the self-hosted Linux runner |

`ios-legacy/` is a legacy client and is not covered here. For an emergency SGym 2.x build, see [TestFlight delivery](testflight-release.md).

## Deploy order

1. **Convex first.** Many client features need a new or changed Convex function to be live before the client ships (`ios/README.md` and `android/README.md` call these out as "Deploy … before distributing this client"). Deploy the backend, then the clients that depend on it.
2. **`landing` and `chat` before `web`.** The `sgym-web` Worker has service bindings to `gymapplanding` (`LANDING`) and `sgym-chat` (`CHAT`), so those Workers must already exist in the Cloudflare account when `web` deploys.
3. **Native apps last**, once the backend they call is live.

## Convex backend

**Prerequisites:** Node.js, and `npm install` at the repository root (this provides the Convex CLI). A Convex account with access to the SGym project.

**Deploy:**

```sh
npm install
npm run convex:deploy   # builds the body-map bundle, then runs `convex deploy`
```

`convex:deploy` first runs `npm run bodymap:build` (`scripts/build-bodymap-app.mjs`) and then pushes `convex/` to the production deployment. To deploy non-interactively, for example from CI, the Convex CLI reads a deploy key from the `CONVEX_DEPLOY_KEY` environment variable (create one in the Convex dashboard under the deployment's settings). **Unconfirmed:** no workflow in this repository sets `CONVEX_DEPLOY_KEY` today.

For development, `npm run convex:dev` pushes to your dev deployment and watches for changes. Keep development and production separate; see [Convex data and environments](../README.md#convex-data-and-environments).

**Environment variables on the Convex deployment.** Set these with `npx convex env set NAME` from the repository root (add `--prod` to target production from a dev setup) or in the Convex dashboard. Never put them in `VITE_` or `EXPO_PUBLIC_` variables.

| Variable | Used for | Required |
| --- | --- | --- |
| `SITE_URL` | Convex Auth redirects and the MCP connection page; keep it on the Convex-site origin | Yes |
| `WEB_SITE_URL` | Web OAuth return URL, `https://sgym.fyi/app` in production | For web sign-in |
| `AUTH_GOOGLE_ID` | Google OAuth web client ID (also used by Android's Google sign-in) | For Google sign-in |
| `AUTH_GOOGLE_ID_TOKEN_AUDIENCES` | Extra Google client IDs accepted for ID-token sign-in | Optional |
| `OPENROUTER_API_KEY` | Coach, agent lab, exercise icons, descriptions, form review | For AI features |
| `EXERCISE_ICON_MODEL`, `SESSION_PLAN_MODEL`, `FORM_REVIEW_MODEL` | Model overrides | Optional |
| `SGYM_PI_BRIDGE_SECRET` | Shared secret with the `sgym-web` Worker for the Pi agent bridge | For the Pi comparison |
| `SGYM_PI_WORKER_URL` | Worker origin, `https://sgym.fyi` in production | For the Pi comparison |
| `POSTHOG_PROJECT_TOKEN`, `POSTHOG_HOST` | Server-side analytics and AI observability | Optional |
| `DASHBOARD_OWNER_ID` | Owner's Convex `users` document ID, required for the web and MCP app version overview. Also used by the gym dashboard. | For owner features |
| `DASHBOARD_READ_TOKEN` | `GET /dashboard/gym` for the tvOS app. See [dashboard API](dashboard-api.md). | Optional |

Convex Auth itself also needs its signing keys (`JWT_PRIVATE_KEY`, `JWKS`) and, for Apple and Google sign-in, the provider secrets that Auth.js reads by convention (`AUTH_GOOGLE_SECRET`, `AUTH_APPLE_ID`, `AUTH_APPLE_SECRET`). **Unconfirmed:** the code doesn't reference these names directly, so check the deployment's environment in the dashboard before relying on this list.

`convex/crons.ts` schedules recurring jobs (stale-session cleanup, leaderboard and ranking refreshes). They start running on the deployment as soon as it is deployed.

## Cloudflare: shared setup

`web`, `landing` and `chat` are Cloudflare Workers deployed with Wrangler. The two GitHub workflows use `cloudflare/wrangler-action@v4` with these repository secrets:

- `CLOUDFLARE_API_TOKEN`: an API token that can edit Workers in the account (Cloudflare's "Edit Cloudflare Workers" template). Because `web` attaches custom domains, the token also needs access to the `sgym.fyi` zone. **Unconfirmed:** the exact permission set the current token was created with.
- `CLOUDFLARE_ACCOUNT_ID`: the Cloudflare account ID.

To deploy from your own machine instead, run `npx wrangler login` once, or export the same two values as environment variables.

### Known issue: the Cloudflare token is rejected

Neither Cloudflare workflow has ever succeeded. All 52 failed **Deploy web** runs since 2026-09-22, and all 5 **Deploy landing site** runs since 2026-10-16, fail at the "Deploy to Cloudflare Workers" step after a successful build. Wrangler logs:

```
A request to the Cloudflare API (/accounts/***/workers/services/sgym-web) failed.
  Authentication error [code: 10000]
A request to the Cloudflare API (/accounts) failed.
  Cannot use the access token from location: <runner IP> [code: 9109]
```

Code 9109 means the token has **Client IP Address Filtering** turned on, and GitHub-hosted runners connect from IP addresses that aren't on its list.

To fix it, open the token in the Cloudflare dashboard (My Profile → API Tokens), remove the IP filter (GitHub runner IPs change all the time, so allowlisting them isn't practical), or create a new token without one. If you make a new token, replace the `CLOUDFLARE_API_TOKEN` repository secret. Then re-run either workflow from **Actions → Run workflow**. Until then, production web and landing only change when deployed by hand.

## Web app and gateway (`web/`)

The `sgym-web` Worker is the gateway for `sgym.fyi`. It serves the Vite app under `/app`, passes `/` to the landing Worker through the `LANDING` binding, sends `/app/api/chat` and `/app/api/exercise-icon` to the chat Worker through the `CHAT` binding, and hosts the `SGymPiAgent` Durable Object. Its config is [`web/wrangler.jsonc`](../web/wrangler.jsonc), which attaches the custom domains `sgym.fyi` and `www.sgym.fyi`.

**Prerequisites:** Node.js 22 (the version CI uses). The web build compiles source from `chat/`, so install both:

```sh
cd web
npm ci
npm ci --prefix ../chat
```

**Build-time variables** (set in `web/.env.local` locally; GitHub secrets in CI):

- `VITE_CONVEX_URL`: the Convex deployment URL. The checked-in local configuration may point at production, so check it before testing.
- `VITE_CONVEX_SITE_URL`: the deployment's `.convex.site` URL.
- `VITE_POSTHOG_PROJECT_TOKEN`, `VITE_POSTHOG_HOST`: optional analytics; disabled when the token is empty. The most recent CI run built with an empty token, so the secret appears not to be set.
- `VITE_SHARED_COACH`: optional; `false` restores the legacy owner-only chat Worker.

**Worker secret:** `SGYM_PI_BRIDGE_SECRET` is listed as required in `wrangler.jsonc`. Set it once with `npx wrangler secret put SGYM_PI_BRIDGE_SECRET` from `web/`, using the same value as on Convex (see [Pi Durable setup](coach-agent.md#sgym-pi-durable-comparison)). Non-secret settings (`CONVEX_SITE_URL`, `CHAT_OWNER_USER_ID`) are `vars` in `wrangler.jsonc`.

**Deploy by hand:**

```sh
cd web
npm run deploy   # tsc, Vite build, then wrangler deploy
```

**CI:** [Deploy web](../.github/workflows/deploy-web.yml) runs on pushes to `main` that touch `web/**` or the workflow file, and on demand. It needs `VITE_CONVEX_URL`, `VITE_CONVEX_SITE_URL`, `VITE_POSTHOG_PROJECT_TOKEN`, `VITE_POSTHOG_HOST`, `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`. It has never succeeded; see [the known issue](#known-issue-the-cloudflare-token-is-rejected). Note that a change only under `chat/` doesn't trigger it, even though the web build includes `chat/` source.

**Check after deploying:** `node ios-legacy/scripts/WebAppRoutingRegression.mjs` and `node ios-legacy/scripts/WebAuthRedirectRegression.mjs` cover routing, legacy redirects, landing delegation and sign-in returns.

## Landing site (`landing/`)

Astro site for `https://sgym.fyi/`, deployed as the `gymapplanding` Worker ([`landing/wrangler.jsonc`](../landing/wrangler.jsonc)). It has no route of its own; visitors reach it through the `sgym-web` gateway.

**Prerequisites:** Node.js 22 and the `landing/body-map` git submodule:

```sh
git submodule update --init --recursive
npm ci --prefix landing/body-map
cd landing
npm ci
```

**Build-time variables:** `VITE_CONVEX_URL` (CI hard-codes the production URL), and optionally `PUBLIC_CLOUDFLARE_WEB_ANALYTICS_TOKEN` to turn on Cloudflare Web Analytics.

**Deploy by hand:** `npm run deploy` from `landing/` (Astro build, then `wrangler deploy`).

**CI:** [Deploy landing site](../.github/workflows/deploy-landing.yml) runs on pushes to `main` that touch `landing/**`, `.gitmodules` or the workflow file, and on demand. Secrets: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`, and optionally `CLOUDFLARE_WEB_ANALYTICS_TOKEN`. It fails for the same token reason as web.

## Chat Worker (`chat/`)

The `sgym-chat` Worker ([`chat/wrangler.jsonc`](../chat/wrangler.jsonc)) streams Coach replies from OpenRouter and is called by the gateway through the `CHAT` binding. There is no CI workflow for it.

**Secrets** (set once from `chat/`):

```sh
npx wrangler secret put OPENROUTER_API_KEY
npx wrangler secret put SGYM_MCP_TOKEN   # only for SGym tools
```

**Deploy:** `npm ci && npm run deploy` from `chat/`.

The Worker has no sign-in of its own; see the warning in [`chat/README.md`](../chat/README.md#deploy) before exposing its URL.

## iOS app (`ios/`)

SGym 3.x is the UIKit app in `ios/FastGym.xcodeproj`, shipped as an update to the existing App Store record (bundle `com.oleksandrkre.sashasgymconvex`, widget `com.oleksandrkre.sashasgymconvex.ExpoWidgetsTarget`, team `42DNCC82Y5`). The project's `MARKETING_VERSION` is 3.0.1. The full runbook is [TestFlight delivery](testflight-release.md); this is a summary.

**Prerequisites:** a Mac with an Xcode 26.x release (the project needs the iOS 26 SDK), Ruby with Bundler, and an Apple Distribution certificate with App Store provisioning profiles for both the app and the widget.

**Path 1: Xcode Cloud (the one in use).** Xcode Cloud opens the root `SGym.xcodeproj` (a symlink to `ios/FastGym.xcodeproj`) and archives the `SGym` scheme:

- Push to `main`: the **Default** workflow uploads to TestFlight internal testing.
- Push to `prod`: the **public build** workflow archives for App Store distribution.

Xcode Cloud assigns its own build numbers. Its workflows are configured in App Store Connect, not in this repository. After a build is processed, submit it for review in App Store Connect.

**Path 2: fastlane, locally or from GitHub Actions.** [`ios/fastlane/Fastfile`](../ios/fastlane/Fastfile) has two lanes:

- `beta`: archives the `FastGym` scheme and uploads to TestFlight.
- `app_store`: archives and uploads to App Store Connect without metadata, screenshots or submitting for review.

Both set the build number to the latest TestFlight build plus one unless `BUILD_NUMBER` is set, and override the version when `MARKETING_VERSION` is set. They pass `POSTHOG_PROJECT_TOKEN` and `POSTHOG_HOST` to the build when present.

Locally, with signing installed and the App Store Connect variables exported:

```sh
cd ios
bundle install
bundle exec fastlane ios beta        # or: bundle exec fastlane ios app_store
```

**Secrets** for the [TestFlight](../.github/workflows/testflight.yml) and [App Store Release Build](../.github/workflows/app-store-release.yml) workflows (both manual, **Actions → Run workflow**, with optional build number and version inputs):

- `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_API_KEY` (base64 of the `.p8`, no line breaks)
- `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`
- `BUILD_PROVISION_PROFILE_BASE64`, `WIDGET_PROVISION_PROFILE_BASE64`
- `KEYCHAIN_PASSWORD`
- `POSTHOG_PROJECT_TOKEN`, `POSTHOG_HOST` (optional)

**Known issues:**

- The GitHub TestFlight workflow has never succeeded (77 failed runs since 2026-09-22). The latest run, on 2026-11-08, found Xcode 26 but failed at "Install distribution signing assets" with every App Store Connect and signing secret empty. [TestFlight delivery](testflight-release.md) also notes the secrets "are not set up yet". Xcode Cloud is the working path.
- The App Store Release Build workflow has never been run.
- Device builds need HealthKit-capable provisioning profiles (see `ios/README.md`).
- Deploy any Convex functions a release depends on before distributing it.

## Android app (`android/`)

Native Kotlin and Compose app. On Google Play it is the app **Sashas Gym**, package `com.sgym.app`, with an internal testing release from 2026-11-27 (seen in Play Console on 2026-11-28). Builds go to the **internal** testing track with fastlane, either from CI or as a one-off from your own machine.

**Prerequisites:** JDK 17+, the Android SDK with platform 37 (`ANDROID_HOME` or `android/local.properties`), and the Gradle wrapper. See [`android/README.md`](../android/README.md).

**Build-time properties** (each as `-Pname=value` or a `name=value` line in `android/local.properties`):

- `sgym.convexUrl`: optional; defaults to production.
- `sgym.googleWebClientId`: the Google OAuth web client ID (the Convex `AUTH_GOOGLE_ID`). Without it the Google sign-in button is hidden.
- `sgym.posthogProjectToken`, `sgym.posthogHost`: optional analytics.

**Build:**

```sh
cd android
./gradlew testDebugUnitTest :core:model:test   # unit tests
./gradlew :app:bundleRelease                   # Play App Bundle (.aab), what Play wants
./gradlew :app:assembleRelease                 # APK for local installs
```

**Release checklist:**

1. **Application ID.** `app/build.gradle.kts` sets `applicationId = "com.sgym.app"`, which is the package registered in Play Console, so keep it. Play never lets the ID change once an app exists. `android/README.md` still says `com.oleksandrkre.sgym` in its Application id and Google sign-in notes; that text is out of date. The Android OAuth client in Google Cloud needs `com.sgym.app` (and `com.sgym.app.debug` for debug builds).
2. **Version code.** Each upload needs a `versionCode` higher than every earlier upload. The fastlane lane passes `-Psgym.versionCode` with one past the highest version code on any Play track, unless `VERSION_CODE` is set. Without the property, local builds use `1`.
3. **Upload signing.** Release builds are signed with the upload key when `android/keystore.properties` exists (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`; the file, `*.jks` and `*.keystore` are ignored by git), and with the debug key otherwise. The upload key is `upload-keystore.jks` (alias `sgym-upload`, SHA-1 `92:12:72:E2:68:20:BA:BB:9B:A5:44:88:2B:D0:CF:B2:A5:5B:85:C3`). The 2026-11-27 release was signed with a different key, so an upload key reset to this one was requested in Play Console on 2026-11-28 at 04:14 UTC. It takes effect on 2026-11-30 at 04:14 UTC, and Play rejects every upload until then. Any bundle signed with another key is rejected.
4. **Play App Signing and Google sign-in.** With Play App Signing, Google re-signs the app with its own key. Add that key's SHA-1, and the upload key's, to the Android OAuth client in Google Cloud, or Google sign-in fails in Play builds. For verified `https://sgym.fyi` app links, also serve `/.well-known/assetlinks.json` with the Play signing key's SHA-256 fingerprint.
5. **First upload.** Play Console needs the first bundle of a new app uploaded in the console. That's done: the 2026-11-27 internal testing release is there, so later builds can come from CI.

**Play access.** A Google Cloud service account, `play-ci-uploader` in the project `sgym-play-ci`, has release access to the testing tracks of Sashas Gym only (no production). Its JSON key is the Play credential for both paths below. Keep it out of the repository: as a CI secret, or as a file on your own machine.

**CI upload.** The manual [Android to Play (internal)](../.github/workflows/android-play-internal.yml) workflow runs on the self-hosted Linux runner (pick `macOS` when starting it to use a self-hosted Mac instead). It writes the keystore and the JSON key to the runner's temp folder from secrets, runs `bundle exec fastlane android internal`, and deletes them afterwards. Inputs: an optional version code, and the release status (`completed` or `draft`). The runner needs JDK 17+, the Android SDK (the workflow installs it if missing) and Ruby 3 with Bundler. Secrets:

- `PLAY_SERVICE_ACCOUNT_JSON`: the service account's JSON key.
- `ANDROID_UPLOAD_KEYSTORE_BASE64`: the upload keystore, `upload-keystore.jks`, as base64 (`base64 -w0 upload-keystore.jks` on Linux, `base64 -i upload-keystore.jks` on macOS).
- `ANDROID_UPLOAD_KEYSTORE_PASSWORD`, `ANDROID_UPLOAD_KEY_ALIAS` (`sgym-upload`), `ANDROID_UPLOAD_KEY_PASSWORD`.
- Optional: `SGYM_GOOGLE_WEB_CLIENT_ID`, `POSTHOG_PROJECT_TOKEN`, `POSTHOG_HOST`.

**One-off upload from your own machine.** The same fastlane lane runs locally, with no CI involved. On a Mac:

1. Install the tools once: JDK 17+ (Android Studio's bundled JBR works), the Android SDK (Android Studio writes `android/local.properties` with `sdk.dir`), and Ruby 3, since the Mac's built-in Ruby is too old:

   ```sh
   brew install ruby
   export PATH="$(brew --prefix ruby)/bin:$PATH"
   export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
   ```

2. Keep the upload keystore and the service account JSON key outside the repository, for example in `~/.sgym/`.
3. Create `android/keystore.properties` (ignored by git) pointing at the keystore:

   ```properties
   storeFile=/Users/you/.sgym/upload-keystore.jks
   storePassword=…
   keyAlias=sgym-upload
   keyPassword=…
   ```

4. Build and upload from `android/`:

   ```sh
   cd android
   bundle install
   PLAY_JSON_KEY_PATH="$HOME/.sgym/play-key.json" bundle exec fastlane android internal
   ```

Optional environment variables for the same command: `VERSION_CODE` (otherwise one past the highest on Play), `PLAY_RELEASE_STATUS=draft` (to upload without rolling out to testers), and `SGYM_GOOGLE_WEB_CLIENT_ID`, `POSTHOG_PROJECT_TOKEN`, `POSTHOG_HOST` for the build. On Linux the steps are the same, with your distribution's Ruby 3 and JDK.

## Secrets checklist

All names below are GitHub Actions repository secrets unless noted. Values never go in the repository.

| Secret | Used by |
| --- | --- |
| `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID` | Deploy web, Deploy landing site |
| `VITE_CONVEX_URL`, `VITE_CONVEX_SITE_URL` | Deploy web |
| `VITE_POSTHOG_PROJECT_TOKEN`, `VITE_POSTHOG_HOST` | Deploy web (optional) |
| `CLOUDFLARE_WEB_ANALYTICS_TOKEN` | Deploy landing site (optional) |
| `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_API_KEY` | TestFlight, App Store Release Build |
| `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `BUILD_PROVISION_PROFILE_BASE64`, `WIDGET_PROVISION_PROFILE_BASE64`, `KEYCHAIN_PASSWORD` | TestFlight, App Store Release Build |
| `POSTHOG_PROJECT_TOKEN`, `POSTHOG_HOST` | TestFlight, App Store Release Build, Android to Play (optional) |
| `PLAY_SERVICE_ACCOUNT_JSON` | Android to Play (internal) |
| `ANDROID_UPLOAD_KEYSTORE_BASE64`, `ANDROID_UPLOAD_KEYSTORE_PASSWORD`, `ANDROID_UPLOAD_KEY_ALIAS`, `ANDROID_UPLOAD_KEY_PASSWORD` | Android to Play (internal) |
| `SGYM_GOOGLE_WEB_CLIENT_ID` | Android to Play (optional) |
| `SGYM_PI_BRIDGE_SECRET` | Wrangler secret on `sgym-web`, and Convex env |
| `OPENROUTER_API_KEY`, `SGYM_MCP_TOKEN` | Wrangler secrets on `sgym-chat`; `OPENROUTER_API_KEY` also on Convex |
| `CONVEX_DEPLOY_KEY` | Not used yet; needed if Convex deploys move to CI |
