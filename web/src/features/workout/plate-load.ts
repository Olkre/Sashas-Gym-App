import { displayWeight, poundsFromDisplay, type WeightUnit } from './weight-unit'

export const plateSizes = (unit: WeightUnit) => unit === 'lb' ? [45, 35, 25, 10, 5, 2.5, 1.25] : [25, 20, 15, 10, 5, 2.5, 1.25]
export const barSizes = (unit: WeightUnit) => unit === 'lb' ? [45, 35, 25, 15, 0] : [20, 15, 10, 7.5, 5, 0]
export const maxWeight = (unit: WeightUnit) => displayWeight(999, unit)
export const plateTotal = (bar: number, pairs: number[]) => bar + 2 * pairs.reduce((sum, pair) => sum + pair, 0)

/** iOS starts at the closest available plate load, preserving the selected bar. */
export function initialPlates(pounds: number, unit: WeightUnit, bar: number): number[] {
  const target = bar + Math.max(0, Math.round((displayWeight(pounds, unit) - bar) / 2.5) * 2.5)
  const pairs: number[] = []
  for (const size of plateSizes(unit)) {
    while (plateTotal(bar, pairs) + 2 * size <= target + 1e-6 && plateTotal(bar, pairs) + 2 * size <= maxWeight(unit) + 1e-6) pairs.push(size)
  }
  return pairs
}

export function preferredBar(unit: WeightUnit, exerciseId?: string, smith = false): number {
  try {
    const saved = exerciseId && localStorage.getItem(`FastGym.plateBar.exercisePounds.${exerciseId}`)
    if (saved != null && saved !== '' && Number.isFinite(Number(saved)) && Number(saved) >= 0) return displayWeight(Number(saved), unit)
  } catch { /* Storage may be unavailable. */ }
  return smith ? (unit === 'lb' ? 15 : 7.5) : (unit === 'lb' ? 45 : 20)
}
export function savePreferredBar(bar: number, unit: WeightUnit, exerciseId?: string) {
  if (!exerciseId) return
  try { localStorage.setItem(`FastGym.plateBar.exercisePounds.${exerciseId}`, String(poundsFromDisplay(bar, unit))) } catch { /* Keep the current edit usable. */ }
}
