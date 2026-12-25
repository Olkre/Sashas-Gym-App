import registryJson from '../../../../ios/FastGym/SettingsRegistry.json'
import {
  MATCH_FUZZY,
  MATCH_PLURAL,
  boundedEditDistance,
  searchWords,
  tokenMatchScore,
  type ProfileSettingCandidate,
} from './ProfileSettingsSearch'
import type { WebSettingChange, WebSettingKey } from './SettingControlCard'

/**
 * The shared settings registry (ios/FastGym/SettingsRegistry.json): every Profile & Settings row as data,
 * with the words people use for it and the values it takes. iOS bundles the same file; web reads it here so
 * search synonyms, keywords and Coach's view of the settings stay in one place.
 */
type RegistryKind = 'page' | 'toggle' | 'choice' | 'form' | 'text' | 'image' | 'action'
type RegistryOption = { value: string; synonyms?: string[] }
type RegistryEntry = {
  id: string
  title: string
  summary?: string
  location: string[]
  type: RegistryKind
  keywords?: string
  options?: RegistryOption[]
  coach?: boolean
  valuesAlone?: boolean
}
type Registry = { version: number; synonyms?: string[][]; settings: RegistryEntry[] }

const registry = registryJson as Registry
const registryById = new Map(registry.settings.map((entry) => [entry.id, entry]))

/** Folded word → the other words of its synonym group. */
const synonymIndex = (() => {
  const index = new Map<string, string[]>()
  for (const group of registry.synonyms ?? []) {
    const words = [...new Set(group.flatMap(searchWords))]
    for (const word of words) index.set(word, [...(index.get(word) ?? []), ...words.filter((other) => other !== word)])
  }
  return index
})()

/** Words that mean the same as a folded search word, e.g. "alerts" → "notifications", "reminder"…. */
export function registrySynonyms(word: string): string[] {
  const words = synonymIndex.get(word)
  if (words) return words
  if (word.length > 3 && word.endsWith('s')) return synonymIndex.get(word.slice(0, -1)) ?? []
  return []
}

function optionText(options: readonly RegistryOption[] = []): string {
  return options.flatMap((option) => [option.value, ...(option.synonyms ?? [])]).join(' ')
}

/**
 * A row on the web Profile page. `id` is the registry id when iOS has the same row, so Coach and search
 * agree across apps; web-only rows carry their own title, type and keywords.
 */
export type WebSettingRow = {
  id: string
  /** The Profile page section that holds the row, after "Profile". */
  section: string[]
  title?: string
  summary?: string
  keywords?: string
  type?: RegistryKind
  options?: RegistryOption[]
  /** A page the row opens. */
  href?: string
  /** The element to scroll to and highlight when Coach points at the row. */
  anchor?: string
  /** The web Coach setting this row changes, when Coach may propose one. */
  coachSetting?: WebSettingKey
}

export const WEB_SETTING_ROWS: readonly WebSettingRow[] = [
  { id: 'yearlyActivity', section: [], href: '/year-in-training' },
  { id: 'badges', section: [], href: '/badges' },
  { id: 'bodyWeight', section: [], href: '/settings/body-weight' },
  { id: 'thousandClub', section: [], summary: 'Squat, bench, and deadlift total toward the 1000 club', href: '/settings/1000-club' },
  { id: 'oneRepMax', section: [], href: '/settings/one-rep-max' },
  { id: 'exercises', section: [], summary: 'Browse and customize exercise catalog', href: '/exercises' },
  { id: 'community', section: [], summary: 'Athletes, rankings, and activity', href: '/leaderboard' },
  { id: 'displayName', section: [], summary: 'Edit your profile name', anchor: 'setting-displayName' },
  { id: 'profilePhoto', section: [], summary: 'Upload or change your avatar image', anchor: 'setting-displayName' },
  {
    id: 'privacy', section: [], summary: 'Hide workouts from community activity and rankings', anchor: 'setting-privateProfile', coachSetting: 'privateProfile',
    // "hide" means private here, though it is also an off word: the two disagree and the model decides.
    options: [{ value: 'on', synonyms: ['private', 'hidden', 'hide'] }, { value: 'off', synonyms: ['public', 'visible', 'show'] }],
  },
  { id: 'weightUnit', section: ['Settings', 'Preferences'], summary: 'Default units for loads and calculations', anchor: 'setting-weightUnit', coachSetting: 'weightUnit' },
  { id: 'heightUnit', section: ['Settings', 'Preferences'], summary: 'Display height in inches or centimeters', anchor: 'setting-heightUnit', coachSetting: 'heightUnit' },
  { id: 'anatomy', section: ['Settings', 'Preferences'], summary: 'Muscle diagram appearance', anchor: 'setting-bodyMapAnatomy', coachSetting: 'bodyMapAnatomy' },
  { id: 'ai', section: ['Settings', 'Preferences'], summary: 'Show Coach on this browser', anchor: 'setting-ai' },
  { id: 'recentSearches', section: ['Settings', 'Preferences'], anchor: 'setting-recentSearches' },
  { id: 'weeklyTargets', section: ['Training'], summary: 'Sets per muscle group each week', keywords: 'chest back core legs shoulders arms calves', href: '/settings/weekly-targets', coachSetting: 'weeklyTarget' },
  { id: 'trainingSetup', section: ['Training'], summary: 'Goals, experience, and equipment', href: '/settings/training-setup', coachSetting: 'trainingSetup' },
  { id: 'setup.goal', section: ['Training', 'Training setup'], title: 'Primary training goal', summary: 'Training setup · Hypertrophy, strength, powerlifting', type: 'choice', keywords: 'goal hypertrophy powerlifting strength cut bulk', href: '/settings/training-setup' },
  { id: 'setup.experience', section: ['Training', 'Training setup'], title: 'Training experience', summary: 'Training setup · Beginner, intermediate, or advanced', type: 'choice', keywords: 'experience level beginner intermediate advanced', href: '/settings/training-setup' },
  { id: 'setup.days', section: ['Training', 'Training setup'], title: 'Training days per week', summary: 'Training setup · Weekly workout frequency (1–7)', type: 'choice', keywords: 'days per week frequency schedule workouts', href: '/settings/training-setup' },
  { id: 'setup.equipment', section: ['Training', 'Training setup'], title: 'Available equipment', summary: 'Training setup · Gym, barbells, dumbbells, cables, machines', type: 'choice', keywords: 'equipment gym barbell dumbbell cables machines home', href: '/settings/training-setup' },
  { id: 'setup.favorites', section: ['Training', 'Training setup'], title: 'Favorite exercises', summary: 'Training setup · Preferred movements for Coach', type: 'text', keywords: 'favorite exercises preferred movements', href: '/settings/training-setup' },
  { id: 'setup.height', section: ['Training', 'Training setup'], title: 'Height', summary: 'Training setup · Your height in inches or centimeters', type: 'text', keywords: 'height cm centimeters inches in feet tall stature bmi body weight', href: '/settings/training-setup' },
  { id: 'setup.weight', section: ['Training', 'Training setup'], title: 'Setup body weight (lb)', summary: 'Training setup · Baseline body weight for Coach', type: 'text', keywords: 'setup bodyweight weight lb pounds kg kilograms bmi weigh in profile', href: '/settings/training-setup' },
  { id: 'coachMemory', section: ['Training'], summary: 'Notes and preferences Coach remembers', href: '/settings/coach-memory', coachSetting: 'coachMemory' },
  {
    id: 'darkAppearance', section: ['Settings', 'Appearance'], title: 'Dark appearance', summary: 'Applies to every screen on this browser', type: 'toggle',
    keywords: 'dark light theme color colour mode night appearance темна світла тема', anchor: 'setting-darkAppearance', coachSetting: 'darkAppearance',
    options: [{ value: 'on', synonyms: ['dark', 'night', 'темна'] }, { value: 'off', synonyms: ['light', 'day', 'світла'] }],
  },
  { id: 'activityColor', section: ['Settings', 'Appearance'], summary: 'Accent and body-map color', href: '/settings/activity-color' },
  { id: 'exportData', section: ['Settings', 'Your data'], summary: 'Download every workout as CSV and JSON', anchor: 'setting-exportData' },
  { id: 'importData', section: ['Settings', 'Your data'], summary: 'Review and import an SGym CSV or JSON export', href: '/settings/import-data' },
  { id: 'policies', section: ['Settings', 'Legal'], summary: 'Review data collection, storage, and privacy policies', href: '/settings/policies' },
  { id: 'advanced.blocked', section: ['Settings', 'Advanced'], title: 'Blocked athletes', summary: 'Manage blocked user accounts', href: '/settings/blocked-athletes' },
  { id: 'advanced.aiUsage', section: ['Settings', 'Advanced'], summary: 'Weekly Coach token usage', href: '/settings/ai-usage' },
  { id: 'labs.agents', section: ['Settings', 'Advanced'], title: 'Compare agents', summary: 'SGym Labs · Compare coaching models and execution loops', type: 'page', keywords: 'labs agents ai models', href: '/labs/agents' },
  { id: 'signIn', section: [], summary: 'Sign out of this account on this browser', anchor: 'setting-signOut' },
  { id: 'delete', section: ['Settings', 'Danger zone'], summary: 'Permanently remove your account and training records', anchor: 'setting-deleteAccount' },
]

const webRowById = new Map(WEB_SETTING_ROWS.map((row) => [row.id, row]))

export function webSettingRow(id: string): WebSettingRow | undefined {
  return webRowById.get(id)
}

function rowTitle(row: WebSettingRow, heightUnit?: string): string {
  if (row.id === 'setup.height' && heightUnit) return `Height (${heightUnit})`
  return row.title ?? registryById.get(row.id)?.title ?? row.id
}

function rowOptions(row: WebSettingRow): RegistryOption[] {
  return row.options ?? registryById.get(row.id)?.options ?? []
}

/** Search candidates for the web Profile page: registry titles, keywords and value words, plus web extras. */
export function webSettingCandidates(heightUnit?: string): ProfileSettingCandidate[] {
  return WEB_SETTING_ROWS.map((row) => {
    const entry = registryById.get(row.id)
    return {
      id: row.id,
      title: rowTitle(row, heightUnit),
      summary: row.summary ?? entry?.summary,
      section: row.section.at(-1) ?? 'Profile',
      keywords: [entry?.keywords ?? '', optionText(rowOptions(row)), row.keywords ?? ''].join(' ').trim(),
    }
  })
}

/** What Ask Coach sends as `settingsRegistry`: every web row, where it lives, and what kind of control it is. */
export function webCoachPlaces(): { id: string; title: string; location: string; type: RegistryKind; summary?: string }[] {
  return WEB_SETTING_ROWS.map((row) => {
    const entry = registryById.get(row.id)
    const title = rowTitle(row)
    const summary = row.summary ?? entry?.summary
    return {
      id: row.id,
      title,
      location: ['Profile', ...row.section, title].join(' › '),
      type: row.type ?? entry?.type ?? 'page',
      ...(summary ? { summary } : {}),
    }
  })
}

export function webSettingLocation(id: string): string | undefined {
  return webCoachPlaces().find((place) => place.id === id)?.location
}

// MARK: - Plain requests answered on the page

const ON_WORDS = new Set(['on', 'enable', 'enabled', 'activate', 'start', 'show', 'allow', 'увімкнути', 'увімкни', 'ввімкнути', 'увімк'])
const OFF_WORDS = new Set(['off', 'disable', 'disabled', 'deactivate', 'stop', 'hide', 'mute', 'silence', 'вимкнути', 'вимкни', 'вимк'])
/** Words that only carry the verb of a request. */
const REQUEST_WORDS = new Set([
  'change', 'set', 'switch', 'turn', 'use', 'make', 'to', 'into', 'my', 'the', 'a', 'please', 'i', 'want', 'would', 'like',
  'can', 'you', 'it', 'me', 'app', 'in', 'for', 'of', 'as', 'unit', 'units', 'змінити', 'зміни', 'постав', 'на', 'мою', 'мій',
])

/** Value words must match whole: "kg", "kilos", or one typo in a long word like "femail". */
function valueMatches(term: string, word: string): boolean {
  if (term === word) return true
  if (term.length > 3 && term.endsWith('s') && term.slice(0, -1) === word) return true
  return term.length >= 5 && boundedEditDistance(term, word, 1) <= 1
}

/** The request names the setting itself: a title word or keyword, allowing small typos. */
function names(row: WebSettingRow, terms: readonly string[]): boolean {
  const entry = registryById.get(row.id)
  const titleWords = searchWords(rowTitle(row))
  const keywordWords = searchWords([entry?.keywords ?? '', row.keywords ?? ''].join(' '))
  return terms.some((term) => {
    if (REQUEST_WORDS.has(term) || ON_WORDS.has(term) || OFF_WORDS.has(term)) return false
    return titleWords.some((word) => tokenMatchScore(term, word) >= MATCH_FUZZY - 5)
      || keywordWords.some((word) => tokenMatchScore(term, word) >= MATCH_PLURAL)
  })
}

/**
 * Reads a plain request such as "switch to kilos" or "make my profile private" on the page, so Ask Coach
 * can propose the change at once without asking the model. Mirrors iOS `SettingsIntent`.
 */
export function settingsIntent(request: string): WebSettingChange | null {
  const terms = searchWords(request)
  if (terms.length === 0 || terms.length > 10) return null
  const wantsOn = terms.some((term) => ON_WORDS.has(term))
  const wantsOff = terms.some((term) => OFF_WORDS.has(term))
  const candidates: { change: WebSettingChange; score: number }[] = []

  for (const row of WEB_SETTING_ROWS) {
    const setting = row.coachSetting
    const options = rowOptions(row)
    if (!setting || options.length === 0) continue
    const entry = registryById.get(row.id)
    const type = row.type ?? entry?.type
    const named = names(row, terms)
    const optionWords = (option: RegistryOption) => [option.value, ...(option.synonyms ?? [])].flatMap(searchWords)
    // "in" is filler in "height in centimeters", not the inches value.
    const valueTerms = terms.filter((term) => !REQUEST_WORDS.has(term))
    const matches = options.filter((option) => valueTerms.some((term) => optionWords(option).some((word) => valueMatches(term, word))))

    if (type === 'toggle') {
      if (!named) continue
      // "turn on …" / "disable …", or a value word such as "private" or "dark"; when the two disagree
      // ("hide" is an off word but means private), leave it to the model.
      const fromWords = wantsOn !== wantsOff ? (wantsOn ? 'on' : 'off') : null
      const fromValues = matches.length === 1 ? matches[0].value : null
      const value = fromWords && fromValues ? (fromWords === fromValues ? fromValues : null) : (fromValues ?? fromWords)
      if (!value) continue
      candidates.push({ change: { setting, value }, score: 2 })
      continue
    }

    if (matches.length !== 1 || !(named || entry?.valuesAlone)) continue
    const option = matches[0]
    // The rest of the request must be about this setting, not something else that happens to share a word.
    const leftover = terms.filter((term) =>
      !REQUEST_WORDS.has(term)
      && !optionWords(option).some((word) => valueMatches(term, word))
      && !names(row, [term]))
    if (leftover.length > 0) continue
    candidates.push({ change: { setting, value: option.value }, score: named ? 2 : 1 })
  }

  const best = Math.max(...candidates.map((candidate) => candidate.score))
  const top = candidates.filter((candidate) => candidate.score === best)
  return top.length === 1 ? top[0].change : null
}
