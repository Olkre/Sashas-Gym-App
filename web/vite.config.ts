import { defineConfig, type Plugin } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import fs from 'node:fs'
import path from 'node:path'
import { execSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

const webRoot = path.dirname(fileURLToPath(import.meta.url))
const repoRoot = path.resolve(webRoot, '..')
const webSrc = path.resolve(webRoot, 'src')
const chatRoot = path.resolve(repoRoot, 'chat')
const chatSrc = path.resolve(chatRoot, 'src')

const appVersion = JSON.parse(fs.readFileSync(path.resolve(webRoot, 'package.json'), 'utf8')).version as string

/** The deployed commit identifies the web build; it has no store build number. */
function appBuild() {
  const sha = process.env.GITHUB_SHA ?? process.env.WORKERS_CI_COMMIT_SHA
  if (sha) return sha.slice(0, 7)
  try {
    return execSync('git rev-parse --short=7 HEAD', { cwd: webRoot, stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim()
  } catch {
    return 'dev'
  }
}

/**
 * The chat app (../chat) is embedded at /app/chat straight from its source.
 * Both apps use "@/" for their own src folder, so resolve it per importer.
 */
function chatEmbed(): Plugin {
  return {
    name: 'sgym-chat-embed',
    enforce: 'pre',
    async resolveId(source, importer, options) {
      if (source === '@sgym/chat') return path.join(chatSrc, 'embed.tsx')
      if (source === '@sgym/chat/theme') return path.join(chatSrc, 'components/theme-provider.tsx')
      if (source === '@sgym/chat/host') return path.join(chatSrc, 'lib/host.ts')
      if (!source.startsWith('@/')) return null
      const base = importer && path.resolve(importer).startsWith(chatRoot + path.sep) ? chatSrc : webSrc
      return this.resolve(path.join(base, source.slice(2)), importer, { ...options, skipSelf: true })
    },
  }
}

/**
 * Inside web/src, `convex/react` resolves to a wrapper whose `useQuery`
 * answers from the local query cache while the live result loads
 * (src/lib/convex-react-cached.ts); the wrapper reaches the real module as
 * `convex-react-original`. Dependencies keep the real module.
 */
const cachedConvexReact = path.resolve(webSrc, 'lib/convex-react-cached.ts')
function convexQueryCache(): Plugin {
  return {
    name: 'sgym-convex-query-cache',
    enforce: 'pre',
    async resolveId(source, importer, options) {
      if (source === 'convex-react-original') return this.resolve('convex/react', importer, { ...options, skipSelf: true })
      if (source !== 'convex/react' || !importer) return null
      const from = path.resolve(importer.split('?')[0])
      if (!from.startsWith(webSrc + path.sep) || from === cachedConvexReact) return null
      return cachedConvexReact
    },
  }
}

/**
 * Demo mode runs the backend's own query and mutation code (../convex) in the
 * browser against an in-memory store. Those files share the web app's copy of
 * `convex`, and use a stand-in for the auth library's server half.
 */
function demoBackend(): Plugin {
  const convexDir = path.resolve(repoRoot, 'convex') + path.sep
  const authShim = path.resolve(webSrc, 'features/demo/backend/auth-server.ts')
  const webImporter = path.resolve(webSrc, 'main.tsx')
  return {
    name: 'sgym-demo-backend',
    enforce: 'pre',
    async resolveId(source, importer, options) {
      if (!importer || !path.resolve(importer).startsWith(convexDir)) return null
      if (source === '@convex-dev/auth/server') return authShim
      if (source === 'convex/server' || source === 'convex/values') return this.resolve(source, webImporter, { ...options, skipSelf: true })
      return null
    },
  }
}

/** Vite's public-dir copy has dropped dotfolders before. Keep the association file in dist. */
function preserveAppleAppSiteAssociation(): Plugin {
  const source = path.resolve(webRoot, 'public/.well-known/apple-app-site-association')
  const headers = path.resolve(webRoot, 'public/_headers')
  return {
    name: 'preserve-apple-app-site-association',
    apply: 'build',
    closeBundle() {
      const destinationDir = path.resolve(webRoot, 'dist/.well-known')
      fs.mkdirSync(destinationDir, { recursive: true })
      fs.copyFileSync(source, path.join(destinationDir, 'apple-app-site-association'))
      fs.copyFileSync(headers, path.resolve(webRoot, 'dist/_headers'))
      const association = JSON.parse(fs.readFileSync(source, 'utf8')) as {
        applinks?: { details?: Array<{ components?: Array<Record<string, string>> }> }
      }
      const paths = association.applinks?.details?.[0]?.components?.map((component) => component['/']) ?? []
      for (const required of [
        '/dashboard',
        '/app/dashboard',
        '/exercises',
        '/app/exercises',
        '/sessions/*',
        '/planned-workouts/*',
      ]) {
        if (!paths.includes(required)) {
          throw new Error(`apple-app-site-association is missing ${required}`)
        }
      }
    },
  }
}

export default defineConfig({
  base: '/app/',
  define: { __APP_VERSION__: JSON.stringify(appVersion), __APP_BUILD__: JSON.stringify(appBuild()) },
  plugins: [chatEmbed(), convexQueryCache(), demoBackend(), react(), tailwindcss(), preserveAppleAppSiteAssociation()],
  server: {
    host: '0.0.0.0',
    fs: { allow: [repoRoot] },
    // The chat's API runs in its own Worker; in dev that is the chat's
    // dev server (cd ../chat && npm run dev).
    proxy: {
      '/app/api/chat': { target: process.env.CHAT_DEV_URL ?? 'http://localhost:5180', changeOrigin: true, rewrite: (url) => url.replace(/^\/app/, '') },
      '/app/api/exercise-icon': { target: process.env.CHAT_DEV_URL ?? 'http://localhost:5180', changeOrigin: true, rewrite: (url) => url.replace(/^\/app/, '') },
    },
  },
  // Chat modules resolve packages from chat/node_modules; keep one React.
  resolve: { dedupe: ['react', 'react-dom'] },
  build: {
    rolldownOptions: {
      output: {
        manualChunks(id) {
          if (!id.includes('node_modules')) return
          if (id.includes('/react/') || id.includes('/react-dom/') || id.includes('/scheduler/')) return 'vendor-react'
          if (id.includes('/convex/')) return 'vendor-convex'
          if (id.includes('/@codemirror/') || id.includes('/@lezer/')) return 'vendor-codemirror'
          if (id.includes('/shiki/') || id.includes('/@shikijs/')) return 'vendor-shiki'
          if (id.includes('/@tanstack/')) return 'vendor-charts'
        },
      },
    },
  },
})
