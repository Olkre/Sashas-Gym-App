import { describe, expect, it } from 'vitest'
import { rankProfileSettings } from '../web/src/features/settings/ProfileSettingsSearch'
import {
  WEB_SETTING_ROWS,
  registrySynonyms,
  settingsIntent,
  webCoachPlaces,
  webSettingCandidates,
} from '../web/src/features/settings/SettingsRegistry'
import { settingsPlaces } from '../convex/coachAppSettings'

const candidates = webSettingCandidates('in')
const search = (query: string) => rankProfileSettings(candidates, query, registrySynonyms).map((row) => row.id)

describe('web settings search with the shared registry', () => {
  it('reads synonym groups from the iOS registry', () => {
    expect(registrySynonyms('alerts')).toContain('notifications')
    expect(registrySynonyms('kilos')).toContain('kg')
  })

  it('finds rows through synonyms and option words', () => {
    expect(search('kilos')[0]).toBe('weightUnit')
    expect(search('avatar')[0]).toBe('profilePhoto')
    expect(search('backup')[0]).toBe('exportData')
    expect(search('log out')[0]).toBe('signIn')
    expect(search('dark mode')[0]).toBe('darkAppearance')
  })

  it('gives every row a unique id the Coach gateway accepts', () => {
    const ids = WEB_SETTING_ROWS.map((row) => row.id)
    expect(new Set(ids).size).toBe(ids.length)
    const places = webCoachPlaces()
    expect(settingsPlaces(places).map((place) => place.id)).toEqual(ids)
    expect(places.find((place) => place.id === 'weightUnit')?.location).toBe('Profile › Settings › Preferences › Weight unit')
  })
})

describe('plain settings requests answered on the page', () => {
  it('proposes unambiguous changes', () => {
    expect(settingsIntent('switch to kilos')).toEqual({ setting: 'weightUnit', value: 'kg' })
    expect(settingsIntent('kg')).toEqual({ setting: 'weightUnit', value: 'kg' })
    expect(settingsIntent('height in centimeters')).toEqual({ setting: 'heightUnit', value: 'cm' })
    expect(settingsIntent('female body map')).toEqual({ setting: 'bodyMapAnatomy', value: 'female' })
    expect(settingsIntent('make my profile private')).toEqual({ setting: 'privateProfile', value: 'on' })
    expect(settingsIntent('turn off dark mode')).toEqual({ setting: 'darkAppearance', value: 'off' })
    expect(settingsIntent('dark mode')).toEqual({ setting: 'darkAppearance', value: 'on' })
  })

  it('leaves questions and unclear requests to Coach', () => {
    expect(settingsIntent('how do I export my workouts?')).toBeNull()
    expect(settingsIntent('hide my workouts')).toBeNull()
    expect(settingsIntent('what is my weight in kg')).toBeNull()
    expect(settingsIntent('')).toBeNull()
  })
})
