import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createServer } from 'node:http';

// Run the real preset middleware against an isolated store, never user presets.
const directory = await mkdtemp(join(tmpdir(), 'mockup-presets-check-'));
const cwd = process.cwd();
let server;
try {
  process.chdir(directory);
  const { presetStorePlugin } = await import('../preset-store.js');
  process.chdir(cwd);
  let middleware;
  presetStorePlugin().configureServer({ middlewares: { use(fn) { middleware = fn; } } });
  server = createServer((req, res) => middleware(req, res, () => { res.writeHead(404); res.end(); }));
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}/__mockup/presets`;
  const settings = { version: 1, preset: 'hero', lockedAxis: 'y', recording: { id: '12345678-1234-1234-1234-123456789012', name: 'Selected clip.mp4' }, values: {
    distance: 24, 'focal-length': 105, focus: -1.25, 'focus-range': 2.5, blur: .35, dof: true,
    aspect: '9:16', light: 1.8, 'lighting-preset': 'custom', 'key-color': '#ffeeaa',
    'key-power': 17, 'rim-enabled': false, 'rig-angle': 45, 'export-quality': 'ultra', 'legacy-rendering': true,
  } };
  async function send(method, path, body) {
    const response = await fetch(base + path, { method, headers: { 'Content-Type': 'application/json' }, body: body ? JSON.stringify(body) : undefined });
    return { status: response.status, result: await response.json() };
  }
  const first = await send('POST', '', { name: 'Test composition', settings });
  assert.equal(first.status, 201);
  const second = await send('POST', '', { name: 'Other composition', settings });
  const updated = structuredClone(settings);
  Object.assign(updated.values, { focus: -3.2, distance: 42, aspect: '16:9', 'key-power': 31, 'key-color': '#00ccff' });
  const patch = await send('PATCH', `?id=${first.result.preset.id}`, { settings: updated });
  assert.equal(patch.status, 200);
  assert.equal(patch.result.preset.id, first.result.preset.id);
  assert.equal(patch.result.preset.name, first.result.preset.name);
  assert.equal(patch.result.preset.createdAt, first.result.preset.createdAt);
  const { result } = await send('GET', '');
  assert.equal(result.presets.length, 2);
  assert.deepEqual(result.presets.find(p => p.id === first.result.preset.id).settings, updated);
  assert.deepEqual(result.presets.find(p => p.id === second.result.preset.id).settings, settings);
  assert.equal((await send('PATCH', '?id=missing', { settings })).status, 404);
  assert.equal((await send('PATCH', `?id=${first.result.preset.id}`, { settings: { version: 1, values: [] } })).status, 400);
  console.log('PASS: updating preserves preset identity, all focus/lighting/frame settings, and other presets');
} finally {
  process.chdir(cwd);
  if (server) await new Promise(resolve => server.close(resolve));
  await rm(directory, { recursive: true, force: true });
}
