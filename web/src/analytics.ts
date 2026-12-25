import posthog from 'posthog-js'
import { recordLastSignIn } from './features/auth/last-sign-in'

export const ANALYTICS_EVENTS = {
  userSignedIn: 'user_signed_in',
  workoutStarted: 'workout_started',
  workoutFinished: 'workout_finished',
  sharedSessionJoined: 'shared_session_joined',
  setLogged: 'set_logged',
  formReviewRun: 'form_review_run',
  setSuggestionAccepted: 'set_suggestion_accepted',
  restTimerStarted: 'rest_timer_started',
  restTimerExpired: 'rest_timer_expired',
} as const

export type AnalyticsEventName = (typeof ANALYTICS_EVENTS)[keyof typeof ANALYTICS_EVENTS]
export type AnalyticsProperties = Record<string, string | number | boolean | null | undefined>

export interface AnalyticsClient {
  init: (token: string, options: Record<string, unknown>) => void
  identify: (distinctId: string) => void
  reset: () => void
  capture: (eventName: string, properties?: Record<string, unknown>) => void
}

const DEFAULT_POSTHOG_HOST = 'https://us.i.posthog.com'
const PENDING_SIGN_IN_KEY = 'sgym-pending-signin-method'

let client: AnalyticsClient = posthog
let initialized = false
let identifiedUserId: string | null = null

export function readPostHogConfig(env: Record<string, unknown> = import.meta.env): {
  token: string
  host: string
} | null {
  const rawToken = typeof env.VITE_POSTHOG_PROJECT_TOKEN === 'string' ? env.VITE_POSTHOG_PROJECT_TOKEN.trim() : ''
  if (!rawToken || rawToken === 'phc_your_project_token' || rawToken.includes('$(')) {
    return null
  }
  const rawHost = typeof env.VITE_POSTHOG_HOST === 'string' ? env.VITE_POSTHOG_HOST.trim() : ''
  return {
    token: rawToken,
    host: rawHost && !rawHost.includes('$(') ? rawHost : DEFAULT_POSTHOG_HOST,
  }
}

export function setAnalyticsClientForTesting(nextClient: AnalyticsClient | null) {
  client = nextClient ?? posthog
  initialized = nextClient !== null
  identifiedUserId = null
}

export function initAnalytics(env: Record<string, unknown> = import.meta.env): boolean {
  if (initialized) return true
  const config = readPostHogConfig(env)
  if (!config) return false

  client.init(config.token, {
    api_host: config.host,
    person_profiles: 'identified_only',
    autocapture: false,
    capture_pageview: 'history_change',
    capture_exceptions: false,
    disable_session_recording: true,
  })
  initialized = true
  return true
}

/**
 * Identifies the user strictly by Convex user ID with no email, display name, or other PII.
 */
export function identifyUser(userId: string | null | undefined) {
  const cleanId = userId?.trim()
  if (!initialized || !cleanId || identifiedUserId === cleanId) return
  client.identify(cleanId)
  identifiedUserId = cleanId
}

export function resetAnalytics() {
  identifiedUserId = null
  if (typeof window !== 'undefined') {
    window.sessionStorage.removeItem(PENDING_SIGN_IN_KEY)
  }
  if (!initialized) return
  client.reset()
}

export function trackEvent(eventName: AnalyticsEventName, properties?: AnalyticsProperties) {
  if (!initialized) return
  const clean = sanitizeProperties(properties)
  client.capture(eventName, clean)
}

export function markPendingSignIn(method: string) {
  if (typeof window === 'undefined') return
  window.sessionStorage.setItem(PENDING_SIGN_IN_KEY, method)
}

export function consumePendingSignIn(userId: string) {
  if (typeof window === 'undefined') return
  const method = window.sessionStorage.getItem(PENDING_SIGN_IN_KEY)
  if (!method) return
  window.sessionStorage.removeItem(PENDING_SIGN_IN_KEY)
  recordLastSignIn(method)
  identifyUser(userId)
  trackEvent(ANALYTICS_EVENTS.userSignedIn, { method })
}

function sanitizeProperties(properties?: AnalyticsProperties): Record<string, string | number | boolean> | undefined {
  if (!properties) return undefined
  const entries = Object.entries(properties).filter(
    (entry): entry is [string, string | number | boolean] => entry[1] !== undefined && entry[1] !== null,
  )
  return entries.length > 0 ? Object.fromEntries(entries) : undefined
}
