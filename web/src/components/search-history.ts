import { useCallback, useState } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { useDeviceSetting } from '../app/device-settings'

const LIMIT = 10
type Scope = 'exercises' | 'settings'

function read(key: string): string[] {
  try {
    const saved: unknown = JSON.parse(localStorage.getItem(key) ?? '[]')
    return Array.isArray(saved) ? saved.filter((item): item is string => typeof item === 'string') : []
  } catch { return [] }
}

/** Newest first, without repeats that differ only in case. */
export function withSearch(list: readonly string[], raw: string): string[] {
  const query = raw.trim().replace(/\s+/g, ' ')
  if (!query) return [...list]
  return [query, ...list.filter(item => item.toLowerCase() !== query.toLowerCase())].slice(0, LIMIT)
}

/** Recent searches for one search field, per account on this browser. Empty while the setting is off. */
export function useSearchHistory(scope: Scope) {
  const enabled = useDeviceSetting('recentSearches')
  const me = useQuery(anyApi.users.me, {}) as { _id?: string } | null | undefined
  const key = `sgym-search-history.${scope}.${me?._id ?? 'local'}`
  const [, refresh] = useState(0)
  const save = useCallback((list: string[]) => {
    try { localStorage.setItem(key, JSON.stringify(list)) } catch { /* Storage may be unavailable. */ }
    refresh(count => count + 1)
  }, [key])
  return {
    queries: enabled ? read(key) : [],
    record: useCallback((query: string) => { if (enabled) save(withSearch(read(key), query)) }, [enabled, key, save]),
    clear: useCallback(() => save([]), [save]),
  }
}
