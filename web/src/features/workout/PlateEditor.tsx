import { useLayoutEffect, useRef, useState } from 'react'
import { barSizes, initialPlates, maxWeight, plateSizes, plateTotal, preferredBar, savePreferredBar } from './plate-load'
import { poundsFromDisplay, weightText, type WeightUnit } from './weight-unit'

export function PlateEditor({ pounds, unit, exerciseId, smith, onApply, onClose }: {
  pounds: number; unit: WeightUnit; exerciseId?: string; smith?: boolean
  onApply: (pounds: number) => void; onClose: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [bar, setBar] = useState(() => preferredBar(unit, exerciseId, smith))
  const [pairs, setPairs] = useState(() => initialPlates(pounds, unit, preferredBar(unit, exerciseId, smith)))
  const [history, setHistory] = useState<number[][]>([])
  const [barOpen, setBarOpen] = useState(false)
  const [customBar, setCustomBar] = useState('')
  const total = plateTotal(bar, pairs)
  const limit = maxWeight(unit)
  useLayoutEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => { if (element?.open) element.close() }
  }, [])
  function changePairs(next: number[]) { setHistory(items => [...items, pairs]); setPairs(next) }
  function chooseBar(value: number) {
    if (!Number.isFinite(value) || value < 0 || value + 2 * pairs.reduce((a, b) => a + b, 0) > limit) return
    setBar(Math.round(value * 100) / 100)
    setBarOpen(false)
  }
  function apply() {
    savePreferredBar(bar, unit, exerciseId)
    onApply(poundsFromDisplay(total, unit))
    onClose()
  }
  return <dialog ref={dialog} className="plate-editor" aria-labelledby="plate-editor-title" onCancel={event => { event.preventDefault(); onClose() }}>
    <header><div><h2 id="plate-editor-title">Plates</h2><p>Add plates to both sides of the bar</p></div><button type="button" className="session-icon-button" onClick={onClose} aria-label="Close plates">×</button></header>
    <div className="plate-total"><strong>{weightText(total)}</strong> <span>{unit}</span></div>
    <div className="plate-barbell" aria-label={`Bar ${weightText(bar)} ${unit}, ${pairs.length} plate pairs`}>
      <div className="plate-barbell-shaft" />
      <div className="plate-barbell-side is-left">{pairs.map((size, index) => <button type="button" key={index} className="plate-barbell-plate" onClick={() => changePairs(pairs.filter((_, i) => i !== index))} aria-label={`Remove ${size} ${unit} plate pair`}><span>{size}</span></button>)}</div>
      <button type="button" className="plate-barbell-center" onClick={() => setBarOpen(!barOpen)} aria-expanded={barOpen}>Bar · {weightText(bar)} {unit}</button>
      <div className="plate-barbell-side">{pairs.map((size, index) => <button type="button" key={index} className="plate-barbell-plate" onClick={() => changePairs(pairs.filter((_, i) => i !== index))} aria-label={`Remove ${size} ${unit} plate pair`}><span>{size}</span></button>)}</div>
    </div>
    {barOpen && <div className="plate-bar-options"><strong>Bar weight</strong><div>{barSizes(unit).map(size => <button type="button" key={size} aria-pressed={Math.abs(size - bar) < .001} disabled={size + total - bar > limit} onClick={() => chooseBar(size)}>{size === 0 ? 'No bar' : `${size} ${unit}`}</button>)}</div>
      <label>Custom bar <input type="number" min="0" max={Math.max(0, limit - (total - bar))} step="0.01" inputMode="decimal" value={customBar} onChange={event => setCustomBar(event.target.value)} placeholder={unit} /></label><button type="button" disabled={!customBar.trim() || !Number.isFinite(Number(customBar)) || Number(customBar) < 0 || Number(customBar) + total - bar > limit} onClick={() => chooseBar(Number(customBar))}>Set bar</button></div>}
    <div className="plate-picker" aria-label="Add plate pairs">{plateSizes(unit).map(size => <button type="button" key={size} disabled={total + 2 * size > limit + 1e-6} onClick={() => changePairs([...pairs, size])}><strong>{size}</strong><span>{unit} × 2</span></button>)}</div>
    <div className="plate-actions"><button type="button" disabled={!history.length} onClick={() => { setPairs(history[history.length - 1]); setHistory(history.slice(0, -1)) }}>Undo</button><button type="button" disabled={!pairs.length} onClick={() => changePairs([])}>Clear</button><button type="button" className="is-primary" onClick={apply}>Use {weightText(total)} {unit}</button></div>
  </dialog>
}
