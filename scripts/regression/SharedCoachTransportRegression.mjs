import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import ts from '../../node_modules/typescript/lib/typescript.js'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
const cache = new Map()
async function load(path) {
  if (cache.has(path)) return cache.get(path)
  let code = ts.transpileModule(await readFile(path, 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2023, module: ts.ModuleKind.ESNext } }).outputText
  for (const match of [...code.matchAll(/from\s+["']([^"']+)["']/g)]) {
    code = code.replace(match[0], `from ${JSON.stringify(await load(resolve(dirname(path), `${match[1]}.ts`)))}`)
  }
  const url = `data:text/javascript;base64,${Buffer.from(code).toString('base64')}`
  cache.set(path, url); return url
}
const { createSharedCoachTransport } = await import(await load(resolve(root, 'shared/coach/chat-transport.ts')))
const { sharedChatScope } = await import(await load(resolve(root, 'web/src/features/coach/shared-coach-identity.ts')))
const token = (user, issuer = 'https://example.invalid') => `header.${Buffer.from(JSON.stringify({ sub: `${user}|session`, iss: issuer })).toString('base64url')}.signature`
const a = sharedChatScope('https://example.invalid', token('a'), 'a')
const b = sharedChatScope('https://example.invalid', token('b'), 'b')
assert.ok(a && b && a !== b)
assert.equal(sharedChatScope('https://example.invalid', token('b'), 'a'), null, 'Block stale me during account change')
assert.equal(sharedChatScope('https://another.invalid', token('a'), 'a'), null)
assert.equal(sharedChatScope('https://example.invalid', null, 'a'), null)
assert.equal(sharedChatScope('https://example.invalid', 'broken', 'a'), null)
const savedFetch = globalThis.fetch
const signal = new AbortController().signal
const transport = createSharedCoachTransport({ siteUrl: 'https://example.invalid', getToken: async () => token('a'), allowedModels: [{ id: 'custom-model' }], getContext: () => 'Active workout' })
const messages = [{ role: 'user', content: 'Old' }, { role: 'assistant', content: 'Previous answer' }, { id: 'test-turn', role: 'user', content: 'Last workout?' }]
const request = { messages, model: 'custom-model', conversationId: 'thread', timeZone: 'Pacific/Auckland' }
const frame = (event, data) => `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`
const activity = data => frame('activity', data)
const fixture = activity({ type: 'tool_start', callId: 'one', tool: 'sgym_recent_sessions', args: { limit: 1 } })
  + activity({ type: 'tool_start', callId: 'two', tool: 'sgym_recent_sessions', args: { limit: 2 } })
  + activity({ type: 'tool_done', callId: 'two', tool: 'sgym_recent_sessions', result: 'second', ms: 2 })
  + activity({ type: 'tool_done', callId: 'one', tool: 'sgym_recent_sessions', result: 'first', ms: 3 })
  + activity({ type: 'tool_start', callId: 'one', tool: 'sgym_recent_sessions', args: { limit: 3 } })
  + activity({ type: 'tool_done', callId: 'one', tool: 'sgym_recent_sessions', result: 'third', ms: 1 })
  + frame('chunk', { content: 'Session\n\n:::sgym-ui workout-plan\n{"title":"Plan","exercises":[]}\n:::' })
  + activity({ type: 'ui', chart: { title: 'Progress', chartType: 'prs', points: [{ date: '2026-10-27', value: 1 }] } })
  + frame('done', { followUps: ['Next?', null, 1] })
let calls = 0
try {
  globalThis.fetch = async (url, init) => {
    calls++
    assert.equal(url, 'https://example.invalid/coach/shared/stream')
    assert.equal(init.headers.Authorization, `Bearer ${token('a')}`)
    assert.deepEqual(JSON.parse(init.body), { requestId: 'test-turn', message: 'Last workout?', history: messages.slice(0, -1).map(({ role, content }) => ({ role, content })), model: 'custom-model', conversationId: 'thread', timeZone: 'Pacific/Auckland', context: 'Active workout' })
    return new Response(fixture, { headers: { 'Content-Type': 'text/event-stream' } })
  }
  const events = []
  await transport.stream(request, event => events.push(event), signal)
  const starts = events.filter(event => event.type === 'tool' && event.status === 'running')
  const ends = events.filter(event => event.type === 'tool' && event.status === 'done')
  assert.equal(ends[0].id, starts[1].id)
  assert.equal(ends[1].id, starts[0].id)
  assert.notEqual(starts[0].id, starts[2].id, 'Repeated provider IDs across rounds stay separate')
  assert.match(ends[0].input, /"limit": 2/)
  assert.match(events.filter(e => e.type === 'text').map(e => e.text).join(''), /:::sgym-ui workout-plan/)
  assert.match(events.filter(e => e.type === 'text').map(e => e.text).join(''), /:::sgym-ui progress-chart/)
  assert.deepEqual(events.find(e => e.type === 'followups').items, ['Next?'])
  assert.equal(events.at(-1).type, 'done')
  for (const changed of [{ ...request, model: 'disabled' }, { ...request, messages: [...messages, { role: 'user', content: '', image: 'image' }] }, { ...request, messages: [{ role: 'assistant', content: 'No user' }] }]) {
    await assert.rejects(transport.stream(changed, () => {}, signal))
  }
  assert.equal(calls, 1, 'Rejected turns never use a legacy backend')
  globalThis.fetch = async () => new Response(activity({ type: 'tool_start', tool: 'old-server', args: { secret: 'not associated' } }) + activity({ type: 'tool_done', tool: 'old-server', result: 'ok', ms: 1 }) + frame('done', {}), { headers: { 'Content-Type': 'text/event-stream' } })
  const old = []
  await transport.stream(request, e => old.push(e), signal)
  assert.equal(old[0].input, undefined, 'Older servers never attach ambiguous arguments to parallel results')
  assert.equal(old[0].id, old[1].id)
  globalThis.fetch = async () => new Response(activity({ type: 'new-unknown-card', data: {} }) + frame('done', {}), { headers: { 'Content-Type': 'text/event-stream' } })
  await assert.rejects(transport.stream(request, () => {}, signal), /Unsupported Coach activity/)
  globalThis.fetch = async () => new Response(activity({ type: 'tool_start', tool: 'unfinished' }), { headers: { 'Content-Type': 'text/event-stream' } })
  const partial = []
  await assert.rejects(transport.stream(request, e => partial.push(e), signal), /interrupted/)
  assert.equal(partial.at(-1).status, 'error')
} finally { globalThis.fetch = savedFetch }
console.log('Shared Coach transport regression passed: request parity, auth coherence, concurrent tools, rich blocks, follow-ups, interruption and capability guards')
