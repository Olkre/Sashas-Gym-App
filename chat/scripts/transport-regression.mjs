import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { resolve, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'
import ts from '../../node_modules/typescript/lib/typescript.js'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const cache = new Map()
async function load(path) {
  if (cache.has(path)) return cache.get(path)
  let code = ts.transpileModule(await readFile(path, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2023, module: ts.ModuleKind.ESNext },
  }).outputText
  for (const match of [...code.matchAll(/from\s+["']([^"']+)["']/g)]) {
    const next = match[1].startsWith('@/') ? resolve(root, 'src', `${match[1].slice(2)}.ts`)
      : resolve(dirname(path), `${match[1]}.ts`)
    code = code.replace(match[0], `from ${JSON.stringify(await load(next))}`)
  }
  const url = `data:text/javascript;base64,${Buffer.from(code).toString('base64')}`
  cache.set(path, url)
  return url
}
const { configureChatHost } = await import(await load(resolve(root, 'src/lib/host.ts')))
const { streamChat, warmSgym } = await import(await load(resolve(root, 'src/lib/chat.ts')))
const fetchBefore = globalThis.fetch
let calls = 0
const originalDateTimeFormat = Intl.DateTimeFormat
const controller = new AbortController()
const messages = [{ role: 'user', content: 'My last workout?', image: 'data:image/png;base64,example' }]
try {
  globalThis.fetch = async () => { calls++; throw new Error('Unexpected Worker call') }
  const events = []
  configureChatHost({ transport: {
    stream: async (request, emit, signal) => {
      assert.equal(signal, controller.signal)
      assert.deepEqual(request.messages, messages)
      assert.equal(request.conversationId, 'thread-1')
      assert.equal(request.model, 'test-model')
      assert.equal(request.timeZone, 'Pacific/Auckland')
      emit({ type: 'text', text: 'Your workout' })
      emit({ type: 'done' })
    },
  } })
  Intl.DateTimeFormat = function () { return { resolvedOptions: () => ({ timeZone: 'Pacific/Auckland' }) } }
  await streamChat(messages, 'test-model', event => events.push(event), controller.signal, 'thread-1', 'legacy-ticket')
  assert.deepEqual(events, [{ type: 'text', text: 'Your workout' }])
  assert.equal(await warmSgym(controller.signal), null)
  assert.equal(calls, 0, 'A custom backend never falls through to the owner-token Worker')

  configureChatHost({ transport: { stream: async () => { throw new Error('Expired session') } } })
  await assert.rejects(streamChat(messages, 'test-model', () => {}, controller.signal), /Expired session/)
  configureChatHost({ transport: { stream: async (_, emit) => emit({ type: 'error', message: 'Allowance exceeded' }) } })
  await assert.rejects(streamChat(messages, 'test-model', () => {}, controller.signal), /Allowance exceeded/)
  const stopped = new AbortController(); stopped.abort()
  await assert.rejects(streamChat(messages, 'test-model', () => {}, stopped.signal), { name: 'AbortError' })
  const ticket = { catalogTicket: 'host-ticket', expiresAt: 123 }
  configureChatHost({ transport: { stream: async () => {}, warm: async () => ticket } })
  assert.equal(await warmSgym(controller.signal), ticket)

  configureChatHost({ transport: undefined, headers: () => ({ Authorization: 'Bearer test-session' }) })
  globalThis.fetch = async (url, init) => {
    assert.equal(url, '/api/chat')
    assert.equal(init.headers.Authorization, 'Bearer test-session')
    const body = JSON.parse(init.body)
    assert.equal(body.model, 'test-model')
    assert.equal(body.catalogTicket, 'legacy-ticket')
    return new Response('data: {"type":"text","text":"Legacy still works"}\n\ndata: {"type":"done"}\n\n')
  }
  const legacy = []
  await streamChat(messages, 'test-model', event => legacy.push(event), controller.signal, 'thread-1', 'legacy-ticket')
  assert.deepEqual(legacy, [{ type: 'text', text: 'Legacy still works' }])
} finally {
  globalThis.fetch = fetchBefore
  Intl.DateTimeFormat = originalDateTimeFormat
  configureChatHost({ transport: undefined })
}
console.log('Transport regression passed: host routing, errors, abort, warm-up isolation, legacy compatibility')
