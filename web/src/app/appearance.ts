import { useEffect, useLayoutEffect, useSyncExternalStore } from 'react'
import { applyActivityColor, useActivityColor } from './activity-color'
import { useDeviceSetting } from './device-settings'
import { useTheme } from '@sgym/chat/theme'

/** Shared with the chat's ThemeProvider (see main.tsx). */
export const themeStorageKey = 'sgym-theme-v2'

const darkQuery = '(prefers-color-scheme: dark)'
function subscribeSystem(change: () => void) {
  const media = window.matchMedia(darkQuery)
  media.addEventListener('change', change)
  return () => media.removeEventListener('change', change)
}

/** Resolved appearance. The chat's ThemeProvider owns the choice and the
 * `.dark` class; older web styles key off `data-theme`, so mirror it. */
export function useAppearance() {
  const { theme, setTheme } = useTheme()
  const systemDark = useSyncExternalStore(subscribeSystem, () => window.matchMedia(darkQuery).matches)
  const dark = theme === 'dark' || (theme === 'system' && systemDark)
  return [dark, (next: boolean) => setTheme(next ? 'dark' : 'light')] as const
}

export function AppearanceSync() {
  const [dark] = useAppearance()
  const activityColor = useActivityColor()
  const ai = useDeviceSetting('ai')
  useLayoutEffect(applyActivityColor, [activityColor])
  useLayoutEffect(() => { document.documentElement.dataset.ai = ai ? 'on' : 'off' }, [ai])
  useEffect(() => {
    const root = document.documentElement
    root.dataset.theme = dark ? 'dark' : 'light'
    root.style.colorScheme = dark ? 'dark' : 'light'
    document.querySelectorAll('meta[name="theme-color"]').forEach(meta => meta.setAttribute('content', dark ? '#0e0e10' : '#ededeb'))
  }, [dark])
  return null
}
