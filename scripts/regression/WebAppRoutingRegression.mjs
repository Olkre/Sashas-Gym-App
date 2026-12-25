import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { build } from 'esbuild';

const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'sgym-web-routing-'));
const originalRewriter = globalThis.HTMLRewriter;
try {
  await build({
    entryPoints: ['web/worker.ts', 'web/src/app-paths.ts'], outdir: temp,
    bundle: true, platform: 'node', format: 'esm', outExtension: { '.js': '.mjs' }, logLevel: 'silent',
    // The real Pi/Cloudflare runtime is covered by PiAgentRegression. This
    // routing test only needs to establish which handler receives the request.
    plugins: [{ name: 'pi-route-fixture', setup(builder) {
      builder.onResolve({ filter: /^\.\/pi-agent$/ }, () => ({ path: 'pi-route-fixture', namespace: 'fixture' }));
      builder.onResolve({ filter: /^\.\/chat\/worker$/ }, () => ({ path: 'coach-route-fixture', namespace: 'fixture' }));
      builder.onLoad({ filter: /pi-route-fixture/, namespace: 'fixture' }, () => ({ contents: 'export class SGymPiAgent {}; export function handlePiRequest() { return new Response("private Pi bridge", {status: 401}); }' }));
      builder.onLoad({ filter: /coach-route-fixture/, namespace: 'fixture' }, () => ({ contents: 'export default { fetch() { return new Response("coach fixture"); } }' }));
    } }],
  });
  const { appHref, appPathname, isAppPath } = await import(pathToFileURL(path.join(temp, 'src/app-paths.mjs')));
  const { default: worker } = await import(pathToFileURL(path.join(temp, 'worker.mjs')));
  for (const [input, expected] of [['/', '/app/'], ['/dashboard#sessions', '/app/dashboard#sessions'], ['/labs/agents?signin=1', '/app/labs/agents?signin=1'], ['/app?signin=1', '/app?signin=1'], ['/app/labs/agents', '/app/labs/agents'], ['#home', '#home'], ['https://example.com', 'https://example.com'], ['//example.com/a', '//example.com/a']]) {
    assert.equal(appHref(input), expected);
  }
  assert.equal(appPathname('/app'), '/');
  assert.equal(appPathname('/app/'), '/');
  assert.equal(appPathname('/app/labs/agents/'), '/labs/agents');
  assert.equal(isAppPath('/application'), false);

  globalThis.HTMLRewriter = class {
    on(selector, handler) { assert.equal(selector, 'a[href]'); this.handler = handler; return this; }
    transform(response) {
      const links = ['https://sgym-web.oleksandr-kre.workers.dev', 'https://apps.apple.com/app/sgym', '/usage-demo'];
      for (let i = 0; i < links.length; i++) this.handler.element({ getAttribute: () => links[i], setAttribute: (_, value) => { links[i] = value; } });
      assert.deepEqual(links, ['/app/', 'https://apps.apple.com/app/sgym', '/usage-demo']);
      return response;
    }
  };
  const assetPaths = [];
  const landingPaths = [];
  const env = {
    ASSETS: { async fetch(request) {
      const pathname = new URL(request.url).pathname;
      assetPaths.push(pathname);
      return ['/index.html', '/assets/main.js', '/icons/flame.svg', '/.well-known/apple-app-site-association'].includes(pathname)
        ? new Response(pathname, { headers: { 'content-type': pathname.endsWith('.js') ? 'text/javascript' : 'text/html' } })
        : new Response('missing', { status: 404 });
    } },
    LANDING: { async fetch(request) { landingPaths.push(new URL(request.url).pathname); return new Response('original landing', { headers: { 'content-type': 'text/html' } }); } },
  };
  const fetch = (route, options) => worker.fetch(new Request(`https://sgym.fyi${route}`, options), env);
  assert.equal((await fetch('/api/agent-lab/pi/attempt/start', { method: 'POST' })).status, 401);
  assert.equal(assetPaths.length, 0, 'Pi requests must not receive the app shell');
  assert.equal(landingPaths.length, 0, 'Pi requests must not reach the landing Worker');
  for (const route of ['/', '/usage-demo', '/_astro/landing.css', '/application']) {
    assert.equal(await (await fetch(route)).text(), 'original landing');
  }
  assert.deepEqual(landingPaths, ['/', '/usage-demo', '/_astro/landing.css', '/application']);
  for (const route of ['/app', '/app/', '/app/dashboard', '/app/feed', '/app/labs/agents', '/app/exercises/abc', '/app/coach', '/app/session', '/app/sessions', '/app/planned-workouts', '/app/exercises/new', '/app/exercises/abc/edit']) {
    assert.equal(await (await fetch(route)).text(), '/index.html');
  }
  assert.equal(await (await fetch('/app/assets/main.js')).text(), '/assets/main.js');
  assert.equal(await (await fetch('/app/icons/flame.svg')).text(), '/icons/flame.svg');
  assert.equal(await (await fetch('/.well-known/apple-app-site-association')).text(), '/.well-known/apple-app-site-association');
  for (const route of ['/app/assets/missing.js', '/app/icons/missing', '/app/missing.png']) assert.equal((await fetch(route)).status, 404);
  assert.equal((await fetch('/app/labs/agents', { method: 'POST' })).status, 404);
  for (const route of ['/dashboard', '/feed', '/labs/agents?signin=1', '/sessions/abc', '/coach', '/session', '/planned-workouts', '/?signin=1']) {
    const response = await fetch(route);
    assert.equal(response.status, 308);
    assert.equal(response.headers.get('location'), `https://sgym.fyi/app${route}`);
  }
  assert.ok(assetPaths.every(route => !route.startsWith('/app')));
  const auth = await fs.readFile('web/src/features/auth/AuthScreen.tsx', 'utf8');
  assert.ok(auth.includes('redirectTo: window.location.origin + appHref(window.location.pathname)'));
  console.log('Web routing regression passed: landing, app routes/assets, and auth return paths.');
} finally {
  if (originalRewriter === undefined) delete globalThis.HTMLRewriter;
  else globalThis.HTMLRewriter = originalRewriter;
  await fs.rm(temp, { recursive: true, force: true });
}
