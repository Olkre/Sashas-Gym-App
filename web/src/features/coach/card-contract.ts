// Parses the declarative `:::sgym-ui` card protocol the coach emits.
// Kept free of UI imports so the same rules can be checked by node tests
// against shared/coach/card-contract.json.

export type UiBlock =
  | { type: 'body-map'; props: Record<string, unknown> }
  | { type: 'progress-chart'; props: Record<string, unknown> }
  | { type: 'exercise-list'; props: Record<string, unknown> }
  | { type: 'muscle-usage'; props: Record<string, unknown> }
  | { type: 'weekly-targets'; props: Record<string, unknown> }
  | { type: 'session-overview'; props: Record<string, unknown> }
  | { type: 'workout-plan'; props: Record<string, unknown> }
  | { type: 'app-setting'; props: Record<string, unknown> }

export type ContentPart =
  | { type: 'text'; value: string }
  | { type: 'pending-block'; blockType: string }
  | { type: 'block'; blockType: string; json: string; raw: string; complete: boolean }

export function normalizeType(rawType: string): UiBlock['type'] | null {
  const normalized = rawType.toLowerCase().replace(/_/g, '-').trim()
  if (normalized === 'body-map') return 'body-map'
  if (normalized === 'progress-chart') return 'progress-chart'
  if (normalized === 'exercise-list' || normalized === 'exercises') return 'exercise-list'
  if (normalized === 'muscle-usage' || normalized === 'usage-graph') return 'muscle-usage'
  if (normalized === 'weekly-targets' || normalized === 'targets') return 'weekly-targets'
  if (['session-overview', 'session-summary', 'session', 'workout-overview', 'workout-summary', 'workout'].includes(normalized)) return 'session-overview'
  if (normalized === 'workout-plan' || normalized === 'planned-workout') return 'workout-plan'
  if (normalized === 'app-setting' || normalized === 'setting') return 'app-setting'
  return null
}

function findMatchingBrace(text: string, start: number): number {
  let depth = 0
  let inString = false
  let escaping = false
  for (let index = start; index < text.length; index += 1) {
    const char = text[index]
    if (inString) {
      if (escaping) escaping = false
      else if (char === '\\') escaping = true
      else if (char === '"') inString = false
    } else if (char === '"') inString = true
    else if (char === '{') depth += 1
    else if (char === '}') {
      depth -= 1
      if (depth === 0) return index
    }
  }
  return -1
}

function asObject(value: unknown): Record<string, unknown> | null {
  return value && typeof value === 'object' && !Array.isArray(value) ? (value as Record<string, unknown>) : null
}

/** Close truncated model JSON so partial UI blocks still render. */
function repairTruncatedJson(rawJson: string): string | null {
  let candidate = rawJson.trim().replace(/\s*:::\s*$/, '')
  if (!candidate.startsWith('{')) return null

  let inString = false
  let escaping = false
  const stack: Array<'{' | '['> = []
  for (let index = 0; index < candidate.length; index += 1) {
    const char = candidate[index]
    if (inString) {
      if (escaping) escaping = false
      else if (char === '\\') escaping = true
      else if (char === '"') inString = false
      continue
    }
    if (char === '"') inString = true
    else if (char === '{') stack.push('{')
    else if (char === '[') stack.push('[')
    else if (char === '}' || char === ']') stack.pop()
  }

  if (inString) candidate += '"'
  // Drop a trailing incomplete field like `,"activation` or `,"name": "Flat`.
  candidate = candidate.replace(/,\s*"[^"]*"?\s*:?\s*"?(?:\\.|[^"\\])*$/, '')
  candidate = candidate.replace(/,\s*$/, '')

  while (stack.length > 0) {
    candidate += stack.pop() === '{' ? '}' : ']'
  }

  try {
    if (asObject(JSON.parse(candidate))) return candidate
  } catch {
    // Fall through to null.
  }
  return null
}

/** Pull complete objects out of a truncated `"field":[{...},{...` array. */
function recoverNamedArray(rawJson: string, field: string): unknown[] | null {
  const itemsKey = rawJson.search(new RegExp(`"${field}"\\s*:`))
  if (itemsKey === -1) return null
  const arrayStart = rawJson.indexOf('[', itemsKey)
  if (arrayStart === -1) return null

  const items: unknown[] = []
  let index = arrayStart + 1
  while (index < rawJson.length) {
    while (index < rawJson.length && /[\s,]/.test(rawJson[index]!)) index += 1
    if (index >= rawJson.length || rawJson[index] === ']') break
    if (rawJson[index] !== '{') break
    const end = findMatchingBrace(rawJson, index)
    if (end === -1) break
    try {
      items.push(JSON.parse(rawJson.slice(index, end + 1)))
    } catch {
      break
    }
    index = end + 1
  }
  return items.length > 0 ? items : null
}

function readJsonStringField(rawJson: string, field: string): string | undefined {
  const match = rawJson.match(new RegExp(`"${field}"\\s*:\\s*"((?:\\\\.|[^"\\\\])*)"`))
  if (!match?.[1]) return undefined
  try {
    return JSON.parse(`"${match[1]}"`) as string
  } catch {
    return match[1]
  }
}

function recoverPartialProps(rawType: string, rawJson: string): Record<string, unknown> | null {
  const type = normalizeType(rawType)
  if (!type) return null
  const title = readJsonStringField(rawJson, 'title')
  if (!title) return null

  if (type === 'exercise-list') {
    const items = recoverNamedArray(rawJson, 'items')
    if (!items) return null
    const muscle = readJsonStringField(rawJson, 'muscle')
    return muscle ? { title, muscle, items } : { title, items }
  }

  if (type === 'session-overview') {
    const exercises = recoverNamedArray(rawJson, 'exercises')
    return {
      title,
      sessionId: readJsonStringField(rawJson, 'sessionId') ?? readJsonStringField(rawJson, 'id'),
      date: readJsonStringField(rawJson, 'date'),
      duration: readJsonStringField(rawJson, 'duration'),
      ...(exercises ? { exercises } : {}),
    }
  }

  if (type === 'weekly-targets' || type === 'muscle-usage') {
    const items = recoverNamedArray(rawJson, 'items') ?? recoverNamedArray(rawJson, 'muscles')
    if (!items) return null
    const period = readJsonStringField(rawJson, 'period')
    return period ? { title, period, items } : { title, items }
  }

  if (type === 'progress-chart') {
    const chartType = readJsonStringField(rawJson, 'chartType')
    const sessions = (chartType === 'workouts' || chartType === 'working-weights') ? recoverNamedArray(rawJson, 'sessions') : null
    const points = recoverNamedArray(rawJson, 'points')
    const metric = readJsonStringField(rawJson, 'metric')
    if (!metric || ((chartType === 'workouts' || chartType === 'working-weights') ? !sessions : !points)) return null
    return {
      title,
      metric,
      unit: readJsonStringField(rawJson, 'unit'),
      chartType: (chartType === 'workouts' || chartType === 'working-weights') ? chartType : 'prs',
      ...((chartType === 'workouts' || chartType === 'working-weights') ? { sessions } : { points }),
    }
  }

  if (type === 'body-map') {
    const muscles = recoverNamedArray(rawJson, 'muscles')
    if (!muscles) return null
    return {
      title,
      muscles,
      note: readJsonStringField(rawJson, 'note'),
    }
  }

  return null
}

function lenientJsonParse(rawJson: string): Record<string, unknown> | null {
  try {
    const parsed = asObject(JSON.parse(rawJson))
    if (parsed) return parsed
  } catch {
    // Fall through to the repairs below. Models occasionally emit payloads
    // with small syntax slips; a card with repaired data beats a raw dump.
  }
  // Repair 1: literal control characters (for example a raw newline the model
  // left inside a string value) are illegal in JSON. Outside strings they are
  // insignificant whitespace, so dropping them is always safe. Escaped
  // sequences like \n are two-character sequences and are untouched.
  // eslint-disable-next-line no-control-regex -- intentionally stripping illegal raw control bytes from model output
  const withoutControls = rawJson.replace(/[\u0000-\u001F]/g, '')
  try {
    const parsed = asObject(JSON.parse(withoutControls))
    if (parsed) return parsed
  } catch {
    // Fall through to the next repair.
  }
  // Repair 2: trailing commas before } or ].
  const withoutTrailingCommas = withoutControls.replace(/,(\s*[}\]])/g, '$1')
  try {
    const parsed = asObject(JSON.parse(withoutTrailingCommas))
    if (parsed) return parsed
  } catch {
    // Fall through.
  }
  const repaired = repairTruncatedJson(withoutTrailingCommas)
  if (!repaired) return null
  try {
    return asObject(JSON.parse(repaired))
  } catch {
    return null
  }
}

/** Titles and labels a card falls back to when the model leaves them out. Mirrors iOS. */
export const CARD_TITLE_DEFAULTS: Record<Exclude<UiBlock['type'], 'app-setting'>, string> = {
  'session-overview': 'Workout',
  'workout-plan': 'Workout plan',
  'exercise-list': 'Exercises',
  'progress-chart': 'Progress',
  'muscle-usage': 'Muscle usage',
  'weekly-targets': 'Weekly targets',
  'body-map': 'Muscle map',
}

export function parseBlock(rawType: string, rawJson: string): UiBlock | null {
  const type = normalizeType(rawType)
  if (!type) return null
  const parsed = lenientJsonParse(rawJson) ?? recoverPartialProps(rawType, rawJson)
  if (!parsed) return null
  const props: Record<string, unknown> = { ...parsed }
  if (typeof props.title !== 'string' || !props.title.trim()) {
    props.title = type === 'app-setting' ? 'App setting' : CARD_TITLE_DEFAULTS[type]
  }
  try {
    if (type === 'progress-chart') {
      if (typeof props.metric !== 'string' || !props.metric.trim()) props.metric = props.title
      const hasSessions = props.chartType === 'workouts' || props.chartType === 'working-weights'
      if (hasSessions ? !Array.isArray(props.sessions) : !Array.isArray(props.points)) return null
    }
    if (type === 'body-map' && !Array.isArray(props.muscles)) return null
    if (type === 'exercise-list' && !Array.isArray(props.items)) return null
    if (type === 'muscle-usage' && !Array.isArray(props.items) && !Array.isArray(props.muscles)) return null
    if (type === 'weekly-targets' && !Array.isArray(props.items)) return null
    if (type === 'workout-plan' && !Array.isArray(props.exercises)) return null
    if (type === 'app-setting' && typeof props.setting !== 'string') return null
    return { type, props } as UiBlock
  } catch {
    return null
  }
}

function nextBlockBoundary(content: string, from: number): number {
  const nextMarker = content.indexOf(':::sgym-ui', from)
  return nextMarker === -1 ? content.length : nextMarker
}

export function splitContent(content: string, streaming: boolean): ContentPart[] {
  const parts: ContentPart[] = []
  let cursor = 0
  while (true) {
    const marker = content.indexOf(':::sgym-ui', cursor)
    if (marker === -1) break
    const jsonStart = content.indexOf('{', marker)
    if (jsonStart === -1) {
      if (streaming) {
        if (marker > cursor) parts.push({ type: 'text', value: content.slice(cursor, marker) })
        const rawType = content.slice(marker + ':::sgym-ui'.length).replace(/```json|```/g, '').trim()
        parts.push({ type: 'pending-block', blockType: rawType })
        cursor = content.length
        break
      }
      // Marker without JSON — keep scanning after this marker so later blocks still parse.
      if (marker > cursor) parts.push({ type: 'text', value: content.slice(cursor, marker) })
      parts.push({ type: 'text', value: content.slice(marker, marker + ':::sgym-ui'.length) })
      cursor = marker + ':::sgym-ui'.length
      continue
    }
    const rawType = content.slice(marker + ':::sgym-ui'.length, jsonStart).replace(/```json|```/g, '').trim()
    const jsonEnd = findMatchingBrace(content, jsonStart)
    let json: string
    let consumed: number

    if (jsonEnd === -1) {
      // Truncated stream (common mid-response). Recover what we can instead of dumping raw text.
      const boundary = nextBlockBoundary(content, jsonStart + 1)
      const rawJson = content.slice(jsonStart, boundary).replace(/\s*:::\s*$/, '')
      json = repairTruncatedJson(rawJson) ?? rawJson
      consumed = boundary
    } else {
      json = content.slice(jsonStart, jsonEnd + 1)
      const after = content.slice(jsonEnd + 1)
      const fenceEnd = after.indexOf('```')
      const colonsEnd = after.indexOf(':::')
      consumed = jsonEnd + 1
      if (colonsEnd !== -1 && (fenceEnd === -1 || colonsEnd < fenceEnd)) {
        consumed = jsonEnd + 1 + colonsEnd + 3
      } else if (fenceEnd !== -1 && (colonsEnd === -1 || fenceEnd < colonsEnd)) {
        // Swallow a trailing markdown fence the model sometimes leaves after the JSON.
        consumed = jsonEnd + 1 + fenceEnd + 3
      }
    }

    if (marker > cursor) parts.push({ type: 'text', value: content.slice(cursor, marker) })
    parts.push({ type: 'block', blockType: rawType, json, raw: content.slice(marker, consumed), complete: jsonEnd !== -1 })
    cursor = consumed
  }
  if (cursor < content.length) parts.push({ type: 'text', value: content.slice(cursor) })
  return parts
}
