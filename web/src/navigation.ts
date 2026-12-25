import { useSyncExternalStore } from 'react'
import { flushSync } from 'react-dom'
import { appHref, appPathname, isAppPath } from './app-paths'

const changeEvent = 'sgym:navigate'
const scrollPositions = new Map<string, number>()
let lastPathname = window.location.pathname
let lastWasPop = false
const primaryTabs = new Set(['/dashboard', '/coach', '/settings'])
function scrollKey(pathname: string) {
  const path = appPathname(pathname)
  return path === '/' ? '/dashboard' : path
}

const leaveGuards = new Set<() => Promise<void>>()

/** A workout flushes pending edits before in-app navigation can unmount its editor. */
export function registerNavigationGuard(guard: () => Promise<void>) {
  leaveGuards.add(guard)
  return () => { leaveGuards.delete(guard) }
}

async function canLeave() {
  try { for (const guard of leaveGuards) await guard(); return true }
  catch { return false }
}

type HistoryState = { sgymIndex?: number } | null

function currentIndex() {
  return (window.history.state as HistoryState)?.sgymIndex ?? 0
}

// React only re-renders on our own event, so a route change can run inside a view transition.
function subscribe(onChange: () => void) {
  window.addEventListener(changeEvent, onChange)
  return () => window.removeEventListener(changeEvent, onChange)
}

type TransitionKind = 'push' | 'pop' | 'fade'
type ViewTransitionDocument = Document & { startViewTransition?: (update: () => void) => { finished: Promise<void> } }

/** Tab roots switch at once on phones, as on iOS, and dissolve on desktop; everything else pushes and pops. */
function isTabRoot(pathname: string) {
  const path = appPathname(pathname)
  return path === '/' || primaryTabs.has(path) || path === '/chat' || path.startsWith('/chat/')
}

/** Settings sheets have their own URLs but rise over the page, so the page under them stays still. */
function isSettingsSheet(path: string) {
  return path.startsWith('/settings/') && path !== '/settings/preferences'
}
function isSettingsPage(path: string) {
  return path === '/settings' || path === '/settings/preferences'
}
const libraryPaths = new Set(['/sessions', '/planned-workouts'])

function transitionKind(from: string, to: string, back: boolean): TransitionKind | null {
  if (from === to) return null
  const [fromPath, toPath] = [appPathname(from), appPathname(to)]
  if (isSettingsSheet(toPath) && isSettingsPage(fromPath) || isSettingsSheet(fromPath) && isSettingsPage(toPath)) return null
  // History and Plans are two segments of one screen.
  if (libraryPaths.has(fromPath) && libraryPaths.has(toPath)) return null
  if (isTabRoot(from) && isTabRoot(to)) return window.matchMedia('(max-width: 767px)').matches ? null : 'fade'
  return back ? 'pop' : 'push'
}

/** Applies a route change, animated like UINavigationController where the browser can. */
function commitRoute(kind: TransitionKind | null, update: () => void) {
  const doc = document as ViewTransitionDocument
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches
  if (!kind || !doc.startViewTransition || reduced || document.visibilityState !== 'visible') {
    update()
    window.dispatchEvent(new Event(changeEvent))
    return
  }
  const root = document.documentElement
  root.dataset.navTransition = kind
  const transition = doc.startViewTransition(() => flushSync(() => {
    update()
    window.dispatchEvent(new Event(changeEvent))
  }))
  void transition.finished.finally(() => {
    if (root.dataset.navTransition === kind) delete root.dataset.navTransition
  })
}

export function usePathname() {
  return useSyncExternalStore(subscribe, () => appPathname(window.location.pathname))
}

/** True while the current screen was reached with Back, when iOS would show it as it was left. */
export function arrivedByPop() {
  return lastWasPop
}

/** True when the previous history entry belongs to this app, so Back can pop instead of push. */
export function canGoBack() {
  return currentIndex() > 0
}

export async function navigate(href: string, { replace = false, animate = true } = {}) {
  if (leaveGuards.size && !await canLeave()) return
  const url = new URL(appHref(href), window.location.href)
  if (url.origin !== window.location.origin) {
    window.location.assign(url.href)
    return
  }
  scrollPositions.set(scrollKey(window.location.pathname), window.scrollY)
  const index = replace ? currentIndex() : currentIndex() + 1
  commitRoute(animate ? transitionKind(window.location.pathname, url.pathname, false) : null, () => {
    window.history[replace ? 'replaceState' : 'pushState']({ sgymIndex: index }, '', url.pathname + url.search + url.hash)
    lastPathname = url.pathname
    lastWasPop = false
  })
  if (url.hash) {
    requestAnimationFrame(() => document.getElementById(decodeURIComponent(url.hash.slice(1)))?.scrollIntoView({ block: 'start' }))
  }
}

export async function goBack(fallback: string) {
  if (leaveGuards.size && !await canLeave()) return
  if (canGoBack()) window.history.back()
  else navigate(fallback, { replace: true })
}

/** Tab roots and Back/Forward restore their position, like independent Swift navigation stacks. */
export function scrollForRoute(pathname: string) {
  const key = scrollKey(pathname)
  return lastWasPop || primaryTabs.has(key) ? scrollPositions.get(key) ?? 0 : 0
}

function shouldIntercept(event: MouseEvent, anchor: HTMLAnchorElement) {
  if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return false
  if ((anchor.target && anchor.target !== '_self') || anchor.hasAttribute('download') || anchor.dataset.reload != null) return false
  const url = new URL(anchor.href, window.location.href)
  if (url.origin !== window.location.origin) return false
  if (!isAppPath(url.pathname)) return false
  // Auth entry points re-read the query string at startup, so they keep a full load.
  if (url.searchParams.has('signin')) return false
  // Same-page anchors keep native hash scrolling.
  if (url.pathname === window.location.pathname && url.search === window.location.search && url.hash) return false
  return true
}

let installed = false

export function installLinkInterception() {
  if (installed) return
  installed = true
  window.history.scrollRestoration = 'manual'
  if (window.history.state == null) window.history.replaceState({ sgymIndex: 0 }, '')
  let lastIndex = currentIndex()
  window.addEventListener(changeEvent, () => { lastIndex = currentIndex() })
  // The outgoing page's offset is read before React re-renders it.
  window.addEventListener('popstate', (event) => {
    scrollPositions.set(scrollKey(lastPathname), window.scrollY)
    const from = lastPathname
    const back = currentIndex() < lastIndex
    lastPathname = window.location.pathname
    lastWasPop = true
    // Safari's own swipe-back already animated the change; don't play a second one.
    const animated = (event as PopStateEvent & { hasUAVisualTransition?: boolean }).hasUAVisualTransition
    commitRoute(animated ? null : transitionKind(from, window.location.pathname, back), () => {})
  })
  document.addEventListener('click', (event) => {
    const anchor = (event.target as Element | null)?.closest?.('a[href]') as HTMLAnchorElement | null
    if (!anchor || !shouldIntercept(event, anchor)) return
    event.preventDefault()
    // The tapped row stays lit while the next page slides over it.
    anchor.dataset.opening = ''
    void navigate(anchor.href).finally(() => window.setTimeout(() => { delete anchor.dataset.opening }, 500))
  })
}
