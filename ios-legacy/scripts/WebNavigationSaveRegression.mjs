import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { build } from 'esbuild';

const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'sgym-web-navigation-'));
const originalWindow = globalThis.window;
try {
  const out = path.join(temp, 'navigation.mjs');
  await build({ entryPoints: ['web/src/navigation.ts'], outfile: out, bundle: true, platform: 'node', format: 'esm', logLevel: 'silent' });
  const events = new EventTarget();
  let location = new URL('https://sgym.test/app/dashboard');
  const history = { state: { sgymIndex: 0 }, pushState(state, _, href) { this.state = state; location = new URL(href, location); }, replaceState(state, _, href) { this.state = state; location = new URL(href, location); }, back() { throw new Error('Unexpected browser Back'); } };
  globalThis.window = { get location() { return location; }, history, scrollY: 350, dispatchEvent: event => events.dispatchEvent(event), addEventListener: (...args) => events.addEventListener(...args), removeEventListener: (...args) => events.removeEventListener(...args) };
  const { navigate, registerNavigationGuard, scrollForRoute } = await import(pathToFileURL(out));
  let release;
  let saves = 0;
  const pending = new Promise(resolve => { release = resolve; });
  const unregister = registerNavigationGuard(async () => { saves++; await pending; });
  const navigation = navigate('/coach');
  assert.equal(location.pathname, '/app/dashboard', 'Navigation waits for pending workout edits');
  release();
  await navigation;
  assert.equal(saves, 1);
  assert.equal(location.pathname, '/app/coach');
  unregister();
  window.scrollY = 120;
  await navigate('/dashboard');
  assert.equal(scrollForRoute(location.pathname), 350, 'Home restores its tab scroll position');
  const fail = registerNavigationGuard(async () => { throw new Error('Offline'); });
  await navigate('/settings');
  assert.equal(location.pathname, '/app/dashboard', 'A failed save keeps the editor open');
  fail();
  await navigate('/settings');
  assert.equal(location.pathname, '/app/settings');
  console.log('Web navigation save regression passed: navigation waits for saves, failures block leaving, and tabs restore scroll.');
} finally {
  if (originalWindow === undefined) delete globalThis.window;
  else globalThis.window = originalWindow;
  await fs.rm(temp, { recursive: true, force: true });
}
