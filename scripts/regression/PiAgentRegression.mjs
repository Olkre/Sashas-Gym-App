import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import fs from 'node:fs/promises'
import net from 'node:net'
import os from 'node:os'
import path from 'node:path'

// Actual Pi + SQLite + Cloudflare runtime, synthetic model/data fixtures.
// No provider credentials or live workout data are used.
const root = process.cwd()
const scratch = await fs.mkdtemp(path.join(os.tmpdir(), 'sgym-pi-regression-'))
const server = net.createServer()
server.listen(0, '127.0.0.1')
await once(server, 'listening')
const port = server.address().port
await new Promise(resolve => server.close(resolve))
const url = `http://127.0.0.1:${port}`
const secret = 'test-only-pi-bridge'
let output = ''
const worker = spawn(path.join(root, 'web/node_modules/.bin/wrangler'), [
  'dev', '--port', String(port), '--persist-to', scratch,
  '--var', `SGYM_PI_BRIDGE_SECRET:${secret}`, '--log-level', 'warn',
], { cwd: path.join(root, 'web'), env: { ...process.env, WRANGLER_SEND_METRICS: 'false', SGYM_PI_BRIDGE_SECRET: secret }, stdio: ['ignore', 'pipe', 'pipe'] })
worker.stdout.on('data', data => { output += data })
worker.stderr.on('data', data => { output += data })
try {
  const deadline = Date.now() + 45_000
  for (;;) {
    if (worker.exitCode !== null) throw new Error(`Local Worker exited: ${output}`)
    try {
      const response = await fetch(`${url}/api/agent-lab/pi/test/start`)
      if (response.status === 405) break
    } catch { /* Wait for the local runtime. */ }
    if (Date.now() > deadline) throw new Error(`Local Worker did not start: ${output}`)
    await new Promise(resolve => setTimeout(resolve, 200))
  }
  const runPath = `${url}/api/agent-lab/pi/00000000-0000-4000-8000-000000000000/start`
  for (const authorization of ['', 'Bearer wrong-secret']) {
    const response = await fetch(runPath, { method: 'POST', headers: { authorization }, body: '{}' })
    assert.equal(response.status, 401, 'Unauthenticated requests cannot reach an agent')
  }
  const test = spawn(process.execPath, ['scripts/regression/AgentLabRegression.mjs'], {
    cwd: root, stdio: 'inherit',
    env: { ...process.env, SGYM_PI_TEST_WORKER_URL: url, SGYM_PI_WORKER_URL: url, SGYM_PI_BRIDGE_SECRET: secret },
  })
  const [code] = await once(test, 'exit')
  assert.equal(code, 0, 'All five real agent loops must pass the shared fixtures')
  assert.doesNotMatch(output, /SQL query failed|Uncaught SqlError/, 'Cleanup must stop lifecycle jobs before deleting their SQLite tables')
  console.log('Pi Worker authorization and real Durable Object integration passed.')
} finally {
  const exited = once(worker, 'exit')
  worker.kill('SIGTERM')
  await exited
  await fs.rm(scratch, { recursive: true, force: true })
}
