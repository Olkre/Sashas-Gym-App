// Loads the backend's own functions and seeds the demo account. This module
// and everything it imports are fetched only in demo mode.
import { DemoRuntime, schemaIndexes } from './runtime'
import { DEMO_USER_ID, DEMO_USER_NAME, seedAccount, seedCatalog } from './seed'
import { DemoMachine } from './states'
import { demoState } from '../demo'

// Explicit paths keep server-only modules (AI actions, HTTP routes) out of the bundle.
const sources = import.meta.glob<Record<string, unknown>>([
  '../../../../../convex/schema.ts',
  '../../../../../convex/home.ts',
  '../../../../../convex/sessions.ts',
  '../../../../../convex/sessionInvites.ts',
  '../../../../../convex/exercises.ts',
  '../../../../../convex/users.ts',
  '../../../../../convex/goals.ts',
  '../../../../../convex/guest.ts',
  '../../../../../convex/coachMemory.ts',
  '../../../../../convex/coachModels.ts',
  '../../../../../convex/plannedWorkouts.ts',
  '../../../../../convex/badges.ts',
  '../../../../../convex/thousandClub.ts',
  '../../../../../convex/aiUsage.ts',
  '../../../../../convex/exerciseIcons.ts',
  '../../../../../convex/workoutImport.ts',
  '../../../../../convex/appVersions.ts',
  '../../../../../convex/streak.ts',
])

/** Modules whose functions run in the browser; everything else still goes to the server. */
export const LOCAL_MODULES = new Set(Object.keys(sources).map(moduleName))

function moduleName(path: string) {
  return path.replace(/^.*\/convex\//, '').replace(/\.ts$/, '')
}

export type RemoteQuery = (name: string, args: Record<string, unknown>) => Promise<unknown>

export async function startDemoBackend(remote: RemoteQuery) {
  // Registered Convex functions refuse to load in a browser unless told otherwise,
  // and the generated server module reads `process.env` when it loads.
  ;(window as unknown as { __convexAllowFunctionsInBrowser: boolean }).__convexAllowFunctionsInBrowser = true
  const global = globalThis as unknown as { process?: { env: Record<string, string | undefined> } }
  global.process ??= { env: {} }

  const [loaded, catalog, categories] = await Promise.all([
    Promise.all(Object.entries(sources).map(async ([path, load]) => [moduleName(path), await load()] as const)),
    remote('exercises:listAllExercisesWithCategoriesAndActivations', {}),
    remote('goals:muscleGoals', {}),
  ])
  const modules = Object.fromEntries(loaded)
  const schema = modules.schema.default as { tables: Record<string, unknown> }
  const runtime = new DemoRuntime(modules, schemaIndexes(schema), {
    subject: `${DEMO_USER_ID}|demo`,
    tokenIdentifier: `demo|${DEMO_USER_ID}`,
    issuer: 'demo',
    name: DEMO_USER_NAME,
  })
  const exercises = Array.isArray(catalog) ? catalog : []
  seedCatalog(runtime.store, exercises, Array.isArray(categories) ? categories : [])
  const account = seedAccount(runtime.store, exercises)
  const machine = demoState ? new DemoMachine(runtime.store, account, demoState) : null
  runtime.markSeeded()
  return Object.assign(runtime, { machine })
}
