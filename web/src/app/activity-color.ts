import { useSyncExternalStore } from 'react'

/** The app's accent and body-map color, saved on this browser. Mirrors iOS `WeeklyProgress`. */
const KEY = 'sgym-activity-color'
const CHANGED = 'sgym:activity-color'
export const DEFAULT_ACTIVITY_COLOR = '30A32E'
export const ACTIVITY_COLORS = [['Default', '30A32E'], ['Blue', '2563EB'], ['Green', '16A34A'], ['Pink', 'DB2777'], ['Barbie', 'FF2D9B'], ['Purple', '9333EA']] as const

type Rgb = readonly [number, number, number]

/** Six uppercase hex digits, or null when the text is not a color. */
export function normalizeHex(value: string): string | null {
  const hex = value.replace(/[#\s]/g, '').toUpperCase()
  return /^[0-9A-F]{6}$/.test(hex) ? hex : null
}

const rgb = (hex: string): Rgb => [0, 2, 4].map(at => parseInt(hex.slice(at, at + 2), 16)) as unknown as Rgb
const css = (color: Rgb) => `rgb(${color.map(Math.round).join(', ')})`
const lighten = (color: Rgb, white: number) => color.map(value => value + (255 - value) * white) as unknown as Rgb
const darken = (color: Rgb, scale: number) => color.map(value => value * scale) as unknown as Rgb

/** Few sets to many. Default runs yellow to green; a picked color runs from a tint of itself to a deep shade. */
export function activityPalette(hex: string): Rgb[] {
  const color = rgb(hex)
  if (hex === DEFAULT_ACTIVITY_COLOR) return [[255, 250, 112], [255, 217, 28], [199, 227, 0], [125, 214, 64], color, [44, 219, 41]]
  return [lighten(color, 0.85), lighten(color, 0.65), lighten(color, 0.4), color, darken(color, 0.85), darken(color, 0.7)]
}

export function activityLevelColor(hex: string, level: number): string {
  const palette = activityPalette(hex)
  const position = Math.max(0, Math.min(1, level)) * (palette.length - 1)
  const index = Math.min(Math.floor(position), palette.length - 2)
  return css(palette[index].map((value, channel) => value + (palette[index + 1][channel] - value) * (position - index)) as unknown as Rgb)
}

export function readActivityColor(): string {
  try { return normalizeHex(localStorage.getItem(KEY) ?? '') ?? DEFAULT_ACTIVITY_COLOR } catch { return DEFAULT_ACTIVITY_COLOR }
}

/** Default keeps the original orange accent, so it sets nothing. */
export function applyActivityColor() {
  const root = document.documentElement
  const hex = readActivityColor()
  if (hex === DEFAULT_ACTIVITY_COLOR) { delete root.dataset.activity; return }
  root.dataset.activity = 'custom'
  root.style.setProperty('--activity-color', `#${hex}`)
}

export function writeActivityColor(value: string) {
  const hex = normalizeHex(value)
  if (!hex) return
  try { localStorage.setItem(KEY, hex) } catch { /* Storage may be unavailable. */ }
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

export function useActivityColor() {
  return useSyncExternalStore(subscribe, readActivityColor)
}
