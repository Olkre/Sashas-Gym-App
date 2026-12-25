import { randomUUID } from 'node:crypto';
import { mkdir, readFile, writeFile, stat, rm } from 'node:fs/promises';
import { createReadStream, createWriteStream } from 'node:fs';
import { pipeline } from 'node:stream/promises';
import { Transform } from 'node:stream';
import { resolve, join } from 'node:path';

export function recordingStorePlugin({ directory = resolve(process.cwd(), '.mockup-recordings') } = {}) {
  // Connect's use() returns the app function. Returning it from configureServer
  // makes Vite call that app with no request and the dev server fails to start.
  const install = server => { server.middlewares.use(async (req, res, next) => {
    const pathname = req.url?.split('?')[0];
    if (!pathname?.startsWith('/__mockup/recordings')) return next();
    const send = (status, value) => { res.writeHead(status, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' }); res.end(JSON.stringify(value)); };
    try {
      if (pathname === '/__mockup/recordings' && req.method === 'POST') {
        if (req.headers.origin !== `http://${req.headers.host}` || req.headers['x-mockup-recording'] !== '1') return send(403, { error: 'Choose a video from the local studio.' });
        const type = req.headers['content-type']?.split(';')[0];
        if (!['video/mp4', 'video/webm', 'video/quicktime', 'application/octet-stream'].includes(type)) return send(400, { error: 'Choose an MP4, MOV, or WebM recording.' });
        const name = decodeURIComponent(req.headers['x-recording-name'] || 'Recording').slice(0, 240);
        const id = randomUUID();
        await mkdir(directory, { recursive: true, mode: 0o700 });
        const path = join(directory, `${id}.video`);
        let bytes = 0;
        try {
          const limit = new Transform({ transform(chunk, encoding, callback) {
            bytes += chunk.length;
            callback(bytes > 1024 ** 3 ? new Error('Recording exceeds 1 GB.') : null, chunk);
          } });
          await pipeline(req, limit, createWriteStream(path, { mode: 0o600, flags: 'wx' }));
          if (!bytes) throw new Error('The selected recording is empty.');
          await writeFile(join(directory, `${id}.json`), JSON.stringify({ id, name, type }), { mode: 0o600 });
          send(201, { recording: { id, name } });
        } catch (error) { await rm(path, { force: true }); throw error; }
        return;
      }
      const id = pathname.slice('/__mockup/recordings/'.length);
      if (!/^[a-f0-9-]{36}$/.test(id) || !['GET', 'HEAD'].includes(req.method)) return send(404, { error: 'Recording not found.' });
      const metadata = JSON.parse(await readFile(join(directory, `${id}.json`), 'utf8'));
      const path = join(directory, `${id}.video`), { size } = await stat(path);
      let start = 0, end = size - 1, status = 200;
      if (req.headers.range) {
        const range = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range);
        if (!range || (!range[1] && !range[2])) { res.writeHead(416, { 'Content-Range': `bytes */${size}` }); res.end(); return; }
        start = range[1] ? Number(range[1]) : Math.max(0, size - Number(range[2]));
        end = range[1] && range[2] ? Math.min(Number(range[2]), size - 1) : size - 1;
        if (start > end || start >= size) { res.writeHead(416, { 'Content-Range': `bytes */${size}` }); res.end(); return; }
        status = 206;
      }
      res.writeHead(status, { 'Content-Type': metadata.type, 'Content-Length': end - start + 1, 'Accept-Ranges': 'bytes', 'Cache-Control': 'private, max-age=31536000, immutable', ...(status === 206 ? { 'Content-Range': `bytes ${start}-${end}/${size}` } : {}) });
      if (req.method === 'HEAD') res.end();
      else await pipeline(createReadStream(path, { start, end }), res);
    } catch (error) {
      if (!res.headersSent && !res.destroyed) send(error.code === 'ENOENT' ? 404 : 500, { error: error.code === 'ENOENT' ? 'The saved recording is no longer available.' : error.message });
    }
  }); };
  return { name: 'mockup-recording-store', configureServer: install, configurePreviewServer: install };
}
