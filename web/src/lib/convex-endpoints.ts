export const convexUrl = import.meta.env.VITE_CONVEX_URL?.trim().replace(/\/+$/, '')

export const convexSiteUrl = import.meta.env.VITE_CONVEX_SITE_URL?.trim().replace(/\/+$/, '')
  || convexUrl?.replace(/\.convex\.cloud$/, '.convex.site')
