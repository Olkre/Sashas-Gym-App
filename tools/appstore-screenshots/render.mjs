// node render.mjs [id ...]   renders 1320x2868 PNGs (no alpha) into out/
import { createRequire } from 'node:module';
import { mkdir } from 'node:fs/promises';
import { cards } from './cards.js';
const require = createRequire(new URL('../mockup-studio/package.json', import.meta.url));
const { createServer } = await import(require.resolve('vite').replace(/index\.cjs$/, 'dist/node/index.js'));
const { chromium } = require('playwright');
const server = await createServer({ configFile: new URL('./vite.config.mjs', import.meta.url).pathname }); await server.listen();
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-angle=metal', '--enable-gpu', '--ignore-gpu-blocklist'] });
const hl = process.env.HL; // try one highlight style, e.g. HL=edge
const only = process.argv.slice(2); await mkdir(new URL('./out/', import.meta.url), { recursive: true });
try {
  for (const c of cards.filter(c => !only.length || only.some(o => c.id.startsWith(o)))) {
    const page = await browser.newPage({ viewport: { width: c.size?.[0] ?? 1320, height: c.size?.[1] ?? 2868 }, deviceScaleFactor: 1 });
    page.on('pageerror', e => console.error(c.id, e.message)); page.on('console', m => m.type() === 'error' && console.error(c.id, m.text()));
    await page.goto(`http://127.0.0.1:5181/?id=${c.id}${hl ? '&hl=' + hl : ''}`); await page.waitForFunction(() => window.ready, null, { timeout: 60000 });
    await page.screenshot({ path: new URL(`./out/${c.id}${hl ? '~' + hl : ''}.png`, import.meta.url).pathname }); await page.close(); console.log(c.id);
  }
} finally { await browser.close(); await server.close(); }
