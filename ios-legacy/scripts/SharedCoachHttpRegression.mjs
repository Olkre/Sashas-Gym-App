import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import ts from '../../node_modules/typescript/lib/typescript.js'

let code = ts.transpileModule(await readFile(new URL('../../convex/coachHttp.ts', import.meta.url), 'utf8'), {
  compilerOptions: { target: ts.ScriptTarget.ES2023, module: ts.ModuleKind.ESNext },
}).outputText
code = code.replace(/^import .*;?\n/gm, '')
const factory = new Function('getAuthUserId', 'httpAction', 'runCoachChat', code.replace('export function', 'function') + '\nreturn coachStreamHttpAction;')
let calls = 0
const seenUsers = []
const create = factory(async ctx => ctx.userId, fn => fn, async (ctx, args, chunk, activity, _experiment, _execution, onAnswer) => {
  calls++; seenUsers.push(ctx.userId)
  assert.equal(args.message, 'Hi')
  activity({ type: 'tool_start', callId: 'read-1', tool: 'sgym_recent_sessions', args: {} })
  activity({ type: 'tool_done', callId: 'read-1', tool: 'sgym_recent_sessions', result: '[]', ms: 2 })
  chunk('Hello')
  // Like the real engine: the answer is handed over before trailing saves settle.
  const result = { traces: [], usage: { input: 1, output: 1 }, model: args.model, followUps: ['Next?'] }
  await onAnswer?.(result)
  return result
})
const handler = create({ authenticatedOnly: true, corsHeaders: { 'Access-Control-Allow-Origin': '*' } })
const ctx = (userId, identity = true) => ({ userId, auth: { getUserIdentity: async () => identity ? { subject: `${userId}|session` } : null } })
const request = value => new Request('https://example.invalid/coach/shared/stream', { method: 'POST', body: JSON.stringify(value) })
const args = { message: 'Hi', model: 'test', history: [] }
for (const context of [ctx(null, false), ctx('user-a', false), ctx(null)]) {
  const response = await handler(context, request(args))
  assert.equal(response.status, 401)
  assert.equal(response.headers.get('cache-control'), 'no-store')
  assert.equal(calls, 0, 'Unauthenticated shared chat must never enter the guest-capable engine')
}
for (const value of [{ ...args, userId: 'other-user' }, { ...args, image: 'data:image/png;base64,example' }, { ...args, history: [{ role: 'user', content: 'Hi', image: 'example' }] }, { message: 'Hi' }]) {
  const response = await handler(ctx('user-a'), request(value))
  assert.equal(response.status, 400)
  assert.equal(calls, 0)
}
for (const userId of ['user-a', 'user-b']) {
  const response = await handler(ctx(userId), request(args))
  const text = await response.text()
  assert.equal(response.headers.get('content-type'), 'text/event-stream; charset=utf-8')
  assert.match(text, /event: chunk\ndata: {"content":"Hello"}/)
  assert.match(text, /"callId":"read-1"/)
  assert.match(text, /event: done/)
}
assert.deepEqual(seenUsers, ['user-a', 'user-b'], 'Identity comes only from the authenticated context')
const legacy = create({ authenticatedOnly: false, corsHeaders: {} })
assert.match(await (await legacy(ctx(null, false), request(args))).text(), /event: done/)
console.log('Shared Coach HTTP regression passed: sign-in gate, identity source, field rejection, SSE, call IDs and legacy guest compatibility')
