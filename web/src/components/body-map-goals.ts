export type WeeklyGoalTarget = { id?: string; name: string; currentSets: number; targetSets: number }

export type RegionUsage = { sets: number; activationWeightedSets: number }

// Mirrors iOS `WeeklyProgress.categoryByRegion`.
const CATEGORY_BY_REGION: Record<number, string> = {
  1: 'chest', 2: 'chest', 3: 'triceps', 4: 'shoulders', 5: 'shoulders', 6: 'biceps',
  7: 'back', 8: 'shoulders', 9: 'forearms', 10: 'core', 11: 'core', 12: 'upper legs',
  13: 'upper legs', 14: 'upper legs', 15: 'back', 16: 'calves', 17: 'back',
}

const normalize = (value: string) => value.trim().toLowerCase().replace(/[_-]/g, ' ').split(/\s+/).filter(Boolean).join(' ')

/** iOS `WeeklyProgress.goalFillScore`: secondary work (average activation under 60%) is scaled again. */
export function goalFillScore(sets: number, activity: number) {
  const weighted = Math.max(0, activity)
  if (sets <= 0) return weighted
  const averageActivation = weighted / sets
  return averageActivation >= 0.6 ? weighted : weighted * averageActivation
}

/**
 * 0...1 fill for one region against its weekly category goal, or null to leave it unpainted.
 * Each region is measured against the whole category goal and never above the category's own
 * tile progress, so a muscle can't look fuller than its "5/12" card. A category with no
 * focused sets stays unpainted.
 */
export function weeklyGoalLevel(regionId: number, usage: RegionUsage, targets: WeeklyGoalTarget[]) {
  const category = CATEGORY_BY_REGION[regionId]
  const target = category && targets.find((item) => item.id !== 'all' && normalize(item.name) === category)
  if (!target || target.targetSets <= 0 || target.currentSets <= 0) return null
  const fill = goalFillScore(usage.sets, usage.activationWeightedSets) / target.targetSets
  return Math.min(1, Math.max(0, Math.min(fill, target.currentSets / target.targetSets)))
}
