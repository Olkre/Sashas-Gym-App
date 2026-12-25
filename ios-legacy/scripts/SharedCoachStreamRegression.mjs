import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import ts from '../../node_modules/typescript/lib/typescript.js'

const source = await readFile(new URL('../../shared/coach/stream.ts', import.meta.url), 'utf8')
const code = ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2023, module: ts.ModuleKind.ESNext } }).outputText
const { createCoachClient, readCoachStream } = await import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`)
const signal = new AbortController().signal
const fixture = ': keepalive\r\nevent: chunk\r\ndata: {"content":"Hello 🏋️"}\r\n\r\nevent: activity\r\ndata: {"type":"ui",\r\ndata: "chart":{"points":[1,2]}}\r\n\r\nevent: done\r\ndata: {"model":"test","usage":{"input":10,"output":20},"followUps":["Next?"]}'
function body(text, size = 1) {
  const bytes = new TextEncoder().encode(text)
  let offset = 0
  return new ReadableStream({ pull(controller) {
    if (offset >= bytes.length) { controller.close(); return }
    controller.enqueue(bytes.slice(offset, offset += size))
  } })
}
const events = []
for await (const event of readCoachStream(body(fixture), signal)) events.push(event)
assert.deepEqual(events, [
  { type: 'chunk', content: 'Hello 🏋️' },
  { type: 'activity', activity: { type: 'ui', chart: { points: [1,2] } } },
  { type: 'done', result: { model: 'test', usage: { input: 10, output: 20 }, followUps: ['Next?'] } },
])
async function consume(stream, s = signal) { for await (const _ of readCoachStream(stream, s)) { /* consume */ } }
await assert.rejects(consume(body('event: chunk\ndata: {"content":"Partial"}\n\n')), /interrupted/)
await assert.rejects(consume(body('event: chunk\ndata: invalid\n\n')), /Invalid Coach/)
await assert.rejects(consume(body('event: error\ndata: {"message":"Allowance exceeded"}\n\n')), /Allowance exceeded/)
await assert.rejects(consume(body('event: unexpected\ndata: {}\n\n')), /Unsupported Coach/)
await assert.rejects(consume(body('data: ' + 'x'.repeat(1_048_577), 65_536)), /too large/)
let cancelled = false
const stop = new AbortController()
const blocked = new ReadableStream({ cancel() { cancelled = true } })
const consuming = consume(blocked, stop.signal)
stop.abort()
await assert.rejects(consuming, { name: 'AbortError' })
assert.ok(cancelled)
for (const siteUrl of ['http://example.invalid', 'https://user:password@example.invalid', 'https://example.invalid/?token=secret', 'https://example.invalid/path']) {
  assert.throws(() => createCoachClient({ siteUrl, getToken: async () => 'test' }), /HTTPS backend origin/)
}
const originalFetch = globalThis.fetch
let calls = 0
let token = 'first-session'
const request = { requestId: 'test-turn', message: 'Hi', model: 'test', history: [], conversationId: 'stable-thread', timeZone: 'America/New_York' }
const client = createCoachClient({ siteUrl: 'https://example.invalid', getToken: async () => token })
try {
  globalThis.fetch = async (url, init) => {
    calls++
    assert.equal(url, 'https://example.invalid/coach/shared/stream')
    assert.equal(init.headers.Authorization, `Bearer ${token}`)
    assert.equal(init.redirect, 'error')
    assert.equal(init.credentials, 'omit')
    assert.equal(init.cache, 'no-store')
    assert.deepEqual(JSON.parse(init.body), request)
    return new Response(body(fixture, 17), { headers: { 'Content-Type': 'text/event-stream; charset=utf-8' } })
  }
  const received = []
  await client(request, event => received.push(event), signal)
  assert.deepEqual(received, events)
  token = 'refreshed-session'
  await client(request, () => {}, signal)
  assert.equal(calls, 2)
  await assert.rejects(client({ ...request, image: 'secret-image' }, () => {}, signal), /Unsupported Coach request/)
  await assert.rejects(client({ ...request, userId: 'other-user' }, () => {}, signal), /Unsupported Coach request/)
  await assert.rejects(client({ ...request, history: [{ role: 'user', content: 'Hi', image: 'image' }] }, () => {}, signal), /Unsupported Coach request/)
  token = null
  await assert.rejects(client(request, () => {}, signal), /Sign in/)
  assert.equal(calls, 2)
  token = 'valid'
  globalThis.fetch = async () => { calls++; return new Response('{"error":"Session expired"}', { status: 401 }) }
  await assert.rejects(client(request, () => {}, signal), /Session expired/)
  assert.equal(calls, 3, 'Never automatically replay a turn that might execute writes')
  globalThis.fetch = async () => new Response('<html>Sign in</html>', { headers: { 'Content-Type': 'text/html' } })
  await assert.rejects(client(request, () => {}, signal), /Expected a Coach event stream/)
  globalThis.fetch = async () => new Response(body(fixture), { headers: { 'Content-Type': 'text/event-stream' } })
  await assert.rejects(client(request, () => { throw new Error('Renderer failed') }, signal), /Renderer failed/)
} finally { globalThis.fetch = originalFetch }
console.log('Shared Coach stream regression passed: framing, Unicode, rich payloads, completion, errors, cancellation, refreshed auth and no replay')
