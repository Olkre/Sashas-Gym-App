import { describe, expect, it } from 'vitest'
import { activityLevelColor, activityPalette, normalizeHex } from '../web/src/app/activity-color'
import { withSearch } from '../web/src/components/search-history'
import { isCoachQuestion } from '../web/src/features/coach/coach-question'

describe('activity color', () => {
  it('accepts only six-digit hex colors', () => {
    expect(normalizeHex(' #2563eb ')).toBe('2563EB')
    expect(normalizeHex('#25e')).toBeNull()
    expect(normalizeHex('red')).toBeNull()
  })

  it('runs from a tint of the picked color to a deep shade', () => {
    expect(activityPalette('2563EB')[3]).toEqual([37, 99, 235])
    expect(activityLevelColor('2563EB', 0.6)).toBe('rgb(37, 99, 235)')
    expect(activityLevelColor('30A32E', 0)).toBe('rgb(255, 250, 112)')
    expect(activityLevelColor('30A32E', 5)).toBe(activityLevelColor('30A32E', 1))
  })
})

describe('search', () => {
  it('keeps the newest searches once each', () => {
    expect(withSearch(['Bench', 'squat'], ' SQUAT ')).toEqual(['SQUAT', 'Bench'])
    expect(withSearch(['a'], '  ')).toEqual(['a'])
    expect(withSearch(Array.from({ length: 10 }, (_, i) => `q${i}`), 'new')).toHaveLength(10)
  })

  it('tells a question from an exercise name, as on iOS', () => {
    expect(isCoachQuestion('what should I do next')).toBe(true)
    expect(isCoachQuestion('chest?')).toBe(true)
    expect(isCoachQuestion('incline dumbbell press')).toBe(false)
    expect(isCoachQuestion('')).toBe(false)
  })
})
