const questionWords = new Set(['what', 'how', 'why', 'should', 'can', 'could', 'which', 'recommend', 'suggest', 'plan', 'help', 'log', 'record', 'add', 'сплануй', 'запиши', 'додай', 'що', 'як', 'чи', 'порадь'])

/** Same rule as iOS `WorkoutCoachSearch.isQuestion`: a request, not an exercise name. */
export function isCoachQuestion(text: string) {
  const words = text.toLowerCase().match(/\p{L}+/gu) ?? []
  if (words.length === 0) return false
  return text.length > 44 || words.length > 6 || text.includes('?') || (words[0] === 'based' && words[1] === 'on') || questionWords.has(words[0] ?? '')
}
