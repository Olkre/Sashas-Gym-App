// node render.mjs header|search [--fps 60] [--out file.mp4]      full loop
// node render.mjs header --stills 0,1.6,4                        PNG checks into out/
import { createRequire } from 'node:module';
import { mkdir } from 'node:fs/promises';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { formats } from './timeline.js';
const require = createRequire(new URL('../mockup-studio/package.json', import.meta.url));
const { createServer } = await import(require.resolve('vite').replace(/index\.cjs$/, 'dist/node/index.js'));
const { chromium } = require('playwright');
const [f = 'header', ...a] = process.argv.slice(2), opt = (n, d) => a.includes('--' + n) ? a[a.indexOf('--' + n) + 1] : d, F = formats[f], fps = +opt('fps', 60);
const dir = new URL('./out/', import.meta.url).pathname; await mkdir(dir, { recursive: true });
const server = await createServer({ configFile: new URL('./vite.config.mjs', import.meta.url).pathname }); await server.listen();
const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-angle=metal', '--enable-gpu', '--ignore-gpu-blocklist', '--force-color-profile=srgb'] });
try {
  const page = await browser.newPage({ viewport: { width: F.W, height: F.H }, deviceScaleFactor: 1 });
  page.on('pageerror', e => console.error(e.message)); page.on('console', m => m.type() === 'error' && console.error(m.text()));
  await page.goto(`http://127.0.0.1:${server.config.server.port}/?f=${f}`); await page.waitForFunction(() => window.ready, null, { timeout: 90000 });
  if (a.includes('--parts')) console.log((await page.evaluate(() => window.parts)).join('\n'));
  if (opt('stills')) for (const t of opt('stills').split(',')) { await page.evaluate(t => window.seek(t), +t); await page.screenshot({ path: `${dir}${f}-${t}.png` }); }
  else {
    const n = Math.round(await page.evaluate(() => window.duration) * fps), file = opt('out', `${dir}${f}.mp4`);
    const ff = spawn('ffmpeg', ['-y', '-v', 'error', '-f', 'image2pipe', '-c:v', 'mjpeg', '-r', fps, '-i', '-', '-vf', `scale=${opt('scale', F.W + ':' + F.H)}:flags=lanczos+accurate_rnd+full_chroma_int:in_range=full:out_range=tv:out_color_matrix=bt709,format=yuv420p`, '-c:v', 'libx264', '-profile:v', 'high', '-preset', 'medium', '-crf', '17', '-bf', '2', '-g', fps, '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709', '-color_range', 'tv', '-movflags', '+faststart', '-r', fps, file], { stdio: ['pipe', 'inherit', 'inherit'] });
    for (let i = 0; i < n; i++) { await page.evaluate(t => window.seek(t), i / fps); const b = await page.screenshot({ type: 'jpeg', quality: 97 }); if (!ff.stdin.write(b)) await once(ff.stdin, 'drain'); if (i % 60 === 0) console.log(i, '/', n); }
    ff.stdin.end(); const [code] = await once(ff, 'close'); if (code) process.exitCode = code;
  }
} finally { await browser.close(); await server.close(); }
