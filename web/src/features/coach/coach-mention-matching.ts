const wordPattern = /[\p{L}\p{M}\p{N}_]+/gu
const separators = /^[\p{Pd}\p{Zs}\t]+$/u

export const normalizeMention = (value: string) => value.trim().toLowerCase().replace(/\s+/g, ' ')

type MentionMatch<T> = { from: number; to: number; value: T }
type Name<T> = { value: T; key: string; words: number }

function addToIndex<T>(index: Map<string, Set<Name<T>>>, key: string, name: Name<T>) {
  const entries = index.get(key)
  if (entries) entries.add(name)
  else index.set(key, new Set([name]))
}

function deletions(word: string) {
  return Array.from({ length: word.length }, (_, i) => word.slice(0, i) + word.slice(i + 1))
}

function transpose(word: string, index: number) {
  return word.slice(0, index) + word[index + 1] + word[index] + word.slice(index + 2)
}

/** The index finds insertions, deletions, and substitutions by their shared deletion. */
function typoMatch<T>(query: string, wordCount: number, index: Map<string, Set<Name<T>>>) {
  if (query.length < 5) return

  const candidates = new Set<Name<T>>()
  const add = (key: string, transposed = false) => {
    for (const name of index.get(key) ?? []) {
      if (wordCount !== name.words && wordCount !== 1) continue
      if (transposed) {
        if (name.key === key) candidates.add(name)
      } else if (query.length !== name.key.length) {
        candidates.add(name)
      } else if (query !== name.key) {
        const mismatch = query.split('').findIndex((character, i) => character !== name.key[i])
        if (query.slice(mismatch + 1) === name.key.slice(mismatch + 1)) candidates.add(name)
      }
    }
  }
  add(query)
  if (query.length >= 6) {
    for (const key of deletions(query)) add(key)
  }
  for (let i = 0; i < query.length - 1; i++) add(transpose(query, i), true)

  // Multiple spellings of the same entry are fine. Leave ambiguous corrections alone.
  const values = new Set(Array.from(candidates, candidate => candidate.value))
  if (values.size === 1) return values.values().next().value
}

export function createMentionMatcher<T>(names: Map<string, T>) {
  const compact = new Map<string, Set<Name<T>>>()
  const typos = new Map<string, Set<Name<T>>>()
  let maxLength = 0
  for (const [name, value] of names) {
    const words = name.split(/[\p{Pd}\p{Zs}\t]+/u)
    if (!words.every(word => /^[\p{L}\p{M}\p{N}_]+$/u.test(word))) continue
    const key = words.join('')
    const entry = { value, key, words: words.length }
    maxLength = Math.max(maxLength, key.length)
    addToIndex(compact, key, entry)
    if (key.length >= 5) {
      addToIndex(typos, key, entry)
      for (const variant of deletions(key)) addToIndex(typos, variant, entry)
    }
  }

  // Preserve literal punctuation in catalog titles such as “Bench Press (Paused)”.
  const alternatives = [...names.keys()].sort((a, b) => b.length - a.length)
    .map(name => name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replaceAll(' ', '[^\\S\\n]+'))
  const exact = new RegExp(`(?<![\\p{L}\\p{M}\\p{N}_])(?:${alternatives.join('|')})(?![\\p{L}\\p{M}\\p{N}_])`, 'giu')

  return (text: string) => {
    const exactMatches = new Map<number, MentionMatch<T>>()
    for (const match of text.matchAll(exact)) {
      const value = names.get(normalizeMention(match[0]))
      if (value !== undefined) exactMatches.set(match.index, { from: match.index, to: match.index + match[0].length, value })
    }

    const matches: MentionMatch<T>[] = []
    const words = [...text.matchAll(wordPattern)]
    let consumed = 0
    for (let start = 0; start < words.length; start++) {
      const from = words[start].index
      if (from < consumed) continue
      let best = exactMatches.get(from)
      let key = ''
      for (let end = start; end < words.length; end++) {
        const word = words[end]
        if (end > start && !separators.test(text.slice(words[end - 1].index + words[end - 1][0].length, word.index))) break
        key += word[0].toLowerCase()
        if (key.length > maxLength + 1) break
        const to = word.index + word[0].length
        if (best && to <= best.to) continue
        const alternatives = compact.get(key)
        const normalized = alternatives && new Set(Array.from(alternatives, entry => entry.value))
        const value = normalized
          ? normalized.size === 1 ? normalized.values().next().value : undefined
          : typoMatch(key, end - start + 1, typos)
        if (value !== undefined) best = { from, to, value }
      }
      if (best) {
        matches.push(best)
        consumed = best.to
      }
    }
    return matches
  }
}
