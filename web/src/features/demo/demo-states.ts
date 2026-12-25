// The state switcher's map: every state the demo account can be put in, and
// what can happen next in each. The data behind them is in ./backend/states.ts.

export type DemoEvent = {
  id: string
  label: string
  to: DemoStateId
  /** Happens while the page stays open (another person, or the clock). The rest reload into the new state. */
  live?: boolean
}
export type DemoStateId = keyof typeof DEMO_STATES
type DemoState = { group: string; label: string; detail: string; path: string; next: { id: string; label: string; to: string; live?: boolean }[] }

export const DEMO_STATES = {
  rest: {
    group: 'Workout', label: 'No workout', detail: 'Ready to start', path: '/dashboard',
    next: [{ id: 'start', label: 'Start a session', to: 'empty' }],
  },
  empty: {
    group: 'Workout', label: 'Just started', detail: 'No exercises yet', path: '/session',
    next: [{ id: 'fill', label: 'Log some sets', to: 'active' }, { id: 'cancel', label: 'Cancel the session', to: 'rest' }],
  },
  active: {
    group: 'Workout', label: 'Mid-workout', detail: 'Three exercises logged', path: '/session',
    next: [
      { id: 'rest-timer', label: 'Start a break', to: 'break', live: true },
      { id: 'max-joins', label: 'Max joins', to: 'shared', live: true },
      { id: 'finish', label: 'End the session', to: 'finished' },
    ],
  },
  break: {
    group: 'Workout', label: 'On a break', detail: 'Timer running', path: '/session',
    next: [
      { id: 'timer-out', label: 'The break runs out', to: 'overtime', live: true },
      { id: 'timer-reset', label: 'Reset the timer', to: 'active', live: true },
    ],
  },
  overtime: {
    group: 'Workout', label: 'Break ran over', detail: 'Timer past zero', path: '/session',
    next: [{ id: 'timer-reset', label: 'Reset the timer', to: 'active', live: true }],
  },
  finished: {
    group: 'Workout', label: 'Finished', detail: 'Today’s workout, saved', path: '/sessions',
    next: [{ id: 'start', label: 'Start another session', to: 'empty' }],
  },
  invite: {
    group: 'Shared workout', label: 'Can invite', detail: 'Three friends to train with', path: '/session',
    next: [{ id: 'max-joins', label: 'Max joins', to: 'shared', live: true }],
  },
  shared: {
    group: 'Shared workout', label: 'With Max', detail: 'You started it', path: '/session',
    next: [
      { id: 'max-logs', label: 'Max logs a set', to: 'shared', live: true },
      { id: 'others-join', label: 'Sam and Priya join', to: 'group', live: true },
      { id: 'max-finishes', label: 'Max finishes', to: 'partner-done', live: true },
      { id: 'all-leave', label: 'Max leaves', to: 'invite', live: true },
    ],
  },
  joined: {
    group: 'Shared workout', label: 'Joined Max', detail: 'Max started it', path: '/session',
    next: [
      { id: 'max-logs', label: 'Max logs a set', to: 'joined', live: true },
      { id: 'max-finishes', label: 'Max finishes', to: 'partner-done', live: true },
      { id: 'all-leave', label: 'Max leaves', to: 'invite', live: true },
    ],
  },
  group: {
    group: 'Shared workout', label: 'Four people', detail: 'A full workout', path: '/session',
    next: [
      { id: 'max-logs', label: 'Max logs a set', to: 'group', live: true },
      { id: 'others-leave', label: 'Sam and Priya leave', to: 'shared', live: true },
      { id: 'all-leave', label: 'Everyone leaves', to: 'invite', live: true },
    ],
  },
  'partner-done': {
    group: 'Shared workout', label: 'Max finished', detail: 'You are still training', path: '/session',
    next: [{ id: 'all-leave', label: 'Stop sharing', to: 'invite', live: true }],
  },
  plans: {
    group: 'Plans', label: 'Plans ready', detail: 'One for today, two later', path: '/planned-workouts',
    next: [{ id: 'clear-plans', label: 'Delete every plan', to: 'no-plans', live: true }],
  },
  'no-plans': {
    group: 'Plans', label: 'No plans', detail: 'Nothing planned', path: '/planned-workouts',
    next: [{ id: 'make-plans', label: 'Coach makes three plans', to: 'plans', live: true }],
  },
  new: {
    group: 'Account', label: 'New account', detail: 'No history at all', path: '/dashboard',
    next: [{ id: 'start', label: 'Start the first session', to: 'empty' }],
  },
} as const satisfies Record<string, DemoState>

export const demoStateIds = Object.keys(DEMO_STATES) as DemoStateId[]
export const isDemoStateId = (id: string): id is DemoStateId => Object.hasOwn(DEMO_STATES, id)
