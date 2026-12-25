import { APP_BASE, isAppPath } from './src/app-paths'
import { handlePiRequest } from './pi-agent'
import { verifiedUserId } from './chat-auth'
import coachWorker from './chat/worker'
import type { WebWorkerEnv } from './worker-env'
export { SGymPiAgent } from './pi-agent'

const legacyAppRoute = /^\/(?:dashboard|chat|coach|session|labs\/agents|profile|settings|feed|leaderboard|users|exercises|sessions|planned-workouts)(?:\/|$)/
const assetDirectory = /^\/(?:assets|icons|exercise-icons|category-icons|muscle-icons|\.well-known)(?:\/|$)/

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url)
    if (url.pathname.startsWith('/api/agent-lab/pi/')) return handlePiRequest(request, env)
    if (url.pathname === '/.well-known/apple-app-site-association') {
      return env.ASSETS.fetch(request)
    }
    // Legacy Coach endpoints remain behind the owner gate in this Worker.
    if (url.pathname === `${APP_BASE}/api/chat` || url.pathname === `${APP_BASE}/api/chat/warm` || url.pathname === `${APP_BASE}/api/chat/exercises` || url.pathname === `${APP_BASE}/api/exercise-icon`) {
      // Replies use the owner's data and credits; icons are public.
      if (url.pathname !== `${APP_BASE}/api/exercise-icon` && (!env.CONVEX_SITE_URL || !env.CHAT_OWNER_USER_ID || await verifiedUserId(request, env.CONVEX_SITE_URL) !== env.CHAT_OWNER_USER_ID)) {
        return Response.json({ error: 'The coach chat is private for now.' }, { status: 403 })
      }
      const mcpUrl = env.SGYM_MCP_URL?.trim() || (env.CONVEX_SITE_URL && `${env.CONVEX_SITE_URL.replace(/\/$/, '')}/mcp`)
      if (!mcpUrl) return Response.json({ error: 'Coach backend is not configured.' }, { status: 503 })
      const chatUrl = new URL(url)
      chatUrl.pathname = url.pathname.slice(APP_BASE.length)
      return coachWorker.fetch(new Request(chatUrl, request), { ...env, SGYM_MCP_URL: mcpUrl }, ctx)
    }
    if (isAppPath(url.pathname)) {
      const assetUrl = new URL(url)
      assetUrl.pathname = url.pathname.slice(APP_BASE.length) || '/'
      const response = await env.ASSETS.fetch(new Request(assetUrl, request))
      if (response.status !== 404 || !['GET', 'HEAD'].includes(request.method)) return response
      // Client routes receive the shell; missing static files retain their 404.
      if (assetDirectory.test(assetUrl.pathname) || /\.[^/]+$/.test(assetUrl.pathname)) return response
      assetUrl.pathname = '/index.html'
      return env.ASSETS.fetch(new Request(assetUrl, request))
    }
    if (legacyAppRoute.test(url.pathname) || (url.pathname === '/' && url.searchParams.has('signin'))) {
      url.pathname = `${APP_BASE}${url.pathname}`
      return Response.redirect(url.href, 308)
    }
    const response = await env.LANDING.fetch(request)
    if (!response.headers.get('content-type')?.includes('text/html')) return response
    // Update the deployed landing's existing web-app button without rebuilding it.
    return new HTMLRewriter().on('a[href]', {
      element(element) {
        const href = element.getAttribute('href')
        if (href === 'https://sgym-web.oleksandr-kre.workers.dev' || href === 'https://sgym-web.oleksandr-kre.workers.dev/') {
          element.setAttribute('href', `${APP_BASE}/`)
        }
      },
    }).transform(response)
  },
} satisfies ExportedHandler<WebWorkerEnv>
