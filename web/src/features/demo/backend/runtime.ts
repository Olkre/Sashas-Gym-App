// An in-memory stand-in for the Convex backend, used only by demo mode.
// The demo account runs the real query and mutation code from ../../../../convex
// against this store, so every screen behaves as it does for a signed-in user,
// and nothing leaves the browser tab.
import { getFunctionName } from 'convex/server'

export type Doc = Record<string, unknown> & { _id: string; _creationTime: number }
type Handler = (ctx: unknown, args: Record<string, unknown>) => unknown
type RegisteredFunction = { _handler?: Handler; isQuery?: boolean; isMutation?: boolean; isAction?: boolean }
type Modules = Record<string, Record<string, unknown>>
type IndexFields = Record<string, Record<string, string[]>>

/** Thrown for anything the demo cannot do without a real account. */
export class DemoSignInRequired extends Error {
  constructor(message = 'Sign in to do this with your own account.') {
    super(message)
    this.name = 'DemoSignInRequired'
  }
}

// ---- Value ordering (the Convex order: undefined < null < numbers < booleans < strings < everything else) ----

function rank(value: unknown) {
  if (value === undefined) return 0
  if (value === null) return 1
  if (typeof value === 'bigint' || typeof value === 'number') return 2
  if (typeof value === 'boolean') return 3
  if (typeof value === 'string') return 4
  return 5
}

export function compare(a: unknown, b: unknown): number {
  const ra = rank(a)
  const rb = rank(b)
  if (ra !== rb) return ra - rb
  if (ra === 2) return Number(a) - Number(b)
  if (ra === 3) return Number(a) - Number(b)
  if (ra === 4) return (a as string) < (b as string) ? -1 : (a as string) > (b as string) ? 1 : 0
  if (ra === 5) {
    const ja = JSON.stringify(a)
    const jb = JSON.stringify(b)
    return ja < jb ? -1 : ja > jb ? 1 : 0
  }
  return 0
}

const field = (doc: Doc, path: string) => path.split('.').reduce<unknown>((value, key) => (value as Record<string, unknown> | undefined)?.[key], doc)

// ---- Filter expressions ----

type Expr = (doc: Doc) => unknown
const toExpr = (value: unknown): Expr => (typeof value === 'function' ? value as Expr : () => value)

const filterBuilder = {
  field: (path: string): Expr => (doc) => field(doc, path),
  eq: (a: unknown, b: unknown): Expr => (doc) => compare(toExpr(a)(doc), toExpr(b)(doc)) === 0,
  neq: (a: unknown, b: unknown): Expr => (doc) => compare(toExpr(a)(doc), toExpr(b)(doc)) !== 0,
  lt: (a: unknown, b: unknown): Expr => (doc) => compare(toExpr(a)(doc), toExpr(b)(doc)) < 0,
  lte: (a: unknown, b: unknown): Expr => (doc) => compare(toExpr(a)(doc), toExpr(b)(doc)) <= 0,
  gt: (a: unknown, b: unknown): Expr => (doc) => compare(toExpr(a)(doc), toExpr(b)(doc)) > 0,
  gte: (a: unknown, b: unknown): Expr => (doc) => compare(toExpr(a)(doc), toExpr(b)(doc)) >= 0,
  and: (...items: unknown[]): Expr => (doc) => items.every((item) => toExpr(item)(doc)),
  or: (...items: unknown[]): Expr => (doc) => items.some((item) => toExpr(item)(doc)),
  not: (item: unknown): Expr => (doc) => !toExpr(item)(doc),
  add: (a: unknown, b: unknown): Expr => (doc) => Number(toExpr(a)(doc)) + Number(toExpr(b)(doc)),
  sub: (a: unknown, b: unknown): Expr => (doc) => Number(toExpr(a)(doc)) - Number(toExpr(b)(doc)),
  mul: (a: unknown, b: unknown): Expr => (doc) => Number(toExpr(a)(doc)) * Number(toExpr(b)(doc)),
  div: (a: unknown, b: unknown): Expr => (doc) => Number(toExpr(a)(doc)) / Number(toExpr(b)(doc)),
  mod: (a: unknown, b: unknown): Expr => (doc) => Number(toExpr(a)(doc)) % Number(toExpr(b)(doc)),
  neg: (a: unknown): Expr => (doc) => -Number(toExpr(a)(doc)),
}

type RangeOp = { op: 'eq' | 'gt' | 'gte' | 'lt' | 'lte'; field: string; value: unknown }

function rangeBuilder(ops: RangeOp[]) {
  const builder = {
    eq: (name: string, value: unknown) => { ops.push({ op: 'eq', field: name, value }); return builder },
    gt: (name: string, value: unknown) => { ops.push({ op: 'gt', field: name, value }); return builder },
    gte: (name: string, value: unknown) => { ops.push({ op: 'gte', field: name, value }); return builder },
    lt: (name: string, value: unknown) => { ops.push({ op: 'lt', field: name, value }); return builder },
    lte: (name: string, value: unknown) => { ops.push({ op: 'lte', field: name, value }); return builder },
  }
  return builder
}

function matchesRange(doc: Doc, ops: RangeOp[]) {
  return ops.every(({ op, field: name, value }) => {
    const c = compare(field(doc, name), value)
    return op === 'eq' ? c === 0 : op === 'gt' ? c > 0 : op === 'gte' ? c >= 0 : op === 'lt' ? c < 0 : c <= 0
  })
}

// ---- The store ----

export class MemoryStore {
  readonly tables = new Map<string, Map<string, Doc>>()
  private readonly tableOfId = new Map<string, string>()
  private counter = 0
  private clock = 0
  /** Documents as they were before the running mutation first changed them; null for inserts. */
  private undo: Map<string, Doc | null> | null = null

  constructor(readonly indexes: IndexFields) {}

  table(name: string) {
    let table = this.tables.get(name)
    if (!table) {
      table = new Map()
      this.tables.set(name, table)
    }
    return table
  }

  tableFor(id: string) {
    return this.tableOfId.get(id)
  }

  newId(table: string) {
    this.counter += 1
    return `demo${table.replace(/[^a-z]/gi, '').slice(0, 6).toLowerCase()}${this.counter.toString(36)}${Math.random().toString(36).slice(2, 6)}`
  }

  private remember(id: string) {
    if (!this.undo || this.undo.has(id)) return
    const table = this.tableOfId.get(id)
    const doc = table ? this.tables.get(table)?.get(id) : undefined
    this.undo.set(id, doc ? { ...doc } : null)
  }

  insert(table: string, value: Record<string, unknown>, id?: string) {
    const _id = id ?? this.newId(table)
    // Creation times stay unique and increasing, as Convex's do.
    this.clock = Math.max(this.clock + 0.001, Date.now())
    this.remember(_id)
    this.tableOfId.set(_id, table)
    this.table(table).set(_id, { ...stripUndefined(value), _id, _creationTime: this.clock })
    return _id
  }

  /** Every document as it is now. Writes replace documents rather than change them, so copying the maps is enough. */
  snapshot() {
    return { tables: new Map([...this.tables].map(([name, table]) => [name, new Map(table)])), tableOfId: new Map(this.tableOfId), counter: this.counter }
  }

  /** Puts the store back as `snapshot` found it, with the same ids. */
  restore(saved: ReturnType<MemoryStore['snapshot']>) {
    this.tables.clear()
    for (const [name, table] of saved.tables) this.tables.set(name, new Map(table))
    this.tableOfId.clear()
    for (const [id, table] of saved.tableOfId) this.tableOfId.set(id, table)
    this.counter = saved.counter
  }

  get(id: string) {
    const table = this.tableOfId.get(id)
    return table ? this.tables.get(table)?.get(id) ?? null : null
  }

  patch(id: string, value: Record<string, unknown>) {
    const doc = this.get(id)
    if (!doc) throw new Error(`Document ${id} does not exist.`)
    this.remember(id)
    const next: Doc = { ...doc }
    for (const [key, item] of Object.entries(value)) {
      if (key === '_id' || key === '_creationTime') continue
      if (item === undefined) delete next[key]
      else next[key] = item
    }
    this.table(this.tableOfId.get(id)!).set(id, next)
  }

  replace(id: string, value: Record<string, unknown>) {
    const doc = this.get(id)
    if (!doc) throw new Error(`Document ${id} does not exist.`)
    this.remember(id)
    this.table(this.tableOfId.get(id)!).set(id, { ...stripUndefined(value), _id: id, _creationTime: doc._creationTime })
  }

  delete(id: string) {
    const table = this.tableOfId.get(id)
    if (!table) return
    this.remember(id)
    this.tables.get(table)?.delete(id)
  }

  /** Runs a mutation so that an error leaves the store as it was. */
  async transaction<T>(run: () => Promise<T>): Promise<T> {
    if (this.undo) return run()
    this.undo = new Map()
    try {
      const result = await run()
      return result
    } catch (error) {
      for (const [id, doc] of this.undo) {
        const table = this.tableOfId.get(id)
        if (!table) continue
        if (doc) this.table(table).set(id, doc)
        else {
          this.table(table).delete(id)
          this.tableOfId.delete(id)
        }
      }
      throw error
    } finally {
      this.undo = null
    }
  }

  query(table: string) {
    return new QueryBuilder(this, table)
  }
}

function stripUndefined(value: Record<string, unknown>) {
  return Object.fromEntries(Object.entries(value).filter(([, item]) => item !== undefined))
}

const clone = <T,>(value: T): T => (value === null || value === undefined ? value : structuredClone(value))

class QueryBuilder {
  private range: RangeOp[] = []
  private orderFields: string[] = []
  private filters: Expr[] = []
  private descending = false
  private search: { field: string; text: string } | null = null

  constructor(private readonly store: MemoryStore, private readonly tableName: string) {}

  withIndex(name: string, build?: (q: ReturnType<typeof rangeBuilder>) => unknown) {
    this.orderFields = name === 'by_creation_time' ? [] : name === 'by_id' ? ['_id'] : this.store.indexes[this.tableName]?.[name] ?? []
    if (build) build(rangeBuilder(this.range))
    return this
  }

  withSearchIndex(_name: string, build: (q: unknown) => unknown) {
    const query = {
      search: (name: string, text: string) => { this.search = { field: name, text }; return query },
      eq: (name: string, value: unknown) => { this.range.push({ op: 'eq', field: name, value }); return query },
    }
    build(query)
    return this
  }

  filter(build: (q: typeof filterBuilder) => unknown) {
    this.filters.push(toExpr(build(filterBuilder)))
    return this
  }

  order(direction: 'asc' | 'desc') {
    this.descending = direction === 'desc'
    return this
  }

  private rows() {
    let rows = [...this.store.table(this.tableName).values()].filter((doc) => matchesRange(doc, this.range) && this.filters.every((filter) => filter(doc)))
    if (this.search) {
      const terms = this.search.text.toLowerCase().split(/\s+/).filter(Boolean)
      const name = this.search.field
      rows = rows.filter((doc) => {
        const text = String(field(doc, name) ?? '').toLowerCase()
        return terms.some((term) => text.includes(term))
      })
      return rows
    }
    rows.sort((a, b) => {
      for (const name of this.orderFields) {
        const c = compare(field(a, name), field(b, name))
        if (c) return c
      }
      return a._creationTime - b._creationTime
    })
    if (this.descending) rows.reverse()
    return rows
  }

  async collect() { return this.rows().map(clone) }
  async take(count: number) { return this.rows().slice(0, count).map(clone) }
  async first() { return clone(this.rows()[0] ?? null) }
  async unique() {
    const rows = this.rows()
    if (rows.length > 1) throw new Error(`unique() found ${rows.length} documents in ${this.tableName}.`)
    return clone(rows[0] ?? null)
  }

  async paginate(options: { numItems: number; cursor: string | null }) {
    const rows = this.rows()
    const start = options.cursor ? Number(options.cursor) || 0 : 0
    const end = start + Math.max(1, options.numItems)
    return { page: rows.slice(start, end).map(clone), isDone: end >= rows.length, continueCursor: String(Math.min(end, rows.length)) }
  }

  async *[Symbol.asyncIterator]() {
    for (const row of this.rows()) yield clone(row)
  }
}

// ---- Function execution ----

export type DemoIdentity = { subject: string; tokenIdentifier: string; issuer: string; name?: string; email?: string }

export class DemoRuntime {
  readonly store: MemoryStore
  private readonly functions = new Map<string, RegisteredFunction>()

  constructor(modules: Modules, indexes: IndexFields, private readonly identity: DemoIdentity) {
    this.store = new MemoryStore(indexes)
    for (const [moduleName, exports] of Object.entries(modules)) {
      for (const [exportName, value] of Object.entries(exports)) {
        if (value && typeof value === 'function' && '_handler' in value) this.functions.set(`${moduleName}:${exportName}`, value as RegisteredFunction)
      }
    }
  }

  private seeded: ReturnType<MemoryStore['snapshot']> | null = null

  /** Remembers the sample account as seeded, for `reset`. */
  markSeeded() {
    this.seeded = this.store.snapshot()
  }

  /** Undoes everything the visitor did since seeding. */
  reset() {
    if (this.seeded) this.store.restore(this.seeded)
  }

  has(name: string) {
    return this.functions.has(normalize(name))
  }

  kind(name: string) {
    const fn = this.functions.get(normalize(name))
    return fn?.isQuery ? 'query' : fn?.isMutation ? 'mutation' : fn?.isAction ? 'action' : undefined
  }

  private db(writable: boolean) {
    const store = this.store
    const resolve = (tableOrId: string, maybeId?: unknown) => (typeof maybeId === 'string' ? maybeId : tableOrId)
    const readonly = () => { throw new Error('This demo query tried to write.') }
    return {
      get: async (tableOrId: string, maybeId?: string) => clone(store.get(resolve(tableOrId, maybeId))),
      query: (table: string) => store.query(table),
      normalizeId: (table: string, id: string) => (store.tableFor(id) === table ? id : null),
      system: {
        get: async () => null,
        query: () => store.query('_system_empty'),
      },
      insert: writable ? async (table: string, value: Record<string, unknown>) => store.insert(table, value) : readonly,
      patch: writable ? async (tableOrId: string, idOrValue: unknown, maybeValue?: Record<string, unknown>) => {
        if (maybeValue !== undefined) store.patch(idOrValue as string, maybeValue)
        else store.patch(tableOrId, idOrValue as Record<string, unknown>)
      } : readonly,
      replace: writable ? async (tableOrId: string, idOrValue: unknown, maybeValue?: Record<string, unknown>) => {
        if (maybeValue !== undefined) store.replace(idOrValue as string, maybeValue)
        else store.replace(tableOrId, idOrValue as Record<string, unknown>)
      } : readonly,
      delete: writable ? async (tableOrId: string, maybeId?: string) => { store.delete(resolve(tableOrId, maybeId)) } : readonly,
    }
  }

  private context(writable: boolean) {
    const identity = this.identity
    let scheduled = 0
    return {
      db: this.db(writable),
      auth: { getUserIdentity: async () => identity },
      storage: {
        getUrl: async () => null,
        getMetadata: async () => null,
        delete: async () => undefined,
        generateUploadUrl: async () => { throw new DemoSignInRequired('Sign in to upload photos.') },
      },
      // Background work (leaderboards, feed cleanup, AI jobs) has nothing to do in a private demo.
      scheduler: {
        runAfter: async () => `demo-scheduled-${++scheduled}`,
        runAt: async () => `demo-scheduled-${++scheduled}`,
        cancel: async () => undefined,
      },
      runQuery: (ref: unknown, args?: Record<string, unknown>) => this.call(ref, args ?? {}, false),
      runMutation: (ref: unknown, args?: Record<string, unknown>) => this.call(ref, args ?? {}, true),
      runAction: () => { throw new DemoSignInRequired() },
      meta: {},
    }
  }

  private async call(ref: unknown, args: Record<string, unknown>, writable: boolean) {
    const name = typeof ref === 'string' ? ref : getFunctionName(ref as never)
    const fn = this.functions.get(normalize(name))
    if (!fn?._handler) throw new DemoSignInRequired()
    if (fn.isAction) throw new DemoSignInRequired()
    return fn._handler(this.context(writable && Boolean(fn.isMutation)), clone(args))
  }

  async query(name: string, args: Record<string, unknown>) {
    const result = await this.call(name, args, false)
    return result === undefined ? null : clone(result)
  }

  async mutation(name: string, args: Record<string, unknown>) {
    const result = await this.store.transaction(() => this.call(name, args, true) as Promise<unknown>)
    return result === undefined ? null : clone(result)
  }
}

/** "home.js:foo" and "home:foo" name the same function. */
function normalize(name: string) {
  const [module, fn = 'default'] = name.split(':')
  return `${module.replace(/\.[jt]s$/, '')}:${fn}`
}

/** Index field lists from the schema, keyed by table and index name. */
export function schemaIndexes(schema: { tables: Record<string, unknown> }): IndexFields {
  const out: IndexFields = {}
  for (const [table, definition] of Object.entries(schema.tables)) {
    const list = (definition as { indexes?: { indexDescriptor: string; fields: string[] }[] }).indexes ?? []
    out[table] = Object.fromEntries(list.map((index) => [index.indexDescriptor, index.fields]))
  }
  return out
}
