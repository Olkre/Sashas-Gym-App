import { lazy, type ComponentType } from 'react'

type Loader<T> = () => Promise<T>

/**
 * `React.lazy` that can be fetched ahead of time. Once its code is in, the
 * component renders straight away: the loader hands React an already-settled
 * thenable, so there is no Suspense fallback for a frame.
 */
export function preloadableLazy<Module, Props>(load: Loader<Module>, pick: (module: Module) => ComponentType<Props>) {
  let loaded: Module | undefined
  let pending: Promise<Module> | undefined
  const preload = () => {
    pending ??= load().then(module => (loaded = module), error => {
      pending = undefined
      throw error
    })
    return pending
  }
  const Component = lazy(() => {
    if (loaded) {
      const module = loaded
      return { then: (resolve: (value: { default: ComponentType<Props> }) => void) => resolve({ default: pick(module) }) } as Promise<{ default: ComponentType<Props> }>
    }
    return preload().then(module => ({ default: pick(module) }))
  })
  return Object.assign(Component, { preload })
}

/** Fetches screens' code once the browser is idle, a few at a time. */
export function preloadWhenIdle(preloads: (() => Promise<unknown>)[]) {
  if ((navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData) return
  const queue = [...preloads]
  const idle = (callback: () => void) => 'requestIdleCallback' in window
    ? window.requestIdleCallback(callback, { timeout: 2500 })
    : setTimeout(callback, 400)
  const next = () => {
    const batch = queue.splice(0, 3)
    if (batch.length === 0) return
    void Promise.allSettled(batch.map(preload => preload())).then(() => idle(next))
  }
  idle(next)
}
