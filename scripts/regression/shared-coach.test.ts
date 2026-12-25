import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest'
import { convexTest } from 'convex-test'
import agentTest from '@convex-dev/agent/test'
import schema from '../../convex/schema'
import { api, internal } from '../../convex/_generated/api'
import { WEEKLY_AI_TOKEN_LIMIT } from '../../convex/aiUsage'
import { DEFAULT_COACH_MODELS } from '../../convex/coachModels'
const modules = import.meta.glob('../../convex/**/*.ts')

async function fixture() {
  const t = convexTest(schema, modules)
  agentTest.register(t)
  const [a, b] = await t.run(async ctx => Promise.all(['a', 'b'].map(name => ctx.db.insert('users', { name, email: `${name}@example.invalid` }))))
  return { t, a, b, alice: t.withIdentity({ subject: `${a}|session` }), bob: t.withIdentity({ subject: `${b}|session` }) }
}
const turn = { clientId: 'client-thread', requestId: 'turn-one', message: 'My last workout?', model: 'fixture/model', timeZone: 'America/New_York' }
const reply = { id: 'turn-one:assistant', role: 'assistant' as const, content: 'Saved answer', tools: [] }
const paginationOpts = { cursor: null, numItems: 10 }

describe('component-backed shared Coach', () => {
  beforeEach(() => vi.useFakeTimers())
  afterEach(() => {
    vi.clearAllTimers()
    vi.useRealTimers()
    vi.unstubAllEnvs()
    vi.unstubAllGlobals()
  })
  test('auth, ownership and server-only history', async () => {
    const { t, alice, bob } = await fixture()
    await expect(t.query(api.sharedCoach.list, { paginationOpts })).rejects.toThrow(/Sign in/)
    const started = await alice.mutation(internal.sharedCoach.begin, turn)
    await alice.mutation(internal.sharedCoach.finish, { runId: started.runId, status: 'completed', snapshot: reply })
    const own = await alice.query(api.sharedCoach.messages, { clientId: turn.clientId, paginationOpts })
    expect(own.page.map(message => message.content)).toEqual(['Saved answer', 'My last workout?'])
    expect((await bob.query(api.sharedCoach.messages, { clientId: turn.clientId, paginationOpts })).page).toEqual([])
    expect((await bob.query(api.sharedCoach.list, { paginationOpts })).page).toEqual([])
    await expect(bob.query(internal.sharedCoach.execution, { runId: started.runId })).rejects.toThrow(/unavailable/)
    const next = await alice.mutation(internal.sharedCoach.begin, { ...turn, requestId: 'turn-two', message: 'And next?' })
    const state = await alice.query(internal.sharedCoach.execution, { runId: next.runId })
    expect(state.history).toEqual([{ role: 'user', content: 'My last workout?' }, { role: 'assistant', content: 'Saved answer' }])
  })
  test('idempotent turns and one active turn per conversation', async () => {
    const { alice } = await fixture()
    const first = await alice.mutation(internal.sharedCoach.begin, turn)
    const duplicate = await alice.mutation(internal.sharedCoach.begin, turn)
    expect(duplicate).toEqual({ ...first, existing: true })
    expect((await alice.query(api.sharedCoach.messages, { clientId: turn.clientId, paginationOpts })).page).toHaveLength(1)
    await expect(alice.mutation(internal.sharedCoach.begin, { ...turn, message: 'Changed payload' })).rejects.toThrow(/already used/)
    await expect(alice.mutation(internal.sharedCoach.begin, { ...turn, requestId: 'another' })).rejects.toThrow(/already running/)
    const parallel = await alice.mutation(internal.sharedCoach.begin, { ...turn, requestId: 'another', clientId: 'another-thread' })
    expect(parallel.runId).not.toEqual(first.runId)
    await alice.mutation(internal.sharedCoach.finish, { runId: first.runId, status: 'completed', snapshot: reply })
    expect((await alice.mutation(internal.sharedCoach.begin, turn)).status).toBe('completed')
    expect((await alice.query(api.sharedCoach.messages, { clientId: turn.clientId, paginationOpts })).page).toHaveLength(2)
  })
  test('worker claims are single-use and derive identity from stored ownership', async () => {
    const { t, alice, a } = await fixture()
    const started = await alice.mutation(internal.sharedCoach.begin, turn)
    expect(await t.mutation(internal.sharedCoach.claim, { runId: started.runId })).toBe(true)
    expect(await t.mutation(internal.sharedCoach.claim, { runId: started.runId })).toBe(false)
    const input = await t.query(internal.sharedCoach.workerInput, { runId: started.runId })
    expect(input?.userId).toBe(a)
    expect(input?.message).toBe(turn.message)
    expect(await t.query(internal.sharedCoach.workerActive, { runId: started.runId })).toBe(true)
    await alice.mutation(api.sharedCoach.cancel, { clientId: turn.clientId })
    expect(await t.query(internal.sharedCoach.workerActive, { runId: started.runId })).toBe(false)
  })
  test('ordinary accounts can use Coach within their own weekly allowance', async () => {
    const { t, a, alice, bob } = await fixture()
    vi.stubEnv('OPENROUTER_API_KEY', 'fixture-key')
    const response = {
      choices: [{ delta: { content: 'Coach reply' }, finish_reason: 'stop' }],
      usage: { prompt_tokens: 20, completion_tokens: 5 },
    }
    const fetchModel = vi.fn(async () => new Response(`data: ${JSON.stringify(response)}\n\ndata: [DONE]\n\n`))
    vi.stubGlobal('fetch', fetchModel)
    await t.mutation(internal.aiUsage.recordCoachUsage, { userId: a, inputTokens: WEEKLY_AI_TOKEN_LIMIT, outputTokens: 0 })
    expect(await alice.query(api.aiUsage.myWeeklyUsage, {})).toMatchObject({ weeklyLimit: 10_000_000, remainingTokens: 0 })
    const request = { ...turn, model: DEFAULT_COACH_MODELS[0].id }

    const exhausted = await alice.mutation(internal.sharedCoach.begin, request)
    await t.action(internal.sharedCoachWorker.execute, { runId: exhausted.runId })
    const blocked = await alice.query(internal.sharedCoach.watch, { runId: exhausted.runId })
    expect(blocked.status).toBe('failed')
    expect(blocked.error).toMatch(/weekly AI token limit/)
    expect(fetchModel).not.toHaveBeenCalled()

    const allowed = await bob.mutation(internal.sharedCoach.begin, request)
    await t.action(internal.sharedCoachWorker.execute, { runId: allowed.runId })
    const completed = await bob.query(internal.sharedCoach.watch, { runId: allowed.runId })
    expect(completed.status).toBe('completed')
    expect(completed.snapshot?.content).toBe('Coach reply')
    expect(fetchModel).toHaveBeenCalledTimes(1)
    expect(await bob.query(api.aiUsage.myWeeklyUsage, {})).toMatchObject({ inputTokens: 20, outputTokens: 5 })
  })
  test('partial recovery, cancellation and late completion cannot revive a run', async () => {
    const { alice } = await fixture()
    const started = await alice.mutation(internal.sharedCoach.begin, turn)
    await alice.mutation(internal.sharedCoach.publish, { runId: started.runId, snapshot: { ...reply, content: 'Partial' } })
    expect((await alice.query(api.sharedCoach.messages, { clientId: turn.clientId, paginationOpts })).pending?.content).toBe('Partial')
    await alice.mutation(api.sharedCoach.cancel, { clientId: turn.clientId })
    expect(await alice.query(internal.sharedCoach.ensureActive, { runId: started.runId })).toBe(false)
    expect(await alice.mutation(internal.sharedCoach.publish, { runId: started.runId, snapshot: reply })).toBe(false)
    await alice.mutation(internal.sharedCoach.finish, { runId: started.runId, status: 'completed', snapshot: reply })
    const saved = await alice.query(api.sharedCoach.messages, { clientId: turn.clientId, paginationOpts })
    expect(saved.running).toBe(false)
    expect(saved.page[0].content).toBe('Partial')
    expect(saved.error).toBe('Stopped')
  })
  test('deletion tombstones prevent late writes and turn replay', async () => {
    const { alice, bob } = await fixture()
    const started = await alice.mutation(internal.sharedCoach.begin, turn)
    await bob.mutation(api.sharedCoach.remove, { clientId: turn.clientId })
    expect((await alice.query(api.sharedCoach.list, { paginationOpts })).page).toHaveLength(1)
    await alice.mutation(api.sharedCoach.remove, { clientId: turn.clientId })
    expect((await alice.query(api.sharedCoach.list, { paginationOpts })).page).toEqual([])
    expect(await alice.mutation(internal.sharedCoach.publish, { runId: started.runId, snapshot: reply })).toBe(false)
    await alice.mutation(internal.sharedCoach.finish, { runId: started.runId, status: 'completed', snapshot: reply })
    await expect(alice.mutation(internal.sharedCoach.begin, turn)).rejects.toThrow(/deleted/)
  })
  test('thread/message pagination and interruption timeout', async () => {
    const { alice } = await fixture()
    const started = await alice.mutation(internal.sharedCoach.begin, turn)
    await alice.mutation(internal.sharedCoach.expire, { runId: started.runId })
    expect((await alice.mutation(internal.sharedCoach.begin, turn)).status).toBe('interrupted')
    await alice.mutation(internal.sharedCoach.begin, { ...turn, clientId: 'second', requestId: 'two' })
    const page = await alice.query(api.sharedCoach.list, { paginationOpts: { cursor: null, numItems: 1 } })
    expect(page.page).toHaveLength(1)
    expect(page.isDone).toBe(false)
    const next = await alice.query(api.sharedCoach.list, { paginationOpts: { cursor: page.continueCursor, numItems: 1 } })
    expect(next.page).toHaveLength(1)
    expect(next.page[0].id).not.toEqual(page.page[0].id)
  })
  test('account deletion removes component transcripts and run snapshots', async () => {
    const { t, alice, a } = await fixture()
    await alice.mutation(internal.sharedCoach.begin, turn)
    await alice.mutation(api.users.deleteAccountAndRelatedData, {})
    await t.finishAllScheduledFunctions(vi.runAllTimers)
    await t.run(async ctx => {
      expect(await ctx.db.get(a)).toBeNull()
      expect(await ctx.db.query('coachConversations').collect()).toEqual([])
      expect(await ctx.db.query('coachRuns').collect()).toEqual([])
    })
  })
})
