import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createServer } from 'node:http';
import { recordingStorePlugin } from '../recording-store.js';

const directory = await mkdtemp(join(tmpdir(), 'mockup-recordings-check-'));
let server;
try {
  let middleware;
  const plugin = recordingStorePlugin({ directory });
  const returned = plugin.configureServer({ middlewares: { use(fn) { middleware = fn; return function connectApp() {}; } } });
  assert.equal(returned, undefined);
  server = createServer((req, res) => middleware(req, res, () => { res.writeHead(404); res.end(); }));
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const origin = `http://127.0.0.1:${server.address().port}`;
  const bytes = Buffer.from('recording-test-data');
  const upload = await fetch(`${origin}/__mockup/recordings`, { method: 'POST', headers: { Origin: origin, 'X-Mockup-Recording': '1', 'X-Recording-Name': encodeURIComponent('Selected video ü.mp4'), 'Content-Type': 'video/mp4' }, body: bytes });
  assert.equal(upload.status, 201);
  const { recording } = await upload.json();
  assert.equal(recording.name, 'Selected video ü.mp4');
  const url = `${origin}/__mockup/recordings/${recording.id}`;
  assert.deepEqual(Buffer.from(await (await fetch(url)).arrayBuffer()), bytes);
  const range = await fetch(url, { headers: { Range: 'bytes=2-7' } });
  assert.equal(range.status, 206);
  assert.deepEqual(Buffer.from(await range.arrayBuffer()), bytes.subarray(2, 8));
  const suffix = await fetch(url, { headers: { Range: 'bytes=-4' } });
  assert.deepEqual(Buffer.from(await suffix.arrayBuffer()), bytes.subarray(-4));
  assert.equal((await fetch(url, { headers: { Range: 'bytes=1000-' } })).status, 416);
  assert.equal((await fetch(`${origin}/__mockup/recordings`, { method: 'POST', headers: { Origin: 'https://other.example', 'X-Mockup-Recording': '1', 'Content-Type': 'video/mp4' }, body: bytes })).status, 403);
  console.log('PASS: recordings persist as local files, stream byte ranges, and reject uploads from other origins');
} finally {
  if (server) await new Promise(resolve => server.close(resolve));
  await rm(directory, { recursive: true, force: true });
}
