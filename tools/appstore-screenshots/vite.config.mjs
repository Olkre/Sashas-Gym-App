import { resolve } from 'node:path';
const studio = resolve(import.meta.dirname, '../mockup-studio');
export default {
  root: import.meta.dirname,
  publicDir: resolve(studio, 'public'),
  resolve: { alias: { three: resolve(studio, 'node_modules/three') } },
  server: { host: '127.0.0.1', port: 5181, strictPort: true, fs: { allow: [resolve(studio, '..')] }, hmr: false },
  cacheDir: resolve(studio, 'node_modules/.vite-appstore'),
};
