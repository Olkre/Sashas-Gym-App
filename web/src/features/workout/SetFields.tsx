import { useState } from 'react'
import type { Metrics } from '../sessions/workout-session'
import { displayWeight, poundsFromDisplay, type WeightUnit } from './weight-unit'
import { scrubMaximum, type ScrubKind } from './SetValueScrub'
import { ScrubbableValue } from './SetValueScrubber'

function NumberField({
  value,
  onChange,
  unit,
  label,
  whole = false,
  scrubKind,
  limit,
}: {
  value: number | undefined
  onChange: (value: number) => void
  unit: string
  label: string
  whole?: boolean
  scrubKind: ScrubKind
  limit?: number
}) {
  const [text, setText] = useState(() => (value ? String(value) : ''))
  const [focused, setFocused] = useState(false)
  const display = value ? String(Math.round(value * 100) / 100) : ''
  const shown = focused ? text : display
  const scale = scrubKind === 'minutes' ? 60 : 1
  const max = Math.min(limit ?? Infinity, scrubMaximum(scrubKind) / scale)
  return (
    <ScrubbableValue
      kind={scrubKind}
      value={(value ?? 0) * scale}
      enabled={!focused}
      onChange={(next) => onChange(Math.min(max, next / scale))}
    >
      <label className="set-field">
        <input
          type="text"
          inputMode={whole ? 'numeric' : 'decimal'}
          aria-label={label}
          placeholder="0"
          value={shown}
          onFocus={(event) => { setText(display); setFocused(true); event.currentTarget.select() }}
          onBlur={() => setFocused(false)}
          onChange={(event) => {
            const next = event.target.value.replace(',', '.')
            if (!/^\d*\.?\d*$/.test(next)) return
            if (whole && next.includes('.')) return
            const parsed = next === '' || next === '.' ? 0 : Number(next)
            setText(parsed > max ? String(Math.round(max * 100) / 100) : next)
            onChange(Math.min(max, parsed))
          }}
        />
        <span>{unit}</span>
      </label>
    </ScrubbableValue>
  )
}

export function SetFields({ metrics, unit, onChange, onStartTimer }: { metrics: Metrics; unit: WeightUnit; onChange: (metrics: Metrics) => void; onStartTimer: () => void }) {
  const patch = (values: Partial<Metrics>) => onChange({ ...metrics, ...values })
  const distance = metrics.kind === 'cardio'
  const load = distance ? 'distanceMiles' : metrics.kind === 'holds' ? 'quality' : 'effort'
  const slider = <input type="range" aria-label={distance ? 'Distance in miles' : load === 'quality' ? 'Quality percentage' : 'Effort percentage'}
    min={0} max={distance ? 26.2 : 100} step={distance ? 0.1 : 1} value={metrics[load] ?? 0}
    onChange={event => patch({ [load]: event.target.valueAsNumber })} />
  const seconds = metrics.kind === 'holds' ? metrics.durationSeconds ?? 0 : Math.round((metrics.durationMinutes ?? 0) * 60)
  const time = <div className="timed-set-time">
    <div className="timed-set-time-header"><strong>Time</strong><button type="button" onClick={onStartTimer}>▶ Start</button></div>
    <div className="timed-set-inputs">
      <NumberField label="Minutes" unit="min" whole scrubKind="minutes" limit={1439} value={Math.floor(seconds / 60)} onChange={minutes => {
        const total = Math.min(86399, minutes * 60 + seconds % 60)
        if (metrics.kind === 'holds') patch({ durationSeconds: total })
        else patch({ durationMinutes: total / 60 })
      }} />
      <NumberField label="Seconds" unit="sec" whole scrubKind="seconds" limit={59} value={seconds % 60} onChange={remainder => {
        const total = Math.floor(seconds / 60) * 60 + remainder
        if (metrics.kind === 'holds') patch({ durationSeconds: total })
        else patch({ durationMinutes: total / 60 })
      }} />
    </div>
  </div>
  if (metrics.kind === 'holds') return <>
    {time}
    <NumberField label="Quality" unit="%" whole scrubKind="percent" value={metrics.quality} onChange={(quality) => patch({ quality })} />
    {slider}
  </>
  if (metrics.kind === 'cardio') return <>
    {time}
    <NumberField label="Miles" unit="mi" scrubKind="miles" value={metrics.distanceMiles} onChange={(distanceMiles) => patch({ distanceMiles })} />
    {slider}
  </>
  if (metrics.kind === 'activity') return <>
    {time}
    <NumberField label="Effort" unit="%" whole scrubKind="percent" value={metrics.effort} onChange={(effort) => patch({ effort })} />
    {slider}
  </>
  return <>
    <NumberField label={`Weight in ${unit === 'kg' ? 'kilograms' : 'pounds'}`} unit={unit} scrubKind={unit === 'kg' ? 'kilograms' : 'pounds'} value={displayWeight(metrics.weightLb ?? 0, unit)} onChange={(value) => patch({ weightLb: poundsFromDisplay(value, unit) })} />
    <NumberField label="Reps" unit="reps" whole scrubKind="reps" value={metrics.reps} onChange={(reps) => patch({ reps })} />
  </>
}
