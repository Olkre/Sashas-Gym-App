import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import ts from '../../node_modules/typescript/lib/typescript.js'

// Run the real gateway and auth verifier with a local JWKS and service binding.
const moduleUrl = (source) => `data:text/javascript;base64,${Buffer.from(source).toString('base64')}`
const compile = (source) => ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2023, module: ts.ModuleKind.ESNext } }).outputText
const paths = moduleUrl(compile(await readFile(new URL('../src/app-paths.ts', import.meta.url), 'utf8')))
const auth = moduleUrl(compile(await readFile(new URL('../chat-auth.ts', import.meta.url), 'utf8')))
const pi = moduleUrl('export class SGymPiAgent {}\nexport function handlePiRequest() { throw new Error("unexpected route") }')
const code = compile(await readFile(new URL('../worker.ts', import.meta.url), 'utf8'))
  .replaceAll("'./src/app-paths'", JSON.stringify(paths))
  .replaceAll("'./pi-agent'", JSON.stringify(pi))
  .replaceAll("'./chat-auth'", JSON.stringify(auth))
const worker = (await import(moduleUrl(code))).default

const issuer = 'https://test.invalid'
const owner = 'owner-id'
const keyPair = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify'])
const jwk = await crypto.subtle.exportKey('jwk', keyPair.publicKey)
jwk.kid = 'test-key'
globalThis.fetch = async (url) => {
  assert.equal(String(url), `${issuer}/.well-known/jwks.json`)
  return Response.json({ keys: [jwk] })
}
async function token(userId) {
  const header = Buffer.from(JSON.stringify({ alg: 'RS256', kid: jwk.kid })).toString('base64url')
  const payload = Buffer.from(JSON.stringify({ iss: issuer, aud: 'convex', sub: `${userId}|session`, exp: Math.floor(Date.now() / 1000) + 60 })).toString('base64url')
  const value = `${header}.${payload}`
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', keyPair.privateKey, new TextEncoder().encode(value))
  return `${value}.${Buffer.from(signature).toString('base64url')}`
}
let forwarded = 0
const env = {
  CONVEX_SITE_URL: issuer,
  CHAT_OWNER_USER_ID: owner,
  CHAT: { fetch: async (request) => { forwarded++; assert.equal(new URL(request.url).pathname, '/api/chat/warm'); return new Response('ok') } },
}
const request = (authorization) => new Request('https://example.invalid/app/api/chat/warm', { method: 'POST', headers: authorization ? { Authorization: `Bearer ${authorization}` } : {} })
assert.equal((await worker.fetch(request(), env)).status, 403)
assert.equal((await worker.fetch(request(await token('another-user')), env)).status, 403)
assert.equal(forwarded, 0)
assert.equal((await worker.fetch(request(await token(owner)), env)).status, 200)
assert.equal(forwarded, 1)
console.log('Chat warm-up authorization checks passed')
