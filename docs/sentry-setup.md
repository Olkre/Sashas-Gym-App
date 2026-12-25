# Sentry setup for the native iOS app

The native `SGym` target sends crash reports and sampled performance traces to the configured Sentry project. Session-save failures include breadcrumbs identifying the save phase and non-sensitive counts/timing.

The project DSN is configured for Debug and Release in the Xcode target's `SENTRY_DSN` build setting. The DSN is a public client identifier, not an auth token. Keep any Sentry auth token or upload credential out of the app and source control. Sentry uses the `development` environment for Debug builds and `production` for Release builds.

The Xcode target includes a build phase that uploads dSYMs when `sentry-cli` is installed. The local Sentry CLI credential is stored in the ignored `.sentryclirc`; in CI, provide `SENTRY_AUTH_TOKEN` as a secret environment variable. Never commit the auth token.
