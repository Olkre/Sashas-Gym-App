import { ConvexReactClient } from 'convex/react'
import { PROACTIVE_REFRESH_WINDOW_MS, sessionTokenFetcher } from './session-policy'

/** The WebSocket's auth fetcher owns renewal, including retry and token handoff. */
export class SessionConvexClient extends ConvexReactClient {
  private renewal?: AbortController

  constructor(url: string) {
    super(url, {
      authRefreshTokenLeewaySeconds: PROACTIVE_REFRESH_WINDOW_MS / 1000,
      initialAuthTokenReuse: true,
    })
  }

  override setAuth(...[fetchToken, onChange, onRefreshChange]: Parameters<ConvexReactClient['setAuth']>) {
    this.renewal?.abort()
    const renewal = new AbortController()
    this.renewal = renewal
    super.setAuth(sessionTokenFetcher(fetchToken, renewal.signal), onChange, onRefreshChange)
  }

  override clearAuth() {
    this.renewal?.abort()
    this.renewal = undefined
    super.clearAuth()
  }
}
