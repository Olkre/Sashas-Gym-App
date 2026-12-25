// Demo mode (`/app/?demo`): the app signed in as a sample account, for the
// marketing site's phone. The account's data lives only in the tab
// (DemoConvexClient), so visitors can do nearly anything and nothing is saved.
import type { HistoryEntry } from '../workout/SetRowView'
import type { Metrics } from '../sessions/workout-session'

const DEMO_KEY = 'sgym-demo'
const STATE_KEY = 'sgym-demo-state'

/** `?states` (or `?states=shared`) opens the demo with the state switcher (DemoStatePanel). */
function readState() {
  try {
    const asked = new URLSearchParams(window.location.search).get('states')
    if (asked === null) return window.sessionStorage.getItem(STATE_KEY)
    const state = asked || window.sessionStorage.getItem(STATE_KEY) || 'active'
    window.sessionStorage.setItem(DEMO_KEY, '1')
    window.sessionStorage.setItem(STATE_KEY, state)
    return state
  } catch {
    return null
  }
}

function readDemo() {
  try {
    if (new URLSearchParams(window.location.search).has('demo')) {
      window.sessionStorage.setItem(DEMO_KEY, '1')
      return true
    }
    return window.sessionStorage.getItem(DEMO_KEY) === '1'
  } catch {
    return false
  }
}

const openingState = readState()

/** Fixed for the page's lifetime; in-app navigation drops the query, so it is kept for the tab. */
export const isDemo = readDemo()
export const isEmbeddedDemo = isDemo && window.parent !== window
/** The state the switcher opened this page in, or null when it is off (always off in the marketing site's phone). */
export const demoState = isDemo && !isEmbeddedDemo ? openingState : null
/** The plain demo scripts a few things for the marketing phone (a partner, the chart's history). With the switcher on, the demo's own data drives them. */
export const isScriptedDemo = isDemo && demoState === null

/** Remembers a state for the next page load. */
export function rememberDemoState(state: string) {
  try { window.sessionStorage.setItem(STATE_KEY, state) } catch { /* Storage may be unavailable. */ }
}

export const DEMO_SIGN_IN_EVENT = 'sgym-demo-sign-in'

/** Opens the demo's sign-in prompt (DemoSignInSheet) with a reason. */
export function requestDemoSignIn(reason: string) {
  window.dispatchEvent(new CustomEvent(DEMO_SIGN_IN_EVENT, { detail: reason }))
}

/** Forget the demo for this tab, so the next load is the real app. */
export function leaveDemo() {
  try { window.sessionStorage.removeItem(DEMO_KEY); window.sessionStorage.removeItem(STATE_KEY) } catch { /* Storage may be unavailable. */ }
}

const lb = (reps: number, weightLb: number): Metrics => ({ kind: 'strength', reps, weightLb })

/** The live workout the demo account opens on (seeded by ./backend/seed.ts), with a fourth Bench Press set suggested. */
export const DEMO_EXERCISES: { names: string[]; sets: Metrics[] }[] = [
  { names: ['Bench Press', 'Barbell Bench Press'], sets: [lb(6, 135), lb(4, 205), lb(2, 245)] },
  { names: ['Incline Dumbbell Press', 'Incline Dumbbell Bench Press'], sets: [lb(10, 50), lb(8, 60)] },
  { names: ['Lateral Raise', 'Dumbbell Lateral Raise'], sets: [lb(12, 20)] },
]

/** Earlier workouts for the "Previously" chart: a steady climb over the last weeks. */
export function demoHistory(exerciseId: string): HistoryEntry[] {
  const top = 205 + (exerciseId.length % 3) * 10
  return Array.from({ length: 7 }, (_, i) => {
    const date = new Date(Date.now() - (i + 1) * 4 * 86_400_000).toISOString()
    const best = top - i * 10
    return {
      session_id: `demo-history-${i}`,
      date,
      sets: (i === 0 ? [lb(6, 135), lb(4, 205), lb(2, 245), lb(1, 270)] : [lb(6, 135), lb(5, best - 40), i === 1 ? lb(1, 280) : lb(2, best)]).map((metrics, n) => ({ id: `demo-history-${i}-${n}`, metrics, comments: null })),
    }
  })
}
