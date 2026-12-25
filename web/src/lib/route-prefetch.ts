// Starts a detail screen's data as soon as the pointer rests on (or a finger
// touches) a link to it, so the screen usually opens with its data already
// there. Uses the same query and arguments the screen subscribes to.
import type { ConvexReactClient } from 'convex/react'
import { anyApi, type FunctionReference } from 'convex/server'
import { appPathname } from '../app-paths'

const api = anyApi
const warmed = new Map<string, number>()

function queriesFor(path: string): { query: FunctionReference<'query'>; args: Record<string, unknown> }[] {
  const match = path.match(/^\/(sessions|exercises|planned-workouts|users)\/([^/]+)$/)
  if (!match) return []
  let id = match[2]
  try { id = decodeURIComponent(id) } catch { return [] }
  if (match[1] === 'sessions') return [{ query: api.sessions.getByIdWithSets, args: { sessionId: id } }]
  if (match[1] === 'planned-workouts') return [{ query: api.plannedWorkouts.getForLink, args: { plannedWorkoutId: id } }]
  if (match[1] === 'exercises') {
    if (id === 'new') return []
    return [
      { query: api.sessions.getExerciseOverview, args: { exerciseId: id } },
      { query: api.sessions.getExerciseProgress, args: { exerciseId: id, includeHistory: false } },
    ]
  }
  return []
}

export function installRoutePrefetch(client: ConvexReactClient, enabled: () => boolean) {
  const warm = (event: Event) => {
    const anchor = (event.target as Element | null)?.closest?.('a[href]') as HTMLAnchorElement | null
    if (!anchor || anchor.origin !== window.location.origin || !enabled()) return
    const path = appPathname(anchor.pathname)
    // Once per link every half minute is plenty; the subscription lingers.
    const last = warmed.get(path) ?? 0
    if (Date.now() - last < 30_000) return
    warmed.set(path, Date.now())
    for (const { query, args } of queriesFor(path)) {
      try { client.prewarmQuery({ query, args, extendSubscriptionFor: 20_000 }) } catch { /* best effort */ }
    }
  }
  document.addEventListener('pointerover', warm, { passive: true })
  document.addEventListener('touchstart', warm, { passive: true })
  document.addEventListener('focusin', warm)
}
