import { useSyncExternalStore } from 'react'

/** On/off settings kept on this browser. iOS keeps the same two on the device, with the same defaults. */
const settings = {
  ai: { key: 'sgym-ai-features', initial: true },
  recentSearches: { key: 'sgym-recent-searches', initial: false },
} as const
type DeviceSetting = keyof typeof settings
const CHANGED = 'sgym:device-settings'

export function readDeviceSetting(name: DeviceSetting): boolean {
  const { key, initial } = settings[name]
  try {
    const saved = localStorage.getItem(key)
    return saved === null ? initial : saved === 'on'
  } catch { return initial }
}

export function writeDeviceSetting(name: DeviceSetting, on: boolean) {
  try { localStorage.setItem(settings[name].key, on ? 'on' : 'off') } catch { /* Storage may be unavailable. */ }
  window.dispatchEvent(new Event(CHANGED))
}

function subscribe(change: () => void) {
  window.addEventListener(CHANGED, change)
  window.addEventListener('storage', change)
  return () => {
    window.removeEventListener(CHANGED, change)
    window.removeEventListener('storage', change)
  }
}

export function useDeviceSetting(name: DeviceSetting) {
  return useSyncExternalStore(subscribe, () => readDeviceSetting(name))
}
