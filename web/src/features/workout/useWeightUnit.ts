import { useSyncExternalStore } from 'react'
import type { WeightUnit } from './weight-unit'

function subscribe(callback: () => void) {
  window.addEventListener('storage', callback)
  window.addEventListener('FastGym.weightUnitChanged', callback)
  return () => {
    window.removeEventListener('storage', callback)
    window.removeEventListener('FastGym.weightUnitChanged', callback)
  }
}
function current(): WeightUnit {
  try { return localStorage.getItem('FastGym.weightUnit') === 'kg' ? 'kg' : 'lb' } catch { return 'lb' }
}
export function useWeightUnit(): WeightUnit {
  return useSyncExternalStore(subscribe, current, () => 'lb')
}
