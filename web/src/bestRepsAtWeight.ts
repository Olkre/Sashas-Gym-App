/**
 * Best reps at `targetWeight`: exact match, a floor from any heavier set
 * (more weight with more/equal reps still counts at a lighter load), and
 * linear interpolation between the nearest lighter and heavier milestones.
 * Mirrors `HistoricalSet.bestReps` on iOS.
 */
export function bestRepsAtWeight(
  repsByWeight: Map<number, number[]>,
  targetWeight: number,
): number | undefined {
  if (!(targetWeight > 0)) return undefined

  const bestByWeight = new Map<number, number>()
  for (const [weight, repsList] of repsByWeight) {
    if (!(weight > 0)) continue
    const best = Math.max(0, ...repsList.filter((reps) => reps > 0))
    if (best <= 0) continue
    let matched: number | undefined
    for (const key of bestByWeight.keys()) {
      if (Math.abs(key - weight) < 0.001) {
        matched = key
        break
      }
    }
    if (matched == null) bestByWeight.set(weight, best)
    else bestByWeight.set(matched, Math.max(bestByWeight.get(matched) ?? 0, best))
  }
  if (bestByWeight.size === 0) return undefined

  const candidates: number[] = []
  for (const [weight, reps] of bestByWeight) {
    if (Math.abs(weight - targetWeight) < 0.001) candidates.push(reps)
  }
  let heavierFloor: number | undefined
  for (const [weight, reps] of bestByWeight) {
    if (weight > targetWeight + 0.001) heavierFloor = Math.max(heavierFloor ?? 0, reps)
  }
  if (heavierFloor != null) candidates.push(heavierFloor)

  let lighter: number | undefined
  let heavier: number | undefined
  for (const weight of bestByWeight.keys()) {
    if (weight < targetWeight - 0.001) lighter = lighter == null ? weight : Math.max(lighter, weight)
    if (weight > targetWeight + 0.001) heavier = heavier == null ? weight : Math.min(heavier, weight)
  }
  if (lighter != null && heavier != null && heavier > lighter) {
    const lowerReps = bestByWeight.get(lighter)!
    const upperReps = bestByWeight.get(heavier)!
    const progress = (targetWeight - lighter) / (heavier - lighter)
    candidates.push(Math.max(1, Math.round(lowerReps + progress * (upperReps - lowerReps))))
  }
  return candidates.length ? Math.max(...candidates) : undefined
}
