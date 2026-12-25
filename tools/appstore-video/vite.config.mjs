import { fileURLToPath } from 'node:url';
const p = s => fileURLToPath(new URL(s, import.meta.url));
export default { root: p('.'), publicDir: p('../mockup-studio/public'), resolve: { alias: { three: p('../mockup-studio/node_modules/three') } },
  server: { host: '127.0.0.1', port: 5191, strictPort: true, hmr: false, fs: { allow: [p('..')] } },
  plugins: [{ name: 'captures', configureServer(s) { s.middlewares.use('/captures', (req, res) => { import('node:fs').then(fs => { fs.createReadStream(p('../appstore-screenshots/captures') + req.url.split('?')[0]).on('error', () => { res.statusCode = 404; res.end(); }).pipe(res); }); }); } }] };
