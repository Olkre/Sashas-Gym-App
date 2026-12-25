import { apiHeaders, apiUrl } from "@/lib/host"

export type ExerciseHit = { name: string; exerciseType: string | null }

/** Exercise library search for the plan editor. Empty on any failure. */
export async function searchExercises(
  query: string,
  signal: AbortSignal
): Promise<ExerciseHit[]> {
  const response = await fetch(
    apiUrl(`/api/chat/exercises?q=${encodeURIComponent(query)}`),
    { headers: apiHeaders(), signal }
  )
  if (!response.ok) return []
  const body = (await response.json().catch(() => null)) as unknown
  return Array.isArray(body)
    ? body.filter(
        (hit): hit is ExerciseHit =>
          !!hit && typeof hit === "object" && typeof hit.name === "string"
      )
    : []
}
