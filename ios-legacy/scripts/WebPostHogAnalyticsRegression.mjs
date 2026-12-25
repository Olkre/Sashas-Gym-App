import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { build } from 'esbuild';

const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'sgym-web-analytics-'));
const originalWindow = globalThis.window;

try {
  const out = path.join(temp, 'analytics.mjs');
  await build({
    entryPoints: ['web/src/analytics.ts'],
    outfile: out,
    bundle: true,
    platform: 'node',
    format: 'esm',
    logLevel: 'silent',
  });

  const storage = new Map();
  const events = new EventTarget();
  globalThis.window = {
    addEventListener: (...args) => events.addEventListener(...args),
    removeEventListener: (...args) => events.removeEventListener(...args),
    sessionStorage: {
      getItem: (key) => storage.get(key) ?? null,
      setItem: (key, value) => storage.set(key, value),
      removeItem: (key) => storage.delete(key),
    },
  };

  const {
    ANALYTICS_EVENTS,
    readPostHogConfig,
    setAnalyticsClientForTesting,
    initAnalytics,
    identifyUser,
    resetAnalytics,
    trackEvent,
    markPendingSignIn,
    consumePendingSignIn,
  } = await import(pathToFileURL(out));

  // Missing, placeholder, and unexpanded tokens must be rejected.
  assert.equal(readPostHogConfig({}), null);
  assert.equal(readPostHogConfig({ VITE_POSTHOG_PROJECT_TOKEN: 'phc_your_project_token' }), null);
  assert.equal(readPostHogConfig({ VITE_POSTHOG_PROJECT_TOKEN: '$(POSTHOG_PROJECT_TOKEN)' }), null);
  assert.deepEqual(readPostHogConfig({ VITE_POSTHOG_PROJECT_TOKEN: 'phc_example_123' }), {
    token: 'phc_example_123',
    host: 'https://us.i.posthog.com',
  });

  const calls = { init: [], identify: [], reset: 0, capture: [] };
  const fakeClient = {
    init: (token, options) => calls.init.push({ token, options }),
    identify: (distinctId) => calls.identify.push(distinctId),
    reset: () => { calls.reset += 1; },
    capture: (eventName, properties) => calls.capture.push({ eventName, properties }),
  };

  // Verify initAnalytics no-ops cleanly when token is missing, placeholder, or unexpanded,
  // and subsequent identify/track/reset calls remain no-ops.
  setAnalyticsClientForTesting(null);
  assert.equal(initAnalytics({}), false);
  assert.equal(initAnalytics({ VITE_POSTHOG_PROJECT_TOKEN: 'phc_your_project_token' }), false);
  assert.equal(initAnalytics({ VITE_POSTHOG_PROJECT_TOKEN: '$(POSTHOG_PROJECT_TOKEN)' }), false);
  identifyUser('convex_user_unconfigured');
  markPendingSignIn('email');
  consumePendingSignIn('convex_user_unconfigured');
  trackEvent(ANALYTICS_EVENTS.workoutStarted, { source: 'home' });
  resetAnalytics();
  assert.deepEqual(calls.capture, []);
  assert.deepEqual(calls.identify, []);
  assert.equal(calls.reset, 0);

  setAnalyticsClientForTesting(fakeClient);
  identifyUser('   ');
  identifyUser('convex_user_1');
  identifyUser('convex_user_1');
  assert.deepEqual(calls.identify, ['convex_user_1']);

  markPendingSignIn('google');
  consumePendingSignIn('convex_user_1');
  consumePendingSignIn('convex_user_1');
  assert.deepEqual(calls.capture, [
    { eventName: 'user_signed_in', properties: { method: 'google' } },
  ]);

  trackEvent(ANALYTICS_EVENTS.workoutStarted, { source: 'home' });
  trackEvent(ANALYTICS_EVENTS.setLogged, { kind: 'strength', unused: undefined });
  trackEvent(ANALYTICS_EVENTS.setSuggestionAccepted, { source: 'history', kind: 'strength' });
  trackEvent(ANALYTICS_EVENTS.restTimerStarted, { duration_seconds: 180, expires_at_ms: 1700000000000 });
  trackEvent(ANALYTICS_EVENTS.restTimerExpired, { duration_seconds: 180 });
  trackEvent(ANALYTICS_EVENTS.sharedSessionJoined, { role: 'initiator' });
  trackEvent(ANALYTICS_EVENTS.workoutFinished, { exercise_count: 2, set_count: 6, duration_seconds: 1800 });

  assert.deepEqual(
    calls.capture.map((c) => c.eventName),
    [
      'user_signed_in',
      'workout_started',
      'set_logged',
      'set_suggestion_accepted',
      'rest_timer_started',
      'rest_timer_expired',
      'shared_session_joined',
      'workout_finished',
    ],
  );
  assert.deepEqual(calls.capture[2].properties, { kind: 'strength' });

  resetAnalytics();
  assert.equal(calls.reset, 1);
  identifyUser('convex_user_1');
  assert.deepEqual(calls.identify, ['convex_user_1', 'convex_user_1']);

  setAnalyticsClientForTesting(null);
  console.log('Web PostHog analytics regression passed: config validation, user-id-only identify, reset, and snake_case events.');
} finally {
  if (originalWindow === undefined) delete globalThis.window;
  else globalThis.window = originalWindow;
  await fs.rm(temp, { recursive: true, force: true });
}
