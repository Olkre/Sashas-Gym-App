import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import ts from '../../node_modules/typescript/lib/typescript.js'

async function load(path) {
  const code = ts.transpileModule(await readFile(new URL(path, import.meta.url), 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2023 },
  }).outputText
  return import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`)
}
const { createHistoryStore, browserHistory } = await load('../src/lib/history.ts')
const { resolveModel } = await load('../src/lib/models.ts')
const oldStorage = globalThis.localStorage
const storage = new Map()
globalThis.localStorage = {
  getItem: key => storage.get(key) ?? null,
  setItem: (key, value) => storage.set(key, value),
}
try {
  const a = createHistoryStore('test-shared:deployment:user-a')
  const b = createHistoryStore('test-shared:deployment:user-b')
  const anotherDeployment = createHistoryStore('test-shared:another:user-a')
  const message = content => [{ id: 'message', role: 'user', content }]
  browserHistory.saveConversation('same-id', message('Legacy owner data'), 'legacy')
  assert.deepEqual(a.loadHistory(), [])
  assert.deepEqual(b.loadHistory(), [])
  a.saveConversation('same-id', message('Private A'), 'custom/server-model')
  b.saveConversation('same-id', message('Private B'), 'other-model')
  assert.equal(a.loadHistory()[0].messages[0].content, 'Private A')
  assert.equal(b.loadHistory()[0].messages[0].content, 'Private B')
  assert.deepEqual(anotherDeployment.loadHistory(), [])
  const lateOldAccountCallback = () => a.saveConversation('same-id', message('Late A response'), 'custom/server-model')
  lateOldAccountCallback()
  assert.equal(b.loadHistory()[0].messages[0].content, 'Private B')
  a.deleteConversation('same-id')
  assert.deepEqual(a.loadHistory(), [])
  assert.equal(b.loadHistory().length, 1)
  assert.equal(browserHistory.loadHistory()[0].messages[0].content, 'Legacy owner data')
  const options = [{ id: 'custom/server-model', label: 'Custom server model' }]
  assert.equal(resolveModel('custom/server-model', options), 'custom/server-model')
  assert.equal(resolveModel('disabled', options), 'custom/server-model')
  assert.equal(resolveModel('anything', []), '')
  storage.set('bad-history', JSON.stringify([null, {}, { id: 'x', title: 'x', updatedAt: 'invalid', messages: [] }]))
  assert.deepEqual(createHistoryStore('bad-history').loadHistory(), [])
  globalThis.localStorage = { getItem() { throw new Error('blocked') }, setItem() { throw new Error('blocked') } }
  assert.deepEqual(a.loadHistory(), [])
  a.saveConversation('x', message('No storage'))
  a.deleteConversation('x')
} finally { globalThis.localStorage = oldStorage }
console.log('Scoped history regression passed: account/deployment isolation, late callbacks, deletion, legacy preservation and custom model IDs')
