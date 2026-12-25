import { lazy, Suspense, useEffect, useRef, useState } from 'react'
import { BarbellIcon } from './components/AssistantActivityIcons'
import { useConvexAuth, useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { consumePendingSignIn, identifyUser, resetAnalytics } from './analytics'
import { reportAppVersionIfDue } from './features/settings/app-version-report'
import { demoState, isDemo } from './features/demo/demo'
import { preloadableLazy } from './lib/preloadable-lazy'
import { clearQueryCache, hasCachedResults, setQueryCacheOwner } from './lib/query-cache'

const AppRoutes = preloadableLazy(() => import('./AppRoutes'), module => module.AppRoutes)
const DemoStatePanel = lazy(() => import('./features/demo/DemoStatePanel').then(module => ({ default: module.DemoStatePanel })))
const AuthScreen = preloadableLazy(() => import('./features/auth/AuthScreen'), module => module.AuthScreen)

/** Read once: whether this visit opened on a signed-in account's cached results. */
const cachedAtLaunch = !isDemo && hasCachedResults()
// The app's code starts downloading now, not after the first render.
void AppRoutes.preload()

const guestModeStorageKey = 'sgym-guest-mode'

function readGuestMode() {
  return !new URLSearchParams(window.location.search).has('signin') && window.localStorage.getItem(guestModeStorageKey) === '1'
}

function writeGuestMode(enabled: boolean) {
  if (enabled) window.localStorage.setItem(guestModeStorageKey, '1')
  else window.localStorage.removeItem(guestModeStorageKey)
}

function BootSplash() {
  return (
    <div className="flex min-h-dvh items-center justify-center bg-background">
      <div className="flex size-10 items-center justify-center rounded-lg bg-primary text-primary-foreground">
        <BarbellIcon size={20} />
      </div>
    </div>
  )
}

function App() {
  const { isLoading, isAuthenticated } = useConvexAuth()
  const me = useQuery(anyApi.users.me, isAuthenticated ? {} : 'skip') as { _id?: string } | null | undefined
  const reportAppVersion = useMutation(anyApi.appVersions.report)
  const [isGuest, setIsGuest] = useState(readGuestMode)
  const wasAuthenticated = useRef(false)

  useEffect(() => {
    const userId = isAuthenticated ? me?._id : undefined
    if (!userId) return
    const report = () => void reportAppVersionIfDue(userId, payload => reportAppVersion(payload))
    const onVisible = () => { if (document.visibilityState === 'visible') report() }
    report()
    document.addEventListener('visibilitychange', onVisible)
    return () => document.removeEventListener('visibilitychange', onVisible)
  }, [isAuthenticated, me?._id, reportAppVersion])

  useEffect(() => {
    if (isAuthenticated) {
      wasAuthenticated.current = true
      writeGuestMode(false)
      if (me?._id) {
        setQueryCacheOwner(me._id)
        identifyUser(me._id)
        consumePendingSignIn(me._id)
      }
      return
    }
    if (!isLoading && wasAuthenticated.current) {
      wasAuthenticated.current = false
      clearQueryCache()
      resetAnalytics()
    }
  }, [isAuthenticated, isLoading, me?._id])

  if (isAuthenticated && isGuest && !isDemo) setIsGuest(false)

  // Demo mode is signed in as a sample account whose data never leaves the tab.
  if (isDemo) return <><Suspense fallback={<BootSplash />}><AppRoutes /></Suspense>{demoState && <Suspense fallback={null}><DemoStatePanel /></Suspense>}</>

  // A returning account paints from its cached results while the server
  // confirms the session; a failed check falls through to sign-in below.
  if (isLoading) return cachedAtLaunch ? <Suspense fallback={<BootSplash />}><AppRoutes /></Suspense> : <BootSplash />

  if (isAuthenticated) {
    return <Suspense fallback={<BootSplash />}><AppRoutes /></Suspense>
  }

  if (isGuest) {
    return (
      <Suspense fallback={<BootSplash />}>
        <AppRoutes isGuest onExitGuest={() => {
          writeGuestMode(false)
          setIsGuest(false)
        }} />
      </Suspense>
    )
  }

  return (
    <Suspense fallback={<BootSplash />}>
      <AuthScreen
        onContinueAsGuest={() => {
          writeGuestMode(true)
          setIsGuest(true)
        }}
      />
    </Suspense>
  )
}

export default App
