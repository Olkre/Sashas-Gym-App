import { convexSiteUrl } from './lib/convex-endpoints'

/** Generated identifiers persist a job reference; the server resolves its storage ID. */
export function generatedExerciseIconUrl(icon?: string | null): string | null {
  if (!icon?.startsWith('generated:')) return null
  return convexSiteUrl ? `${convexSiteUrl}/exercise-icon?id=${encodeURIComponent(icon.slice('generated:'.length))}` : null
}
