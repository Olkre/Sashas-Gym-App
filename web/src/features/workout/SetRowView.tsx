import { AppIcon } from '../../components/icons/AppIcon'
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import { ANALYTICS_EVENTS, trackEvent } from '../../analytics'
import { bestRepsAtWeight } from '../../bestRepsAtWeight'
import { ValueRuler } from '../../components/ValueRuler'
import { hasWork, setSummary, type DraftSet, type Metrics, type MetricsKind } from '../sessions/workout-session'
import { scrubMaximum, scrubMinimum } from './SetValueScrub'
import { SetFields } from './SetFields'
import { PlateEditor } from './PlateEditor'
import { useWeightUnit } from './useWeightUnit'
import { displayWeight, poundsFromDisplay, type WeightUnit } from './weight-unit'
import { ScrubbableValue } from './SetValueScrubber'

export type HistoryEntry = { session_id: string; date: string; sets: { id: string; metrics?: Metrics; comments: string | null }[] }
export type HistoryState = { entries: HistoryEntry[]; status: string }
export type StrengthMarks = { previousWeights: number[]; bestWeight?: number; repsByWeight: Map<number, number[]>; lastSet?: { reps: number; weightLb: number } }

/** Longest set note the editors let you type; the server still accepts older, longer notes. */
const SET_NOTE_MAX_LENGTH = 200

export const isWarmup = (comments: string | null) => /\bwarm[\s-]?up\b/i.test(comments ?? '')

export function strengthMarks(entries: HistoryEntry[]): StrengthMarks {
  const repsByWeight = new Map<number, number[]>()
  let bestWeight: number | undefined
  let previousWeights: number[] = []
  let lastSet: StrengthMarks['lastSet']
  for (const entry of entries) {
    const sets = entry.sets.flatMap((set) => set.metrics?.kind === 'strength' && (set.metrics.weightLb ?? 0) > 0 ? [{ weightLb: set.metrics.weightLb!, reps: set.metrics.reps ?? 0, warmup: isWarmup(set.comments) }] : [])
    if (sets.length === 0) continue
    if (previousWeights.length === 0) {
      previousWeights = [...new Set(sets.map((set) => set.weightLb))]
      const working = sets.filter((set) => !set.warmup)
      lastSet = (working.length ? working : sets)[0]
    }
    for (const set of sets) {
      if (set.reps <= 0) continue
      bestWeight = Math.max(bestWeight ?? 0, set.weightLb)
      repsByWeight.set(set.weightLb, [...(repsByWeight.get(set.weightLb) ?? []), set.reps])
    }
  }
  return { previousWeights, bestWeight, repsByWeight, lastSet: lastSet && { reps: lastSet.reps, weightLb: lastSet.weightLb } }
}

function numberText(value: number) {
  return Number.isInteger(value) ? String(value) : String(Math.round(value * 100) / 100)
}

export function setRecord(metrics: Metrics, marks: StrengthMarks, unit: WeightUnit = 'lb') {
  const weight = metrics.weightLb ?? 0
  const reps = metrics.reps ?? 0
  if (metrics.kind !== 'strength' || weight <= 0 || reps <= 0 || marks.bestWeight == null) return null
  const bestReps = bestRepsAtWeight(marks.repsByWeight, weight)
  const weightRecord = weight > marks.bestWeight
  const repsRecord = bestReps != null && reps > bestReps
  if (!weightRecord && !repsRecord) return null
  const values = [weightRecord && `${numberText(displayWeight(weight, unit))} ${unit}`, repsRecord && `${reps} reps`].filter(Boolean)
  const previous = [weightRecord && `${numberText(displayWeight(marks.bestWeight, unit))} ${unit}`, repsRecord && `${bestReps} reps`].filter(Boolean)
  return { weight, weightRecord, repsRecord, message: `${values.join(' / ')} · Previous best: ${previous.join(' / ')}` }
}

/** The orange value chip at the top of a ruler card. Click it to type a value. */
function ValueChip({ value, onChange, label, whole, max, autoEdit = false }: { value: number; onChange: (value: number) => void; label: string; whole: boolean; max: number; autoEdit?: boolean }) {
  const [draft, setDraft] = useState<string | null>(() => autoEdit ? numberText(value) : null)
  const commit = () => {
    if (draft == null) return
    const parsed = Number(draft.replace(',', '.'))
    if (draft.trim() !== '' && Number.isFinite(parsed)) onChange(Math.min(max, Math.max(whole ? 1 : 0, whole ? Math.round(parsed) : parsed)))
    setDraft(null)
  }
  if (draft != null) return <input
    className="ruler-chip is-editing"
    autoFocus
    inputMode={whole ? 'numeric' : 'decimal'}
    aria-label={label}
    value={draft}
    size={Math.max(1, draft.length)}
    onFocus={(event) => { const end = event.currentTarget.value.length; event.currentTarget.setSelectionRange(end, end) }}
    onChange={(event) => { if (/^\d*[.,]?\d*$/.test(event.target.value)) setDraft(event.target.value) }}
    onBlur={commit}
    onKeyDown={(event) => { if (event.key === 'Enter') commit(); if (event.key === 'Escape') { event.preventDefault(); setDraft(null) } }}
  />
  return <button type="button" className="ruler-chip" aria-label={`${label}, ${numberText(value)}. Click to type`} onClick={() => setDraft(numberText(value))}>{numberText(value)}</button>
}

/** One ruler card (reps or weight), like iOS RepsRulerPicker / WeightRulerPicker. */
function RulerCard({ value, onChange, kind, previous, best, autoEdit, unit, exerciseId, smith }: { value: number; onChange: (value: number) => void; kind: 'reps' | 'weight'; previous?: number[]; best?: number; autoEdit?: boolean; unit: WeightUnit; exerciseId?: string; smith?: boolean }) {
  const [showPresets, setShowPresets] = useState(false)
  const [showPlates, setShowPlates] = useState(false)
  const reps = kind === 'reps'
  const scrubKind = reps ? 'reps' : unit === 'kg' ? 'kilograms' : 'pounds'
  const max = scrubMaximum(scrubKind)
  const label = reps ? 'Reps' : `Weight in ${unit === 'kg' ? 'kilograms' : 'pounds'}`
  const presets = reps ? [6, 8, 10, 12, 15] : unit === 'kg' ? [1, 2.5, 5, 10, 20] : [2.5, 5, 10, 25, 45]
  const newBest = best != null && value > best && value > 0
  return <div className={`ruler-card is-${kind}`}>
    <div className="ruler-card-header">
      <ScrubbableValue kind={scrubKind} value={value} onChange={onChange}>
        <ValueChip value={value} onChange={onChange} label={label} whole={reps} max={max} autoEdit={autoEdit} />
      </ScrubbableValue>
      <span className="ruler-card-unit">{reps ? 'reps' : unit}</span>
      <span className="ruler-card-spacer" />
      {newBest && !showPresets && <span className="ruler-new-best"><AppIcon name="trophy" size={13} />New best</span>}
      {!reps && <button type="button" className="ruler-plates-button" onClick={() => setShowPlates(true)}>Plates</button>}
      {showPresets && <span className="ruler-presets">
        {presets.map((preset) => <button type="button" key={preset} className={reps && value === preset ? 'is-selected' : ''} onClick={() => onChange(reps ? preset : Math.min(max, value + preset))} aria-label={reps ? `${preset} reps` : `Add ${preset} ${unit}`}>{reps ? preset : `+${preset}`}</button>)}
      </span>}
      <button type="button" className="session-icon-button" onClick={() => setShowPresets((shown) => !shown)} aria-label={showPresets ? 'Hide shortcuts' : reps ? 'Show rep shortcuts' : 'Show weight increments'} aria-expanded={showPresets}>{showPresets ? <AppIcon name="close" size={17} /> : <AppIcon name="more" size={18} />}</button>
    </div>
    <ValueRuler value={value} onChange={onChange} min={scrubMinimum(scrubKind)} max={max} spacing={reps ? 15 : 10} label={label} unit={reps ? 'reps' : unit} previous={previous} best={best} preferMajor={!reps} />
    {showPlates && <PlateEditor pounds={poundsFromDisplay(value, unit)} unit={unit} exerciseId={exerciseId} smith={smith} onApply={pounds => onChange(displayWeight(pounds, unit))} onClose={() => setShowPlates(false)} />}
  </div>
}

export type SetRowProps = {
  set: DraftSet
  exerciseId?: string
  exerciseType?: string
  index: number
  kind: MetricsKind
  expanded: boolean
  marks: StrengthMarks
  onToggle: (expanded: boolean, focus?: 'reps' | 'weight') => void
  focus?: 'reps' | 'weight'
  onChange: (change: (set: DraftSet) => DraftSet) => void
  onCopy: () => void
  onRemove: () => void
  reorderHandle?: ReactNode
  onMoveUp?: () => void
  onMoveDown?: () => void
}

/** A set: a collapsed "10 @ 100 lb" row that opens into reps and weight rulers, as in the iOS app. */
export function SetRowView({ set, exerciseId, exerciseType, index, kind, expanded, marks, onToggle, focus, onChange, onCopy, onRemove, reorderHandle, onMoveUp, onMoveDown }: SetRowProps) {
  const unit = useWeightUnit()
  const row = useRef<HTMLDivElement>(null)
  const [running, setRunning] = useState<{ started: number; seconds: number } | null>(null)
  const [timerNow, setTimerNow] = useState(Date.now)
  const timerChange = useRef(onChange)
  useLayoutEffect(() => { timerChange.current = onChange })
  useEffect(() => {
    if (!running) return
    const tick = () => {
      const now = Date.now()
      setTimerNow(now)
      const elapsed = Math.min(86399, running.seconds + Math.floor((now - running.started) / 1000))
      timerChange.current(current => ({ ...current, metrics: current.metrics.kind === 'holds'
        ? { ...current.metrics, durationSeconds: elapsed }
        : { ...current.metrics, durationMinutes: elapsed / 60 } }))
    }
    const interval = window.setInterval(tick, 1000)
    return () => window.clearInterval(interval)
  }, [running])
  useLayoutEffect(() => {
    const sheet = row.current?.closest('dialog')
    if (!expanded || !sheet?.open || !row.current) return
    const bounds = row.current.getBoundingClientRect()
    const viewport = sheet.getBoundingClientRect()
    const top = bounds.top - viewport.top - 12
    const bottom = bounds.bottom - viewport.bottom + 12
    if (top < 0) sheet.scrollTop += top
    else if (bottom > 0) sheet.scrollTop += Math.min(top, bottom)
  }, [expanded])
  const metrics = set.metrics
  const strength = kind === 'strength'
  const empty = !hasWork(metrics)
  const showsNote = set.showsNote ?? Boolean(set.notes)
  const patch = (values: Partial<Metrics>) => onChange((current) => ({ ...current, metrics: { ...current.metrics, ...values } }))
  const weight = metrics.weightLb ?? 0
  const repsAtWeight = marks.repsByWeight.get(weight) ?? []
  const bestReps = strength ? bestRepsAtWeight(marks.repsByWeight, weight) : undefined
  const suggestion = strength && empty && marks.lastSet ? marks.lastSet : undefined
  const startTimer = () => {
    const seconds = kind === 'holds' ? metrics.durationSeconds ?? 0 : Math.round((metrics.durationMinutes ?? 0) * 60)
    const now = Date.now()
    setTimerNow(now)
    setRunning({ started: now, seconds })
    onToggle(false)
  }
  const stopTimer = () => {
    if (!running) return
    const elapsed = Math.min(86399, running.seconds + Math.floor((Date.now() - running.started) / 1000))
    onChange(current => ({ ...current, metrics: current.metrics.kind === 'holds'
      ? { ...current.metrics, durationSeconds: elapsed }
      : { ...current.metrics, durationMinutes: elapsed / 60 } }))
    setRunning(null)
  }
  const timerSeconds = running ? Math.min(86399, running.seconds + Math.floor((timerNow - running.started) / 1000)) : 0
  const record = setRecord(metrics, marks, unit)
  const displayedWeight = displayWeight(weight, unit)
  const weightScrub = unit === 'kg' ? 'kilograms' : 'pounds'
  return <div ref={row} className={`session-set-row ${expanded ? 'is-expanded' : ''} ${empty ? 'is-empty' : ''}`}>
    <div className="session-set-header">
      <button type="button" className="session-set-toggle" onClick={() => running ? stopTimer() : onToggle(!expanded)} aria-expanded={expanded} aria-label={`Set ${index + 1}${empty ? '' : `, ${setSummary(metrics, unit)}`}`}>
        <AppIcon name="sfChevronDown" size={18} />
      </button>
      {expanded || (empty && !running)
        ? <button type="button" className="session-set-title" onClick={() => onToggle(!expanded)} tabIndex={-1}>Set {index + 1}</button>
        : strength
          ? <span className="session-set-summary">
            <ScrubbableValue kind="reps" value={Math.max(1, metrics.reps ?? 0)} onChange={(reps) => patch({ reps })}>
              <button type="button" className="ruler-chip" onClick={() => onToggle(true, 'reps')} aria-label={`Edit reps, ${metrics.reps ?? 0}`}>{metrics.reps ?? 0}</button>
            </ScrubbableValue>
            <span>@</span>
            <ScrubbableValue kind={weightScrub} value={displayedWeight} onChange={(value) => patch({ weightLb: poundsFromDisplay(value, unit) })}>
              <button type="button" className="ruler-chip" onClick={() => onToggle(true, 'weight')} aria-label={`Edit weight, ${numberText(displayedWeight)} ${unit}`}>{numberText(displayedWeight)}</button>
            </ScrubbableValue>
            <span>{unit}</span>
            {record && <span className="session-set-record" role="img" aria-label="Personal record"><AppIcon name="trophy" size={19} /></span>}
          </span>
          : <span className="session-set-summary timed-set-summary">
            <ScrubbableValue kind={kind === 'holds' ? 'seconds' : 'minutes'} value={kind === 'holds' ? metrics.durationSeconds ?? 0 : (metrics.durationMinutes ?? 0) * 60} enabled={!running} onChange={value => patch(kind === 'holds' ? { durationSeconds: Math.round(value) } : { durationMinutes: value / 60 })}>
              <button type="button" className="ruler-chip" onClick={() => running ? stopTimer() : onToggle(true)} aria-label={running ? 'Stop timer' : 'Edit time'}>{running ? `${Math.floor(timerSeconds / 60)}:${String(timerSeconds % 60).padStart(2, '0')}` : kind === 'holds' ? `${metrics.durationSeconds ?? 0}s` : `${numberText(metrics.durationMinutes ?? 0)} min`}</button>
            </ScrubbableValue>
            <span>@</span><ScrubbableValue kind={kind === 'cardio' ? 'miles' : 'percent'} value={kind === 'cardio' ? metrics.distanceMiles ?? 0 : kind === 'holds' ? metrics.quality ?? 100 : metrics.effort ?? 0} onChange={value => patch(kind === 'cardio' ? { distanceMiles: value } : kind === 'holds' ? { quality: value } : { effort: value })}><button type="button" className="ruler-chip" onClick={() => onToggle(true)}>{kind === 'cardio' ? `${numberText(metrics.distanceMiles ?? 0)} mi` : `${kind === 'holds' ? metrics.quality ?? 100 : metrics.effort ?? 0}%`}</button></ScrubbableValue>
            {kind === 'holds' && (metrics.weightLb ?? 0) > 0 && <span>+ {numberText(displayWeight(metrics.weightLb ?? 0, unit))} {unit}</span>}
            {running && <button type="button" className="timed-set-stop" onClick={stopTimer}>Stop</button>}
          </span>}
      {suggestion && <button type="button" className="session-set-suggestion" onClick={() => {
        trackEvent(ANALYTICS_EVENTS.setSuggestionAccepted, { source: 'history', kind })
        patch({ reps: suggestion.reps, weightLb: suggestion.weightLb })
        onToggle(true)
      }}>Last: {suggestion.reps} @ {numberText(displayWeight(suggestion.weightLb, unit))} {unit}</button>}
      <div className="session-set-actions">
        {expanded && reorderHandle}
        <button type="button" className="session-icon-button is-strong" onClick={onCopy} aria-label={`Duplicate set ${index + 1}`}><AppIcon name="sfCopyFill" size={21} /></button>
        <button type="button" className="session-icon-button is-strong" onClick={onRemove} aria-label={`Delete set ${index + 1}`}><AppIcon name="sfDeleteLeftFill" size={23} /></button>
        {expanded && <details className="session-set-menu" onClick={event => {
          if (!(event.target as Element).closest('button')) return
          event.currentTarget.open = false
          event.currentTarget.querySelector('summary')?.focus()
        }}>
          <summary className="session-icon-button" aria-label={`Actions for set ${index + 1}`}><AppIcon name="more" /></summary>
          <div className="session-set-menu-actions">
            {onMoveUp && <button type="button" onClick={onMoveUp} aria-label={`Move set ${index + 1} up`}><AppIcon name="arrowUp" size={16} />Move up</button>}
            {onMoveDown && <button type="button" onClick={onMoveDown} aria-label={`Move set ${index + 1} down`}><AppIcon name="arrowDown" size={16} />Move down</button>}
            <button type="button" onClick={() => onChange(current => ({ ...current, showsNote: !(current.showsNote ?? Boolean(current.notes)) }))}><AppIcon name="note" size={16} />{showsNote ? 'Hide note' : 'Add note'}</button>
            <button type="button" onClick={onCopy}><AppIcon name="copy" size={16} />Duplicate set</button>
            <button type="button" className="is-danger" onClick={onRemove}><AppIcon name="backspace" size={16} />Delete set</button>
          </div>
        </details>}
      </div>
    </div>
    {expanded && (strength
      ? <>
        <RulerCard kind="reps" unit={unit} value={Math.max(1, metrics.reps ?? 0)} onChange={(reps) => patch({ reps })} previous={repsAtWeight.slice(0, 1)} best={bestReps} autoEdit={focus === 'reps'} />
        <RulerCard kind="weight" unit={unit} exerciseId={exerciseId} smith={exerciseType === 'smith'} value={displayedWeight} onChange={(value) => patch({ weightLb: poundsFromDisplay(value, unit) })} previous={marks.previousWeights.map(value => displayWeight(value, unit))} best={marks.bestWeight == null ? undefined : displayWeight(marks.bestWeight, unit)} autoEdit={focus === 'weight'} />
      </>
      : <><div className="session-set-line"><SetFields metrics={metrics} unit={unit} onStartTimer={startTimer} onChange={(next) => onChange((current) => ({ ...current, metrics: next }))} /></div>
        {kind === 'holds' && <RulerCard kind="weight" unit={unit} exerciseId={exerciseId} value={displayedWeight} onChange={value => patch({ weightLb: poundsFromDisplay(value, unit) })} />}</>)}
    {showsNote && <textarea className="session-set-note" rows={2} maxLength={SET_NOTE_MAX_LENGTH} placeholder="Add a note" aria-label={`Note for set ${index + 1}`} value={set.notes ?? ''} onChange={(event) => onChange((current) => ({ ...current, notes: event.target.value }))} />}
  </div>
}
