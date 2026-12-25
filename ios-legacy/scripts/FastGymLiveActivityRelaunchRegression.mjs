import assert from 'node:assert/strict';

/** Mirrors `WorkoutLiveActivity.shouldRequestActivity`. */
function shouldRequestActivity({
  sessionId,
  hasExistingActivity,
  stoppedSessionId,
  enabled,
  expired,
  activitiesAuthorized,
  appIsActive,
}) {
  if (!enabled || expired || !activitiesAuthorized || !appIsActive) return false;
  if (stoppedSessionId === sessionId) return false;
  return !hasExistingActivity;
}

const session = 'session-1';

assert.equal(
  shouldRequestActivity({
    sessionId: session,
    hasExistingActivity: false,
    stoppedSessionId: null,
    enabled: true,
    expired: false,
    activitiesAuthorized: true,
    appIsActive: true,
  }),
  true,
  'Relaunch with an active workout should request a Live Activity again',
);

assert.equal(
  shouldRequestActivity({
    sessionId: session,
    hasExistingActivity: false,
    stoppedSessionId: session,
    enabled: true,
    expired: false,
    activitiesAuthorized: true,
    appIsActive: true,
  }),
  false,
  'A dismissed or expired session must not be revived',
);

assert.equal(
  shouldRequestActivity({
    sessionId: session,
    hasExistingActivity: true,
    stoppedSessionId: null,
    enabled: true,
    expired: false,
    activitiesAuthorized: true,
    appIsActive: true,
  }),
  false,
  'Do not request a second activity while one is already showing',
);

assert.equal(
  shouldRequestActivity({
    sessionId: session,
    hasExistingActivity: false,
    stoppedSessionId: null,
    enabled: true,
    expired: true,
    activitiesAuthorized: true,
    appIsActive: true,
  }),
  false,
  'Expired inactivity window must not request',
);

assert.equal(
  shouldRequestActivity({
    sessionId: session,
    hasExistingActivity: false,
    stoppedSessionId: null,
    enabled: true,
    expired: false,
    activitiesAuthorized: true,
    appIsActive: false,
  }),
  false,
  'Wait until the app is active before requesting',
);

assert.equal(
  shouldRequestActivity({
    sessionId: 'session-2',
    hasExistingActivity: false,
    stoppedSessionId: session,
    enabled: true,
    expired: false,
    activitiesAuthorized: true,
    appIsActive: true,
  }),
  true,
  'A later session should still get a Live Activity',
);

console.log('FastGym Live Activity relaunch regression passed.');
