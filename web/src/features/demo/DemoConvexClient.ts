// Demo mode's Convex client: the visitor acts as a signed-in sample account.
// The account's queries and mutations run in this tab against an in-memory
// copy of the backend (./backend), so visitors can log, edit and delete freely
// and nothing is saved. Reads that need other people's data (community,
// leaderboards) and the public exercise catalog still come from the server.
import { getFunctionName, makeFunctionReference } from 'convex/server'
import type { Watch } from 'convex/react'
import { SessionConvexClient } from '../auth/SessionConvexClient'
import { LOCAL_MODULES, startDemoBackend } from './backend'
import { DemoSignInRequired } from './backend/runtime'
import { rememberDemoState, requestDemoSignIn } from './demo'

type Args = Record<string, unknown>

/** Sent by the marketing site's phone (landing/.../phone-hero-web.ts) when its walkthrough starts over. */
const DEMO_RESET_EVENT = 'sgym:demo-reset'
type Entry = { name: string; args: Args; listeners: Set<() => void>; value?: unknown; error?: unknown; ready: boolean; json?: string; running: boolean; dirty: boolean }

/** Server reads about other people, which the private demo store cannot answer. */
const SERVER_QUERIES = new Set(['home:leaderboard', 'home:activityFeed', 'thousandClub:leaderboard'])
/** Reads about a person or workout: local for the demo account's own, the server's otherwise. */
const ID_ARGS = ['userId', 'sessionId']
/** Bookkeeping the demo has no use for; these succeed and do nothing. */
const IGNORED_MUTATIONS = new Set(['appVersions:report', 'exerciseIcons:acknowledge'])
/** Account actions that only make sense for a real account. */
const SIGN_IN_MUTATIONS = new Set(['users:deleteAccountAndRelatedData', 'users:followUser', 'users:unfollowUser', 'users:blockUser', 'users:unblockUser', 'home:sendFeedback'])

const moduleOf = (name: string) => name.split(':')[0].replace(/\.[jt]s$/, '')
const isLocalId = (value: unknown) => typeof value !== 'string' || value.startsWith('demo')

export class DemoConvexClient extends SessionConvexClient {
  private readonly entries = new Map<string, Entry>()
  private runtime: ReturnType<typeof startDemoBackend> | null = null
  private readonly stateListeners = new Set<(state: string) => void>()

  constructor(...args: ConstructorParameters<typeof SessionConvexClient>) {
    super(...args)
    // The marketing site's phone replays one workout on a loop and asks for a fresh account each time round.
    if (window.parent !== window) window.addEventListener(DEMO_RESET_EVENT, () => void this.reset())
  }

  private async reset() {
    if (!this.runtime) return
    ;(await this.runtime).reset()
    this.refresh()
  }

  private backend() {
    this.runtime ??= startDemoBackend((name, args) => this.serverQuery(name, args))
    return this.runtime
  }

  /** One server result, bypassing the demo routing (the base `query` would come back here). */
  private serverQuery(name: string, args: Args) {
    const watch = super.watchQuery(makeFunctionReference<'query'>(name), args as never)
    const existing = watch.localQueryResult()
    if (existing !== undefined) return Promise.resolve(existing)
    return new Promise<unknown>((resolve, reject) => {
      const unsubscribe = watch.onUpdate(() => {
        unsubscribe()
        try { resolve(watch.localQueryResult()) } catch (error) { reject(error) }
      })
    })
  }

  private isLocalQuery(name: string, args: Args) {
    if (!LOCAL_MODULES.has(moduleOf(name)) || SERVER_QUERIES.has(name)) return false
    return ID_ARGS.every((key) => isLocalId(args[key]))
  }

  // The base signatures are generic over each function; these accept any reference.
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  override watchQuery(query: any, ...rest: any[]): any {
    const name = getFunctionName(query)
    const args = (rest[0] ?? {}) as Args
    if (!this.isLocalQuery(name, args)) return super.watchQuery(query, ...(rest as [never]))
    const key = `${name}:${JSON.stringify(args)}`
    let entry = this.entries.get(key)
    if (!entry) {
      entry = { name, args, listeners: new Set(), ready: false, running: false, dirty: false }
      this.entries.set(key, entry)
    }
    const current = entry
    const watch: Watch<unknown> & { localQueryLogs: () => undefined } = {
      onUpdate: (callback) => {
        current.listeners.add(callback)
        if (!current.ready) void this.run(current)
        return () => { current.listeners.delete(callback) }
      },
      localQueryResult: () => {
        if (current.error) throw current.error
        return current.ready ? current.value : undefined
      },
      localQueryLogs: () => undefined,
      journal: () => undefined,
    }
    return watch
  }

  private async run(entry: Entry) {
    if (entry.running) { entry.dirty = true; return }
    entry.running = true
    try {
      do {
        entry.dirty = false
        const runtime = await this.backend()
        let value: unknown
        let error: unknown
        try { value = await runtime.query(entry.name, entry.args) } catch (caught) { error = caught }
        const json = error ? undefined : JSON.stringify(value)
        const changed = !entry.ready || json !== entry.json || Boolean(error) !== Boolean(entry.error)
        Object.assign(entry, { value, error, json, ready: true })
        if (changed) for (const listener of [...entry.listeners]) listener()
      } while (entry.dirty)
    } finally {
      entry.running = false
    }
  }

  /** The state switcher follows what the account's data says, however it got there. */
  onDemoState(listener: (state: string) => void) {
    this.stateListeners.add(listener)
    void this.backend().then((runtime) => { if (runtime.machine) listener(runtime.machine.current) })
    return () => { this.stateListeners.delete(listener) }
  }

  /** Something another person or the clock does, while the page stays open. */
  async sendDemoEvent(event: string) {
    const { machine } = await this.backend()
    machine?.send(event)
    this.refresh()
  }

  private announceState() {
    void this.runtime?.then(({ machine }) => {
      if (!machine?.sync()) return
      rememberDemoState(machine.current)
      for (const listener of this.stateListeners) listener(machine.current)
    })
  }

  /** After a write, every query someone is watching re-runs, as Convex's would. */
  private refresh() {
    this.announceState()
    for (const [key, entry] of this.entries) {
      if (entry.listeners.size) void this.run(entry)
      else this.entries.delete(key)
    }
  }

  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  override async mutation(reference: any, ...[args]: any[]): Promise<any> {
    const name = getFunctionName(reference)
    if (IGNORED_MUTATIONS.has(name)) return null
    if (SIGN_IN_MUTATIONS.has(name) || !LOCAL_MODULES.has(moduleOf(name))) throw signIn()
    const runtime = await this.backend()
    try {
      return await runtime.mutation(name, (args ?? {}) as Args)
    } catch (error) {
      if (error instanceof DemoSignInRequired) requestDemoSignIn(error.message)
      throw error
    } finally {
      this.refresh()
    }
  }

  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  override async action(...[reference]: any[]): Promise<any> {
    const name = getFunctionName(reference)
    // Coach warms its caches before a chat; the demo has nothing to warm.
    if (name === 'coach:prewarm') return null
    throw signIn()
  }
}

function signIn() {
  const error = new DemoSignInRequired()
  requestDemoSignIn(error.message)
  return error
}
