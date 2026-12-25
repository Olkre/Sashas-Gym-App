const lifts = new Map([
  ['squat', 'squat'], ['back squat', 'squat'],
  ['bench press', 'bench-press'], ['flat bench press', 'bench-press'],
  ['deadlift', 'deadlift'], ['conventional deadlift', 'deadlift'],
  ['front squat', 'front-squat'], ['sumo deadlift', 'sumo-deadlift'],
  ['power clean', 'power-clean'], ['incline bench press', 'incline-bench-press'],
  ['overhead press', 'overhead-press'], ['standing overhead press', 'overhead-press'], ['military press', 'overhead-press'],
  ['push press', 'push-press'], ['snatch press', 'snatch-press'], ['pendlay row', 'pendlay-row'],
])

const bodyweightLifts = new Map([
  ['pull up', 'pull-up'], ['pull ups', 'pull-up'], ['pullup', 'pull-up'], ['pullups', 'pull-up'],
  ['weighted pull up', 'pull-up'], ['weighted pull ups', 'pull-up'],
  ['chin up', 'chin-up'], ['chin ups', 'chin-up'], ['chinup', 'chin-up'], ['chinups', 'chin-up'],
  ['weighted chin up', 'chin-up'], ['weighted chin ups', 'chin-up'],
  ['dip', 'dip'], ['dips', 'dip'], ['weighted dip', 'dip'], ['weighted dips', 'dip'], ['parallel bar dips', 'dip'],
])

export function percentileLift(name: string, equipment: string) {
  const normalized = name.trim().toLowerCase().replace(/\s+/g, ' ')
  if (equipment === 'calisthenics' || equipment === 'general') {
    const lift = bodyweightLifts.get(normalized.replace(/-/g, ' '))
    if (lift) return lift
  }
  if (equipment === 'barbell' || equipment === 'general') return lifts.get(normalized.replace(/^barbell /, ''))
  return undefined
}
