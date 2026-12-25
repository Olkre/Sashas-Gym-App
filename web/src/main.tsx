import { StrictMode, Suspense, lazy } from 'react'
import { createRoot } from 'react-dom/client'
import { ConvexAuthProvider } from '@convex-dev/auth/react'
import { ThemeProvider } from '@sgym/chat/theme'
import { configureChatHost } from '@sgym/chat/host'
import { RoundedDrawerProvider } from 'rounded-drawer'
import 'rounded-drawer/style.css'
import { initAnalytics } from './analytics'
import { SessionConvexClient } from './features/auth/SessionConvexClient'
import App from './App'
import { isDemo, isEmbeddedDemo } from './features/demo/demo'
import { hasStoredSession } from './lib/query-cache'
import { installRoutePrefetch } from './lib/route-prefetch'
import { appPathname, isEmbeddedChatPath } from './app-paths'
import { installLinkInterception, navigate } from './navigation'
import { AppearanceSync, themeStorageKey } from './app/appearance'
import { installNativeScrolling } from './app/native-scroll'
import '@fontsource-variable/inter'
import 'allo-font/allo-friendly.css'
import './styles.css'
import './tailwind.css'
import './icon-assets.css'
import './expo-home.css'
import './borderless.css'
import './leaderboard.css'
import { convexUrl } from './lib/convex-endpoints'
import './detail-pages.css'
import './session-editor.css'
import './app/training-app.css'
import './app/app-shell.css'
import './dashboard.css'
import './app/tab-page.css'
import './features/coach/shadcn-chat.css'
import './app/native-feel.css'

// Apply the saved appearance before React mounts so the dashboard never paints
// with the wrong palette for a frame. No saved choice follows the system.
const savedTheme = window.localStorage.getItem(themeStorageKey)
const initialTheme = savedTheme === 'dark' || savedTheme === 'light' ? savedTheme : window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'
document.documentElement.dataset.theme = initialTheme
document.documentElement.classList.add(initialTheme)
document.documentElement.style.colorScheme = initialTheme
if (isEmbeddedDemo) document.documentElement.classList.add('sgym-portable-fonts')

// Configure navigation and the legacy Worker API base for the embedded chat UI.
configureChatHost({ basePath: isEmbeddedChatPath(appPathname(window.location.pathname)) ? '/app/coach-embed' : '/app/chat', apiBase: '/app', navigate: (path, { replace }) => {
  void navigate(path, { replace })
} })

installLinkInterception()
installNativeScrolling()
initAnalytics()

const MissingConvexConfig = lazy(() => import('./features/auth/AuthScreen').then(module => ({ default: module.MissingConvexConfig })))
// Demo mode signs in as a sample account whose data lives only in this tab.
const demo = isDemo ? await import('./features/demo/DemoConvexClient') : null
const DemoSignInSheet = lazy(() => import('./features/demo/demo-sign-in').then(module => ({ default: module.DemoSignInSheet })))
const root = createRoot(document.getElementById('root')!)
const convexClient = convexUrl ? (demo ? new demo.DemoConvexClient(convexUrl) : new SessionConvexClient(convexUrl)) : null
if (convexClient) installRoutePrefetch(convexClient, () => !isDemo && hasStoredSession())

root.render(
  <StrictMode>
    {convexClient ? (
      <ConvexAuthProvider client={convexClient}>
        <ThemeProvider storageKey={themeStorageKey}>
          <RoundedDrawerProvider>
            <AppearanceSync />
            <App />
            {demo && <Suspense fallback={null}><DemoSignInSheet /></Suspense>}
          </RoundedDrawerProvider>
        </ThemeProvider>
      </ConvexAuthProvider>
    ) : (
      <Suspense fallback={null}>
        <MissingConvexConfig />
      </Suspense>
    )}
  </StrictMode>,
)
