import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { isDemo } from '../demo/demo'
import './lift-percentile.css'

/**
 * Strength percentile, kept to as few taps as possible: the one-rep max comes
 * from recent sets, sex and body weight from the profile and the latest
 * weigh-in, and answers are remembered. After the first Compare, opening it
 * again shows the result straight away.
 */
type Population = 'gym' | 'verified'
type Sex = 'female' | 'male'
type Cohort = { percentile: number; sample_size: number; population: string }
type Response = { success?: boolean; gym?: Cohort | null; verified?: Cohort | null }
type Saved = { sex?: Sex; bodyWeightLb?: number; age?: number; consented?: boolean; results?: Record<string, Cohort> }

const STORAGE_KEY = 'SGym.liftPercentile'
const LB_PER_KG = 1 / 0.45359237
const SOURCES: Record<Population, string> = {
  gym: 'Symmetric Strength (self-reported)',
  verified: 'OpenPowerlifting (judged meet results)',
}

function loadSaved(): Saved {
  try { return JSON.parse(localStorage.getItem(STORAGE_KEY) ?? '{}') as Saved } catch { return {} }
}
function store(change: (saved: Saved) => Saved) {
  try { localStorage.setItem(STORAGE_KEY, JSON.stringify(change(loadSaved()))) } catch { /* storage unavailable */ }
}

function cohort(response: Response, population: Population) {
  const value = response[population]
  const expected = population === 'gym' ? 'self_reported_gym' : 'verified_competition'
  if (value?.population !== expected || !Number.isFinite(value.percentile) ||
      value.percentile < 0 || value.percentile > 100 || !Number.isSafeInteger(value.sample_size) || value.sample_size <= 0) {
    return null
  }
  return value
}

async function rank(query: URLSearchParams, signal: AbortSignal): Promise<Response> {
  const response = await fetch(`https://fitnessvolt.com/wp-json/rpe-training/v1/public/rank?${query}`, {
    credentials: 'omit',
    referrerPolicy: 'no-referrer',
    signal,
  })
  if (!response.ok) throw new Error('Strength percentile request failed')
  const result: Response = await response.json()
  if (result?.success !== true) throw new Error('Invalid strength percentile response')
  return result
}

const round1 = (value: number) => Math.round(value * 10) / 10
const parse = (text: string) => {
  const value = Number(text.replace(',', '.'))
  return Number.isFinite(value) && value > 0 ? value : null
}

/** Inverse normal CDF (Acklam), so the curve's marker sits where the percentile falls. */
function zScore(percentile: number) {
  const p = Math.min(0.999, Math.max(0.001, percentile / 100))
  const a = [-39.6968302866538, 220.946098424521, -275.928510446969, 138.357751867269, -30.6647980661472, 2.50662827745924]
  const b = [-54.4760987982241, 161.585836858041, -155.698979859887, 66.8013118877197, -13.2806815528857]
  const c = [-0.00778489400243029, -0.322396458041136, -2.40075827716184, -2.54973253934373, 4.37466414146497, 2.93816398269878]
  const d = [0.00778469570904146, 0.32246712907004, 2.445134137143, 3.75440866190742]
  const tail = (q: number) => (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
  if (p < 0.02425) return tail(Math.sqrt(-2 * Math.log(p)))
  if (p > 1 - 0.02425) return -tail(Math.sqrt(-2 * Math.log(1 - p)))
  const q = p - 0.5, r = q * q
  return (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q / (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1)
}

/** An illustrative bell curve, shaded up to the percentile (iOS `LiftPercentileCurve`). */
function Curve({ percentile }: { percentile: number }) {
  const width = 300, height = 86, limit = 3.2, base = height - 2, plot = height - 14
  const z = zScore(percentile)
  const x = (value: number) => (value + limit) / (2 * limit) * width
  const y = (value: number) => base - Math.exp(-value * value / 2) * plot
  const points = Array.from({ length: 81 }, (_, i) => -limit + i * (2 * limit) / 80)
  const line = points.map((v, i) => `${i ? 'L' : 'M'}${x(v).toFixed(1)},${y(v).toFixed(1)}`).join('')
  const area = `M${x(-limit)},${base}${points.filter((v) => v <= z).map((v) => `L${x(v).toFixed(1)},${y(v).toFixed(1)}`).join('')}L${x(z).toFixed(1)},${y(z).toFixed(1)}L${x(z).toFixed(1)},${base}Z`
  return <svg className="lift-pct-curve" viewBox={`0 0 ${width} ${height}`} aria-hidden="true" preserveAspectRatio="none">
    <path className="lift-pct-curve-fill" d={area} />
    <path className="lift-pct-curve-line" d={line} />
    <line className="lift-pct-curve-axis" x1="0" x2={width} y1={base} y2={base} />
    <line className="lift-pct-curve-marker" x1={x(z)} x2={x(z)} y1={y(z)} y2={base} />
    <circle className="lift-pct-curve-dot" cx={x(z)} cy={y(z)} r="4.5" />
  </svg>
}

function Segment<T extends string>({ label, value, options, onChange }: { label: string; value: T | undefined; options: [T, string][]; onChange: (value: T) => void }) {
  return <div className="lift-pct-segment" role="radiogroup" aria-label={label}>
    {options.map(([key, text]) => <button key={key} type="button" role="radio" aria-checked={value === key} className={value === key ? 'is-selected' : ''} onClick={() => onChange(key)}>{text}</button>)}
  </div>
}

export function LiftPercentile({ lift, recentSets }: { lift: string; recentSets: { weightLb: number; reps: number }[] }) {
  const unit = localStorage.getItem('FastGym.weightUnit') === 'kg' ? 'kg' : 'lb'
  const toDisplay = useCallback((lb: number) => round1(unit === 'kg' ? lb / LB_PER_KG : lb), [unit])
  const hasCompetition = ['squat', 'bench-press', 'deadlift'].includes(lift)
  const includesBodyWeight = ['pull-up', 'chin-up', 'dip'].includes(lift)

  // Defaults from the account: the body-map anatomy setting and the latest weigh-in.
  const me = useQuery(anyApi.users.me, isDemo ? 'skip' : {}) as { gender?: string | null } | null | undefined
  const weight = useQuery(anyApi.home.weightProgress, isDemo ? 'skip' : { limit: 1 }) as { latestWeightLb: number | null } | undefined

  const [saved] = useState(loadSaved)
  const [population, setPopulation] = useState<Population>('gym')
  const [sex, setSex] = useState<Sex | undefined>(saved.sex)
  const [bodyWeight, setBodyWeight] = useState<string | null>(null)
  const [age, setAge] = useState(saved.age ? String(saved.age) : '')
  const [showAge, setShowAge] = useState(Boolean(saved.age))
  const [maxOverride, setMaxOverride] = useState<string | null>(null)
  const [result, setResult] = useState<{ key: string; value: Cohort } | null>(null)
  const [message, setMessage] = useState('')
  const [loading, setLoading] = useState(false)
  const request = useRef<AbortController | null>(null)
  useEffect(() => () => request.current?.abort(), [])

  // Fill in from the account once it arrives, unless the person already answered here. A sex chosen
  // here beats the profile's; the latest weigh-in beats a weight typed on an earlier visit. Nothing is
  // written back to the account, and only values edited here are remembered.
  const profileSex = me?.gender === 'male' || me?.gender === 'female' ? me.gender : undefined
  const sexValue = sex ?? profileSex
  const prefillWeightLb = weight?.latestWeightLb || saved.bodyWeightLb
  const bodyWeightText = bodyWeight ?? (prefillWeightLb ? String(toDisplay(prefillWeightLb)) : '')
  const bodyWeightLb = parse(bodyWeightText) != null ? (unit === 'kg' ? parse(bodyWeightText)! * LB_PER_KG : parse(bodyWeightText)!) : null

  const estimateLb = useMemo(() => {
    const base = includesBodyWeight ? bodyWeightLb ?? 0 : 0
    if (includesBodyWeight && !base) return 0
    return recentSets.reduce((best, set) => {
      if (!(set.reps >= 1 && set.reps <= 10 && set.weightLb >= 0)) return best
      const total = base + set.weightLb
      const estimate = set.reps === 1 ? total : total * (1 + set.reps / 30)
      return Number.isFinite(estimate) ? Math.max(best, estimate) : best
    }, 0)
  }, [recentSets, includesBodyWeight, bodyWeightLb])
  const maxText = maxOverride ?? (estimateLb > 0 ? String(toDisplay(estimateLb)) : '')
  const ageValue = age ? Number(age) : undefined
  const ageValid = !age || (Number.isInteger(ageValue) && ageValue! >= 18 && ageValue! <= 80)
  const usedAge = population === 'gym' && ageValid ? ageValue : undefined
  const ready = Boolean(sexValue && parse(bodyWeightText) && parse(maxText) && ageValid)
  const key = ready ? [lift, population, sexValue, parse(bodyWeightText), parse(maxText), unit, usedAge ?? ''].join('|') : ''

  // A result for exactly these answers, from this visit or an earlier one.
  const shown = result?.key === key ? result.value : key ? saved.results?.[key] ?? null : null

  const compare = useCallback(async () => {
    if (!ready || !sexValue) return
    request.current?.abort()
    const controller = new AbortController()
    request.current = controller
    setLoading(true)
    setMessage('')
    const query = new URLSearchParams({ lift, unit, sex: sexValue, bw: String(parse(bodyWeightText)), e1rm: String(parse(maxText)) })
    const timeout = setTimeout(() => controller.abort(), 12_000)
    try {
      const [selected, baseline] = usedAge
        ? await Promise.all([rank(new URLSearchParams([...query, ['age', String(usedAge)]]), controller.signal), rank(query, controller.signal)])
        : [await rank(query, controller.signal)]
      if (request.current !== controller) return
      const value = cohort(selected, population)
      const allAges = baseline && cohort(baseline, 'gym')
      // When age data is sparse, FitnessVolt can silently return the all-ages cohort.
      if (!value || (usedAge && (!allAges || value.sample_size >= allAges.sample_size))) {
        setMessage('No percentile is available for this group.')
      } else {
        setResult({ key, value })
        store((current) => ({ ...current, consented: true, results: { ...Object.fromEntries(Object.entries(current.results ?? {}).slice(-20)), [key]: value } }))
      }
    } catch {
      if (request.current === controller) setMessage('Couldn’t load the percentile. Try again.')
    } finally {
      clearTimeout(timeout)
      if (request.current === controller) { request.current = null; setLoading(false) }
    }
  }, [ready, sexValue, lift, unit, bodyWeightText, maxText, population, usedAge, key])

  // Remember the answers for next time.
  useEffect(() => {
    store((current) => ({
      ...current,
      sex,
      bodyWeightLb: bodyWeight === null ? current.bodyWeightLb : bodyWeightLb ?? undefined,
      age: ageValid ? ageValue : current.age,
    }))
  }, [sex, bodyWeight, bodyWeightLb, ageValue, ageValid])

  // Someone who has compared before gets fresh numbers without pressing anything.
  const autoKey = useRef('')
  useEffect(() => {
    if (!saved.consented || !key || shown || loading || autoKey.current === key) return
    const timer = setTimeout(() => { autoKey.current = key; void compare() }, 700)
    return () => clearTimeout(timer)
  }, [saved.consented, key, shown, loading, compare])

  const edit = (apply: () => void) => { setMessage(''); apply() }
  const missing = !sexValue ? 'Pick a sex category to compare.'
    : !parse(bodyWeightText) ? 'Enter your body weight to compare.'
      : !parse(maxText) ? 'Enter a one-rep max to compare.'
        : !ageValid ? 'Enter an age from 18 to 80, or leave it empty.' : ''

  return <div className="lift-pct">
    {shown
      ? <div className="lift-pct-result" aria-live="polite">
        <div className="lift-pct-rank"><small>Percentile</small><strong>{round1(shown.percentile)}</strong></div>
        <p>Stronger than about {Math.round(shown.percentile)}% of {population === 'gym' ? 'gym lifters' : 'meet lifters'} in this group.</p>
        <Curve percentile={shown.percentile} />
        <p className="lift-pct-source">{shown.sample_size.toLocaleString()} results · {SOURCES[population]} · <a href="https://fitnessvolt.com/strength-standards/strength-data/" target="_blank" rel="noreferrer">FitnessVolt</a></p>
      </div>
      : <p className="lift-pct-intro">{loading ? 'Comparing…' : `See how your ${includesBodyWeight ? 'total ' : ''}one-rep max compares with other lifters.`}</p>}

    <div className="lift-pct-rows">
      <label className="lift-pct-row">
        <span>{includesBodyWeight ? 'Total one-rep max' : 'One-rep max'}{estimateLb > 0 && maxOverride == null && <small>From your recent sets</small>}</span>
        <span className="lift-pct-value is-strong"><input inputMode="decimal" value={maxText} placeholder="—" aria-label={`One-rep max in ${unit}`} onChange={(event) => edit(() => setMaxOverride(event.target.value))} />{unit}</span>
      </label>
      {estimateLb > 0 && maxOverride != null && <button type="button" className="lift-pct-link" onClick={() => edit(() => setMaxOverride(null))}>Use estimate from recent sets ({toDisplay(estimateLb)} {unit})</button>}
      {hasCompetition && <div className="lift-pct-row"><span>Compare with</span><Segment label="Compare with" value={population} options={[['gym', 'Gym'], ['verified', 'Meets']]} onChange={(value) => edit(() => setPopulation(value))} /></div>}
      <div className="lift-pct-row"><span>Sex</span><Segment label="Sex category" value={sexValue} options={[['female', 'Female'], ['male', 'Male']]} onChange={(value) => edit(() => setSex(value))} /></div>
      <label className="lift-pct-row">
        <span>Body weight</span>
        <span className="lift-pct-value"><input inputMode="decimal" value={bodyWeightText} placeholder="—" aria-label={`Body weight in ${unit}`} onChange={(event) => edit(() => setBodyWeight(event.target.value))} />{unit}</span>
      </label>
      {population === 'gym' && (showAge
        ? <label className="lift-pct-row">
          <span>Age<small>Optional</small></span>
          <span className="lift-pct-value"><input inputMode="numeric" value={age} placeholder="18–80" aria-label="Age, optional, 18 to 80" aria-invalid={!ageValid} onChange={(event) => edit(() => setAge(event.target.value.replace(/\D/g, '').slice(0, 2)))} /></span>
        </label>
        : <button type="button" className="lift-pct-link" onClick={() => setShowAge(true)}>Add your age for a closer match</button>)}
    </div>

    {!shown && <button type="button" className="lift-pct-compare" disabled={!ready || loading} onClick={() => void compare()}>{loading ? 'Comparing…' : 'Compare'}</button>}
    {!shown && missing && <p className="lift-pct-hint">{missing}</p>}
    {message && <p className="lift-pct-message" role="status">{message}</p>}
    <p className="lift-pct-note">Compare sends the lift, one-rep max, body weight, sex category and optional age to FitnessVolt.</p>
  </div>
}
