import { getExportQuality } from '../export-quality.js';
import { randomUUID } from 'node:crypto';
import { spawn, execFile } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { createReadStream, createWriteStream } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pipeline } from 'node:stream/promises';
import { Transform } from 'node:stream';
import { promisify } from 'node:util';

const runFfprobe = promisify(execFile);

export function parseFrameRate(value) {
  const text = String(value ?? '').trim();
  const ratio = /^(\d+)\/(\d+)$/.exec(text);
  const rate = ratio ? Number(ratio[1]) / Number(ratio[2]) : Number(text);
  if (!Number.isFinite(rate) || rate < 1 || rate > 240) throw new Error('Export frame rate must be between 1 and 240.');
  return { rate, ffmpeg: ratio ? `${Number(ratio[1])}/${Number(ratio[2])}` : String(rate) };
}

export async function probeFrameRate(file) {
  let stdout;
  try {
    ({ stdout } = await runFfprobe('ffprobe', ['-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=avg_frame_rate,nb_frames', '-show_entries', 'format=duration', '-of', 'json', file]));
  } catch (error) {
    throw new Error(error.code === 'ENOENT' ? 'ffprobe is required to read the recording frame rate.' : 'Could not read the recording frame rate.');
  }
  const data = JSON.parse(stdout);
  const parsed = parseFrameRate(data.streams?.[0]?.avg_frame_rate);
  const counted = Number(data.streams?.[0]?.nb_frames);
  const duration = Number(data.format?.duration);
  const frames = Number.isInteger(counted) && counted > 0 ? counted : Math.max(1, Math.round(duration * parsed.rate));
  return { fps: parsed.rate, ffmpeg: parsed.ffmpeg, frames };
}

function recordingFile(src) {
  if (src === '/recording.mp4') return resolve('public/recording.mp4');
  const id = /^\/__mockup\/recordings\/([a-f0-9-]{36})$/.exec(src || '')?.[1];
  return id ? resolve('.mockup-recordings', `${id}.video`) : null;
}

export function encodeMp4(input, output, qualityName = 'standard', fps = 30) {
  const quality = getExportQuality(qualityName);
  const rate = parseFrameRate(fps);
  // One input image becomes one output frame at the source rate. The fps
  // filter would drop or repeat frames, so the rate is set on the input.
  return new Promise((resolve, reject) => {
    const child = spawn('ffmpeg', ['-hide_banner', '-loglevel', 'error', '-y', '-framerate', rate.ffmpeg, '-f', 'image2pipe', '-vcodec', 'mjpeg', '-i', input, '-an', '-vf', 'scale=trunc(iw/2)*2:trunc(ih/2)*2', '-c:v', 'libx264', '-tag:v', 'avc1', '-preset', quality.preset, '-crf', String(quality.crf), '-pix_fmt', 'yuv420p', '-movflags', '+faststart', output]);
    let errors = '';
    child.stderr.on('data', data => { errors = (errors + data).slice(-4000); });
    const timer = setTimeout(() => { child.kill('SIGKILL'); }, 15 * 60 * 1000);
    child.once('error', error => { clearTimeout(timer); reject(new Error(error.code === 'ENOENT' ? 'ffmpeg is required for MP4 export. Install ffmpeg and restart the server.' : error.message)); });
    child.once('close', code => { clearTimeout(timer); code === 0 ? resolve() : reject(new Error(errors || 'Video encoding failed or timed out.')); });
  });
}

function studioRequest(req) {
  const host = req.headers.host || '';
  const origin = req.headers.origin;
  return /^(127\.0\.0\.1|localhost)(:\d+)?$/.test(host) && (!origin || origin === `http://${host}`);
}
function exportSessionId(url) {
  const id = url.searchParams.get('id') || '';
  return /^[0-9a-f-]{36}$/.test(id) ? id : '';
}
function appendFrame(req, file, session) {
  const counter = new Transform({ transform(chunk, encoding, callback) {
    session.bytes += chunk.length;
    callback(session.bytes > 4 * 1024 * 1024 * 1024 ? new Error('Export exceeds 4 GB. Save a shorter clip.') : null, chunk);
  } });
  const done = pipeline(req, counter, createWriteStream(file, { flags: 'a' }));
  session.tail = session.tail.then(() => done, () => done);
  return session.tail;
}

export function videoExportPlugin() {
  const sessions = new Map();
  const install = server => { server.middlewares.use(async (req, res, next) => {
    const url = new URL(req.url, 'http://127.0.0.1');
    if (url.pathname === '/api/source-fps' && req.method === 'GET') {
      if (!studioRequest(req)) { res.writeHead(403); res.end('Export must originate from Mockup Studio.'); return; }
      try {
        const file = recordingFile(url.searchParams.get('src'));
        if (!file) { res.writeHead(400, { 'Content-Type': 'text/plain' }); res.end('Unknown recording.'); return; }
        const rate = await probeFrameRate(file);
        res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
        res.end(JSON.stringify(rate));
      } catch (error) {
        if (!res.headersSent) { res.writeHead(500, { 'Content-Type': 'text/plain' }); res.end(error.message); }
      }
      return;
    }
    if (!url.pathname.startsWith('/api/export-mp4')) return next();
    if (req.method !== 'POST') { res.writeHead(405); res.end('Use POST'); return; }
    if (!studioRequest(req) || req.headers['x-mockup-export'] !== '1') {
      res.writeHead(403); res.end('Export must originate from Mockup Studio.'); return;
    }
    const fail = error => { if (!res.headersSent && !res.destroyed) { res.writeHead(500, { 'Content-Type': 'text/plain' }); res.end(error.message); } };
    if (url.pathname === '/api/export-mp4/start') {
      try {
        const id = randomUUID();
        const directory = await mkdtemp(join(tmpdir(), 'mockup-export-'));
        sessions.set(id, { directory, input: join(directory, 'recording'), bytes: 0, tail: Promise.resolve(), fps: req.headers['x-mockup-fps'] || '30', quality: req.headers['x-mockup-quality'] });
        res.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
        res.end(JSON.stringify({ id }));
      } catch (error) { fail(error); }
      return;
    }
    const id = exportSessionId(url);
    const session = sessions.get(id);
    if (!session) { res.writeHead(404, { 'Content-Type': 'text/plain' }); res.end('Export session not found.'); return; }
    if (url.pathname === '/api/export-mp4/frame') {
      try { await appendFrame(req, session.input, session); res.writeHead(204); res.end(); }
      catch (error) { fail(error); }
      return;
    }
    if (url.pathname === '/api/export-mp4/cancel') {
      sessions.delete(id);
      await rm(session.directory, { recursive: true, force: true });
      res.writeHead(204); res.end();
      return;
    }
    if (url.pathname !== '/api/export-mp4/finish') { res.writeHead(404); res.end('Unknown export endpoint.'); return; }
    sessions.delete(id);
    const output = join(session.directory, 'export.mp4');
    try {
      await session.tail;
      if (!session.bytes) throw new Error('No video frames were recorded.');
      await encodeMp4(session.input, output, session.quality, session.fps);
      res.writeHead(200, { 'Content-Type': 'video/mp4', 'Content-Disposition': 'attachment; filename="sgym-mockup.mp4"', 'Cache-Control': 'no-store' });
      await pipeline(createReadStream(output), res);
    } catch (error) { fail(error); }
    finally { await rm(session.directory, { recursive: true, force: true }); }
  }); };
  return { name: 'local-mp4-export', configureServer: install, configurePreviewServer: install };
}
