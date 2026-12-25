import { parseFrameRate, probeFrameRate } from './video-export.mjs';
import { chromium } from 'playwright';
import { spawn } from 'node:child_process';
import { mkdir, writeFile, mkdtemp, rm, copyFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { once } from 'node:events';
import { createServer } from 'vite';

// npm run render -- --preset closeup --start 20 --duration 8 --output renders/closeup.mp4
const args = Object.fromEntries(process.argv.slice(2).reduce((pairs, arg, i, all) => {
  if (arg.startsWith('--')) pairs.push([arg.slice(2), all[i + 1]]); return pairs;
}, []));
const width = Number(args.width || 1080), height = Number(args.height || 1350);
const sourceRate = args.fps ? parseFrameRate(args.fps) : await probeFrameRate(resolve('public/recording.mp4'));
const fps = sourceRate.rate;
const start = Number(args.start || 0), requestedDuration = Number(args.duration || 8);
if (![width, height, fps, requestedDuration].every(n => Number.isFinite(n) && n > 0) || !Number.isFinite(start) || start < 0 || width % 2 || height % 2) throw new Error('Use positive dimensions (even pixels), fps and duration; start must be nonnegative.');
const output = resolve(args.output || 'renders/sgym-mockup.mp4');
const server = await createServer({ server: { host: '127.0.0.1', port: 5179, strictPort: true } });
let browser, encoder;
const frames = await mkdtemp(join(tmpdir(), 'sgym-mockup-'));
try {
  await server.listen();
  browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--autoplay-policy=no-user-gesture-required'] });
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
  page.on('pageerror', error => console.error(error));
  await page.goto('http://127.0.0.1:5179/?render');
  await page.evaluate(() => window.mockup.ready);
  const sourceDuration = await page.evaluate(() => window.mockup.duration());
  const duration = Math.min(requestedDuration, sourceDuration - start);
  if (duration <= 0) throw new Error('Start is past the end of the recording');
  await page.evaluate(config => window.mockup.configure(config), {
    'legacy-rendering': args.legacy === 'true', preset: args.preset || 'hero', 'lighting-preset': args.lighting || 'studio', aspect: `${width}:${height}`,
    ...(args.blur !== undefined ? { blur: Number(args.blur) } : {}),
    ...(args.focus !== undefined ? { focus: Number(args.focus) } : {}),
  });
  const count = Math.ceil(duration * fps);
  for (let i = 0; i < count; i++) {
    const data = await page.evaluate(t => window.mockup.frame(t), start + i / fps);
    if (!data.startsWith('data:image/png;base64,')) throw new Error('Canvas frame capture failed');
    await writeFile(join(frames, `${String(i).padStart(6, '0')}.png`), Buffer.from(data.split(',')[1], 'base64'));
    if (i % fps === 0) console.log(`Rendering ${Math.round(i / count * 100)}%`);
  }
  await mkdir(resolve(output, '..'), { recursive: true });
  encoder = spawn('ffmpeg', ['-hide_banner', '-loglevel', 'error', '-y', '-framerate', sourceRate.ffmpeg, '-i', join(frames, '%06d.png'), '-c:v', 'libx264', '-preset', 'medium', '-crf', '18', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', output], { stdio: 'inherit' });
  const [code] = await once(encoder, 'exit');
  if (code !== 0) throw new Error(`ffmpeg exited with ${code}`);
  await copyFile(resolve('public/models/ATTRIBUTION.txt'), `${output}.attribution.txt`);
  console.log(`Saved ${output}`);
} finally {
  await browser?.close(); await server.close(); await rm(frames, { recursive: true, force: true });
}
