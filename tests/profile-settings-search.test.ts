import { describe, expect, it } from 'vitest'
import {
  boundedEditDistance,
  rankProfileSettings,
  tokenMatchScore,
  type ProfileSettingCandidate,
} from '../web/src/features/settings/ProfileSettingsSearch'

const index: ProfileSettingCandidate[] = [
  { id: 'private-profile', title: 'Private profile', summary: 'Hide workouts from community activity and rankings', section: 'Profile', keywords: 'privacy hide public visibility' },
  { id: 'body-weight', title: 'Body weight', summary: 'Log measurements and see your trend', section: 'Training & Records', keywords: 'bodyweight weight weigh in weigh-in weighin scale body mass bmi trend history log measurements profile' },
  { id: 'community', title: 'Community', summary: 'Athletes, rankings, and activity', section: 'Training & Records', keywords: 'friends followers following leaderboard' },
  { id: 'language', title: 'Language', section: 'Preferences', keywords: 'localization English Ukrainian system' },
  { id: 'weight-unit', title: 'Weight unit', summary: 'Default units for loads and calculations', section: 'Preferences', keywords: 'bodyweight body weight weight bmi kg kgs kilograms lb lbs pounds units metric imperial' },
  { id: 'height-unit', title: 'Height unit', summary: 'Display height in inches or centimeters', section: 'Preferences', keywords: 'height unit units inches in cm centimeters feet ft imperial metric bmi body weight stature tall' },
  { id: 'training-setup', title: 'Training setup', summary: 'Goals, experience, and equipment', section: 'Training', keywords: 'onboarding equipment schedule training preferences height weight bodyweight bmi' },
  { id: 'rest-timer', title: 'Rest timer', section: 'Notifications', keywords: 'break pause timer alert notifications sound' },
  { id: 'export-data', title: 'Export data', summary: 'Download every workout as CSV and JSON', section: 'Your data', keywords: 'download backup csv json share history' },
  { id: 'import-data', title: 'Import data', summary: 'Review and import an SGym CSV or JSON export', section: 'Your data', keywords: 'upload migrate transfer restore notes' },
  { id: 'recordings', title: 'Recordings', keywords: 'saved clips form videos history' },
  { id: 'activity-color', title: 'Activity color', section: 'Appearance', keywords: 'accent tint theme chart body map custom hex' },
  { id: 'sign-out', title: 'Sign out', section: 'Account', keywords: 'log out logout switch account' },
  { id: 'delete-account', title: 'Delete account', section: 'Danger zone', keywords: 'erase remove permanently close account gdpr' },
]

const ids = (query: string) => rankProfileSettings(index, query).map((row) => row.id)

describe('bounded Damerau-Levenshtein distance', () => {
  it('counts inserts, deletes, substitutions and neighbour swaps as one edit', () => {
    expect(boundedEditDistance('weight', 'weight', 2)).toBe(0)
    expect(boundedEditDistance('weight', 'wieght', 2)).toBe(1)
    expect(boundedEditDistance('body', 'bosy', 2)).toBe(1)
    expect(boundedEditDistance('language', 'langage', 2)).toBe(1)
    expect(boundedEditDistance('export', 'exports', 2)).toBe(1)
  })

  it('stops at the limit', () => {
    expect(boundedEditDistance('weight', 'height', 0)).toBeGreaterThan(0)
    expect(boundedEditDistance('abcdef', 'uvwxyz', 2)).toBe(3)
    expect(boundedEditDistance('ab', 'abcdef', 2)).toBe(3)
  })
})

describe('token match classes', () => {
  it('orders exact above prefix above substring above fuzzy above subsequence', () => {
    const exact = tokenMatchScore('weight', 'weight')
    const prefix = tokenMatchScore('weig', 'weight')
    const substring = tokenMatchScore('eigh', 'weight')
    const fuzzy = tokenMatchScore('wieght', 'weight')
    const subsequence = tokenMatchScore('wgt', 'weight')
    expect(exact).toBeGreaterThan(prefix)
    expect(prefix).toBeGreaterThan(substring)
    expect(substring).toBeGreaterThan(fuzzy)
    expect(fuzzy).toBeGreaterThan(subsequence)
    expect(subsequence).toBeGreaterThan(0)
  })

  it('allows one edit up to four letters and two beyond', () => {
    expect(tokenMatchScore('bosy', 'body')).toBeGreaterThan(0)
    expect(tokenMatchScore('bsxy', 'body')).toBe(0)
    expect(tokenMatchScore('lnaguage', 'language')).toBeGreaterThan(0)
    expect(tokenMatchScore('lnauage', 'language')).toBeGreaterThan(0)
    expect(tokenMatchScore('lnuage', 'language')).toBeGreaterThan(0)
    expect(tokenMatchScore('kg', 'kb')).toBe(0)
  })
})

describe('profile settings search', () => {
  it('finds body weight from typos and run-together spellings', () => {
    for (const query of ['body weight', 'Bosy weight', 'bodywieght', 'bodyweight', 'BODY  WEIGHT']) {
      expect(ids(query)[0], query).toBe('body-weight')
    }
    expect(ids('wieght').slice(0, 3)).toContain('body-weight')
    expect(ids('weigh in')).toContain('body-weight')
    expect(ids('weigh-in')).toContain('body-weight')
    expect(ids('bmi')).toEqual(expect.arrayContaining(['body-weight', 'weight-unit', 'height-unit']))
  })

  it('surfaces units and profile-related rows for body weight', () => {
    const results = ids('body weight')
    expect(results).toEqual(expect.arrayContaining(['body-weight', 'weight-unit', 'height-unit', 'training-setup']))
    expect(ids('bosy weight')).toEqual(expect.arrayContaining(['body-weight', 'weight-unit']))
    expect(ids('profile')).toContain('body-weight')
  })

  it('tolerates typos in other settings', () => {
    expect(ids('lanugage')[0]).toBe('language')
    expect(ids('langauge')[0]).toBe('language')
    expect(ids('exprot')[0]).toBe('export-data')
    expect(ids('notifcations')[0]).toBe('rest-timer')
    expect(ids('recrodings')[0]).toBe('recordings')
    expect(ids('privcy')[0]).toBe('private-profile')
    expect(ids('delte account')[0]).toBe('delete-account')
    expect(ids('sing out')[0]).toBe('sign-out')
    expect(ids('activty colour')[0]).toBe('activity-color')
  })

  it('ranks exact above prefix above substring above fuzzy, and title above keywords', () => {
    const rows: ProfileSettingCandidate[] = [
      { id: 'fuzzy', title: 'Wieght', keywords: '' },
      { id: 'substring', title: 'Overweights', keywords: '' },
      { id: 'prefix', title: 'Weightlifting', keywords: '' },
      { id: 'keyword', title: 'Scale', keywords: 'weight' },
      { id: 'exact', title: 'Weight', keywords: '' },
    ]
    expect(rankProfileSettings(rows, 'weight').map((row) => row.id)).toEqual([
      'exact',
      'prefix',
      'keyword',
      'substring',
      'fuzzy',
    ])
  })

  it('normalizes case and diacritics', () => {
    const rows: ProfileSettingCandidate[] = [{ id: 'cafe', title: 'Café', keywords: '' }]
    expect(rankProfileSettings(rows, 'CAFE').map((row) => row.id)).toEqual(['cafe'])
    expect(rankProfileSettings([{ id: 'plain', title: 'Cafe', keywords: '' }], 'café').map((row) => row.id)).toEqual(['plain'])
  })

  it('keeps ignoring filler words and unrelated queries', () => {
    expect(ids('change my weight units')[0]).toBe('weight-unit')
    expect(ids('KG')[0]).toBe('weight-unit')
    expect(ids('csv export')[0]).toBe('export-data')
    expect(ids('unfindable test string')).toEqual([])
    expect(ids('   ')).toEqual([])
    expect(ids('please')).toEqual([])
  })

  it('ranks the whole index quickly for every keystroke', () => {
    const big = Array.from({ length: 20 }, (_, copy) => index.map((row) => ({ ...row, id: `${row.id}-${copy}` }))).flat()
    const started = performance.now()
    for (const query of ['b', 'bo', 'bos', 'bosy', 'bosy w', 'bosy wi', 'bosy wie', 'bosy wieght']) rankProfileSettings(big, query)
    expect(performance.now() - started).toBeLessThan(500)
  })
})
