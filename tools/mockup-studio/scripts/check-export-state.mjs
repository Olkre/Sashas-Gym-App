import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import vm from 'node:vm';
import { parseFrameRate } from './video-export.mjs';

const sourceRate = parseFrameRate('193000/4361');
assert.equal(sourceRate.ffmpeg, '193000/4361');
assert.ok(Math.abs(sourceRate.rate - 44.256) < 0.001);

const source = await readFile(new URL('../src.js', import.meta.url), 'utf8');
const handler = source.split("$('export').onclick = ")[1].split('\nasync function seek(')[0].trim().replace(/;$/, '');
for (const failure of ['capture', 'encode']) {
  const controls = { export: { disabled: false, textContent: 'Export video' }, status: { textContent: '' }, 'legacy-rendering': { checked: true }, 'export-quality': { value: 'high' }, viewport: { append() {} }, input: { disabled: false } };
  let restored = false, frames = 0;
  const video = { duration: 1, currentSrc: 'http://127.0.0.1:5178/recording.mp4', loop: true, currentTime: 0, pause() {}, addEventListener() {}, removeEventListener() {} };
  const sandbox = {
    $, ready: Promise.resolve(), recordingReady: Promise.resolve(), video, texture: { needsUpdate: false },
    renderer: { domElement: { toBlob(callback) {
      if (failure === 'capture') { callback(null); return; }
      callback(new Blob([Uint8Array.of(0xff, 0xd8, 0xff, 0xd9)]));
    } } },
    document: { querySelectorAll: () => Object.values(controls) },
    composer: { render() {} }, exportSize() {}, setView() {}, seek: async () => {}, restoreSize() { restored = true; },
    download() { throw new Error('failure path must not download'); },
    fetch: async (url, init) => {
      const path = String(url);
      if (path.startsWith('/api/source-fps')) return { ok: true, text: async () => JSON.stringify({ fps: 24, ffmpeg: '24/1', frames: 24 }) };
      if (path.startsWith('/api/export-mp4/start')) {
        assert.equal(init.headers['X-Mockup-Fps'], '24/1');
        return { ok: true, text: async () => JSON.stringify({ id: '11111111-1111-1111-1111-111111111111' }) };
      }
      if (path.includes('/frame')) { frames += 1; return { ok: true, text: async () => '' }; }
      if (path.includes('/cancel')) return { ok: true, text: async () => '' };
      return { ok: false, headers: { get: () => 'text/plain' }, text: async () => 'MP4 conversion failed.', blob: async () => new Blob() };
    },
    Blob, Uint8Array, AbortSignal, URL, location: { origin: 'http://127.0.0.1:5178' }, motionTime: 0, exporting: false, stopExport: null,
  };
  function $(id) { return controls[id]; }
  const run = vm.runInNewContext(`(${handler})`, sandbox);
  await Promise.race([run(), new Promise((_, reject) => setTimeout(() => reject(new Error('Export remained stuck')), 1000))]);
  assert.equal(sandbox.exporting, false, `${failure}: export must leave busy state`);
  assert.equal(controls.input.disabled, false, `${failure}: controls must unlock`);
  assert.equal(controls.export.textContent, 'Export video');
  assert.match(controls.status.textContent, /Export failed:/);
  assert.ok(restored, `${failure}: preview must restore`);
  if (failure === 'encode') assert.equal(frames, 24, 'export renders every source frame');
  console.log(`PASS: ${failure} failure restores the export UI`);
}
