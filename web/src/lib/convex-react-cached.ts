// Stands in for `convex/react` inside web/src (see vite.config.ts and
// tsconfig paths): the same API, except that `useQuery` and
// `usePaginatedQuery` answer from the local query cache while the live
// subscription loads, so screens don't flash empty or show loaders for data
// they've shown before.
import {
  usePaginatedQuery as convexUsePaginatedQuery,
  useQuery as convexUseQuery,
} from 'convex-react-original'
import type { FunctionReference } from 'convex/server'
import type { PaginatedQueryReference } from 'convex-react-original'
import { queryCacheKey, readCached, writeCached } from './query-cache'

export * from 'convex-react-original'

type AnyQuery = FunctionReference<'query'>

export const useQuery = ((query: AnyQuery, ...rest: unknown[]) => {
  const live = (convexUseQuery as (q: AnyQuery, ...a: unknown[]) => unknown)(query, ...rest)
  const args = rest[0]
  const key = args === 'skip' ? null : queryCacheKey(query, args)
  if (!key) return live
  if (live !== undefined) {
    writeCached(key, live)
    return live
  }
  return readCached(key)
}) as typeof convexUseQuery

const firstPages = new WeakMap<unknown[], unknown[]>()
function firstPage(results: unknown[], count: number) {
  if (results.length <= count) return results
  let page = firstPages.get(results)
  if (!page) firstPages.set(results, page = results.slice(0, count))
  return page
}

export const usePaginatedQuery = ((query: PaginatedQueryReference, args: Record<string, unknown> | 'skip', options: { initialNumItems: number }) => {
  const live = convexUsePaginatedQuery(query, args as never, options)
  const key = args === 'skip' ? null : queryCacheKey(query, { ...args, __firstPage: options.initialNumItems })
  if (!key) return live
  if (live.status !== 'LoadingFirstPage') {
    // Only the first page: that's what a fresh visit loads first.
    writeCached(key, firstPage(live.results, options.initialNumItems))
    return live
  }
  const cached = readCached(key) as unknown[] | undefined
  if (!cached) return live
  return { ...live, results: cached, status: 'LoadingMore', isLoading: true } as unknown as ReturnType<typeof convexUsePaginatedQuery>
}) as typeof convexUsePaginatedQuery
