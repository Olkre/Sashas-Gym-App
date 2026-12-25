import { randomUUID } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';

const storePath = resolve(process.cwd(), '.mockup-presets.json');
const apiPath = '/__mockup/presets';
async function readPresets() {
  try {
    const data = JSON.parse(await readFile(storePath, 'utf8'));
    return Array.isArray(data) ? data.filter(p => p && typeof p.id === 'string' && typeof p.name === 'string' && p.settings?.version === 1) : [];
  } catch (error) {
    if (error.code === 'ENOENT') return [];
    throw error;
  }
}
async function savePresets(presets) {
  await writeFile(storePath, `${JSON.stringify(presets, null, 2)}\n`, { mode: 0o600 });
}
async function readBody(req) {
  let body = '';
  for await (const chunk of req) {
    body += chunk;
    if (body.length > 1_000_000) throw new Error('Preset data is too large.');
  }
  return JSON.parse(body);
}
function validSettings(settings) {
  return settings?.version === 1 && settings.values && typeof settings.values === 'object' && !Array.isArray(settings.values);
}
function respond(res, status, payload) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(payload));
}
function middleware(req, res, next) {
  if (!req.url?.split('?')[0].startsWith(apiPath)) return next();
  if (!['127.0.0.1', '::1', '[::1]', 'localhost'].includes(req.socket.localAddress) && !req.socket.localAddress?.startsWith('127.')) {
    return respond(res, 403, { error: 'Preset storage is available from this computer only.' });
  }
  const url = new URL(req.url, 'http://localhost');
  Promise.resolve().then(async () => {
    const presets = await readPresets();
    if (url.pathname === apiPath && req.method === 'GET') return respond(res, 200, { presets });
    if (url.pathname === apiPath && req.method === 'POST') {
      const input = await readBody(req);
      const name = typeof input.name === 'string' ? input.name.trim().slice(0, 60) : '';
      if (!name || !validSettings(input.settings)) return respond(res, 400, { error: 'Enter a name and save a valid studio preset.' });
      if (presets.length >= 100) return respond(res, 400, { error: 'Preset limit reached. Delete a preset before saving another.' });
      const preset = { id: randomUUID(), name, createdAt: new Date().toISOString(), settings: input.settings };
      presets.push(preset); await savePresets(presets);
      return respond(res, 201, { preset });
    }
    if (url.pathname === apiPath && req.method === 'PATCH') {
      const input = await readBody(req);
      if (!validSettings(input.settings)) return respond(res, 400, { error: 'Save valid studio settings before updating a preset.' });
      const preset = presets.find(item => item.id === url.searchParams.get('id'));
      if (!preset) return respond(res, 404, { error: 'Preset not found.' });
      preset.settings = input.settings;
      preset.updatedAt = new Date().toISOString();
      await savePresets(presets);
      return respond(res, 200, { preset });
    }
    if (url.pathname === apiPath && req.method === 'DELETE') {
      const id = url.searchParams.get('id');
      const nextPresets = presets.filter(preset => preset.id !== id);
      if (nextPresets.length === presets.length) return respond(res, 404, { error: 'Preset not found.' });
      await savePresets(nextPresets); return respond(res, 200, { presets: nextPresets });
    }
    respond(res, 404, { error: 'Unknown preset endpoint.' });
  }).catch(error => respond(res, 500, { error: error.message || 'Preset storage is unavailable.' }));
}
export function presetStorePlugin() {
  return {
    name: 'mockup-preset-store',
    configureServer(server) { server.middlewares.use(middleware); },
    configurePreviewServer(server) { server.middlewares.use(middleware); },
  };
}
