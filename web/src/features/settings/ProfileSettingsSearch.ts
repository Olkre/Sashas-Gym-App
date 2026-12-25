export type ProfileSettingCandidate<T extends string = string> = {
  id: T
  title: string
  summary?: string
  section?: string
  keywords: string
}

const FILLER_WORDS = new Set([
  'change', 'set', 'turn', 'enable', 'disable', 'find', 'to', 'my', 'the', 'please', 'on', 'off',
  'змінити', 'увімкнути', 'вимкнути',
])

const MATCH_EXACT = 100
export const MATCH_PLURAL = 90
const MATCH_PREFIX = 70
const MATCH_SUBSTRING = 45
const MATCH_SYNONYM = 60
export const MATCH_FUZZY = 30
const MATCH_FUZZY_PREFIX = 18
const MATCH_SUBSEQUENCE = 8

const FIELD_TITLE = 20
const FIELD_KEYWORDS = 8
const FIELD_CONTEXT = 0

/** Lowercases and strips diacritics, then splits into letter/digit tokens. */
export function searchWords(text: string): string[] {
  return text
    .toLowerCase()
    .normalize('NFD')
    .replace(/\p{Mn}+/gu, '')
    .split(/[^\p{L}\p{N}]+/u)
    .filter(Boolean)
}

/** Typos allowed for a typed word: none under 3 letters, one up to 4, two beyond. */
export function maxEdits(length: number): number {
  if (length < 3) return 0
  return length <= 4 ? 1 : 2
}

/**
 * Optimal-string-alignment Damerau-Levenshtein distance (insert, delete, substitute, swap two
 * neighbours), abandoning early. Returns `limit + 1` for anything farther than `limit`.
 */
export function boundedEditDistance(a: string, b: string, limit: number): number {
  if (a === b) return 0
  const n = a.length
  const m = b.length
  if (Math.abs(n - m) > limit) return limit + 1
  let older = new Array<number>(m + 1).fill(0)
  let previous = Array.from({ length: m + 1 }, (_, j) => j)
  let current = new Array<number>(m + 1).fill(0)
  for (let i = 1; i <= n; i += 1) {
    current[0] = i
    let rowBest = i
    for (let j = 1; j <= m; j += 1) {
      let value = Math.min(
        previous[j] + 1,
        current[j - 1] + 1,
        previous[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1),
      )
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) {
        value = Math.min(value, older[j - 2] + 1)
      }
      current[j] = value
      if (value < rowBest) rowBest = value
    }
    if (rowBest > limit) return limit + 1
    ;[older, previous, current] = [previous, current, older]
  }
  return Math.min(previous[m], limit + 1)
}

function isSubsequence(term: string, token: string): boolean {
  let at = 0
  for (const char of token) {
    if (char === term[at]) at += 1
    if (at === term.length) return true
  }
  return false
}

/** How well one typed word matches one indexed word: exact > prefix > substring > fuzzy > subsequence. */
export function tokenMatchScore(term: string, token: string): number {
  if (term === token) return MATCH_EXACT
  if (term.length > 3 && term.endsWith('s') && term.slice(0, -1) === token) return MATCH_PLURAL
  if (token.startsWith(term)) return MATCH_PREFIX
  if (term.length >= 3 && token.includes(term)) return MATCH_SUBSTRING
  const limit = maxEdits(term.length)
  if (limit > 0) {
    const distance = boundedEditDistance(token, term, limit)
    if (distance <= limit) return MATCH_FUZZY - distance * 5
    if (term.length >= 4 && token.length > term.length) {
      const typedPrefix = boundedEditDistance(token.slice(0, term.length), term, limit)
      if (typedPrefix <= limit) return MATCH_FUZZY_PREFIX - typedPrefix * 4
    }
  }
  if (term.length >= 3 && term[0] === token[0] && token.length <= term.length * 2 && isSubsequence(term, token)) {
    return MATCH_SUBSEQUENCE
  }
  return 0
}

function adjacentJoins(tokens: string[]): string[] {
  const joined: string[] = []
  for (let i = 0; i + 1 < tokens.length; i += 1) joined.push(tokens[i] + tokens[i + 1])
  return joined
}

/**
 * Ranks settings rows for a typed query, matching iOS `ProfileSettingsSearch` and Android `ProfileSettingsSearch.kt`.
 * Every typed word, or a synonym of it (see `SettingsRegistry.ts`), has to match somewhere in the row;
 * title matches beat keyword matches beat description matches.
 */
export function rankProfileSettings<T extends string>(
  candidates: readonly ProfileSettingCandidate<T>[],
  query: string,
  synonyms: (word: string) => readonly string[] = () => [],
): ProfileSettingCandidate<T>[] {
  const terms = searchWords(query).filter((term) => !FILLER_WORDS.has(term))
  if (terms.length === 0) return []
  const phrase = terms.join(' ')
  const squashed = terms.join('')
  const expansions = terms.map((term) => synonyms(term))

  const scored: { index: number; candidate: ProfileSettingCandidate<T>; score: number }[] = []

  candidates.forEach((candidate, index) => {
    const titles = searchWords(candidate.title)
    const context = [candidate.summary ?? '', candidate.section ?? ''].flatMap(searchWords)
    const fields: [string[], number][] = [
      [[...titles, ...adjacentJoins(titles)], FIELD_TITLE],
      [searchWords(candidate.keywords), FIELD_KEYWORDS],
      [context, FIELD_CONTEXT],
    ]

    let score = 0
    for (const [termIndex, term] of terms.entries()) {
      let best = 0
      for (const [tokens, bonus] of fields) {
        for (const token of tokens) {
          const match = tokenMatchScore(term, token)
          if (match > 0 && match + bonus > best) best = match + bonus
          // "alerts" finds Notifications rows; a synonym counts a bit less than the word itself.
          for (const synonym of expansions[termIndex]) {
            if ((synonym === token || synonym + 's' === token) && MATCH_SYNONYM + bonus > best) best = MATCH_SYNONYM + bonus
          }
        }
      }
      if (best === 0) return
      score += best
    }

    const fullTitle = titles.join(' ')
    if (fullTitle === phrase || titles.join('') === squashed) score += 100
    else if (fullTitle.startsWith(phrase)) score += 40

    scored.push({ index, candidate, score })
  })

  scored.sort((a, b) => b.score - a.score || a.index - b.index)
  return scored.map((entry) => entry.candidate)
}
