import { apiUrl } from "@/lib/host"

export function generatedExerciseIconUrl(icon?: string | null): string | null {
  if (!icon?.startsWith("generated:")) return null
  return apiUrl(`/api/exercise-icon?id=${encodeURIComponent(icon.slice("generated:".length))}`)
}
