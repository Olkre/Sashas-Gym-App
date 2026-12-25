# PostHog setup

The FastGym iOS app (`ios/`), Web app (`web/`), Android app (`android/`), and Convex backend use the same PostHog project token and ingestion host. The token is a client-side project token; do not put Convex deploy keys or other server credentials in any client app.

All clients identify signed-in users strictly by their Convex user ID and do not send email addresses, display names, workout contents, or AI prompts/responses to PostHog. Automatic error capture, autocapture, and session replay are disabled on the clients. The Convex AI observability events include the account ID when available, model, token counts, timing, trace metadata, and tool names; prompts, completions, and tool input/output content are excluded.

## Tracked product events

All clients emit consistent `snake_case` event names:

- `user_signed_in`
- `workout_started`
- `workout_finished`
- `shared_session_joined`
- `set_logged`
- `form_review_run` (iOS Form Check Coach review)
- `set_suggestion_accepted`
- `rest_timer_started` (includes `duration_seconds` and `expires_at_ms`; `rest_timer_expired` also fires when an active timer expires in-app)

## Local iOS development (`ios/FastGym`)

Set `POSTHOG_PROJECT_TOKEN` and `POSTHOG_HOST` in the environment that launches Xcode, as Xcode build settings / xcconfig, or in the `FastGym` scheme's Run environment variables (`FastGym/Info.plist` reads `$(POSTHOG_PROJECT_TOKEN)` and `$(POSTHOG_HOST)`). A root `.env` file is not loaded automatically by Xcode. `.env.example` documents the names and expected host format.

## Web (`web/`)

Set `VITE_POSTHOG_PROJECT_TOKEN` and `VITE_POSTHOG_HOST` in `web/.env.local` (see `web/.env.example`) for local Vite development, and as GitHub Actions repository secrets for `.github/workflows/deploy-web.yml`.

## Android (`android/`)

Set `sgym.posthogProjectToken=...` and `sgym.posthogHost=https://us.i.posthog.com` in `android/local.properties` (gitignored) or pass `-Psgym.posthogProjectToken=...` / `-Psgym.posthogHost=...` to Gradle.

## TestFlight and App Store archives

Set GitHub Actions repository or organization secrets named `POSTHOG_PROJECT_TOKEN` and `POSTHOG_HOST`. The TestFlight and App Store workflows pass them to Fastlane / `xcodebuild`. Use the ingestion host shown in the PostHog project settings (for example, `https://us.i.posthog.com` or `https://eu.i.posthog.com`).

## Convex deployments

Set both variables independently on each deployment that should emit AI
observability events. From the repository root, the Convex CLI prompts for the
value without placing it in shell history:

```sh
npx convex env set POSTHOG_PROJECT_TOKEN --prod
npx convex env set POSTHOG_HOST --prod
```

Omit `--prod` to configure the selected development deployment. Verify the
selected deployment before setting values; production and development
environments are separate. The Convex code does not load `.env` automatically.

## Verify delivery

After setting configuration, run an iOS build and trigger a tracked action such
as sign-in or workout save. Confirm the event appears in PostHog. Then exercise
Coach and check for `$ai_generation` and `$ai_span` events. A successful build
does not prove event delivery. AI prompt, completion, and tool input/output
content are excluded from capture; model, token-count, timing, and trace
metadata remain available for observability.
