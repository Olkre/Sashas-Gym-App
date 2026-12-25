import { useState } from 'react'
import { SettingsModal } from './SettingsModal'

export function OneRepMaxSheet({
  open,
  onClose,
  unit = 'lb',
}: {
  open: boolean
  onClose: () => void
  unit?: 'lb' | 'kg'
}) {
  const [weight, setWeight] = useState<string>('225')
  const [reps, setReps] = useState<string>('5')

  const w = parseFloat(weight) || 0
  const r = parseInt(reps, 10) || 0

  // Epley formula: 1RM = weight * (1 + reps / 30)
  const oneRepMax = w > 0 && r > 0 ? (r === 1 ? w : w * (1 + r / 30)) : 0

  const step = unit === 'lb' ? 5 : 2.5
  function roundToPlates(val: number) {
    return Math.round(val / step) * step
  }

  const repList = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]

  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="1RM calculator"
      description="Estimate your one-rep max or loadable weights for 1–12 reps."
      maxWidth="max-w-lg"
    >
      <div className="grid gap-6">
        {/* Input Card */}
        <div className="grid grid-cols-2 gap-3.5 rounded-2xl border border-border bg-muted/20 p-4">
          <div className="grid gap-1.5">
            <label htmlFor="calc-weight" className="text-xs font-semibold text-muted-foreground">
              Weight lifted ({unit})
            </label>
            <input
              id="calc-weight"
              type="number"
              min={1}
              step={step}
              value={weight}
              onChange={e => setWeight(e.target.value)}
              className="w-full rounded-xl border border-border bg-card px-3 py-2 text-base font-semibold outline-hidden focus:border-ring tabular-nums"
            />
          </div>

          <div className="grid gap-1.5">
            <label htmlFor="calc-reps" className="text-xs font-semibold text-muted-foreground">
              Reps completed
            </label>
            <input
              id="calc-reps"
              type="number"
              min={1}
              max={30}
              value={reps}
              onChange={e => setReps(e.target.value)}
              className="w-full rounded-xl border border-border bg-card px-3 py-2 text-base font-semibold outline-hidden focus:border-ring tabular-nums"
            />
          </div>
        </div>

        {/* Calculated 1RM hero */}
        <div className="flex flex-col items-center justify-center rounded-2xl border border-border bg-card p-5 text-center shadow-xs">
          <span className="text-xs font-semibold uppercase tracking-wider text-muted-foreground">
            Estimated 1RM
          </span>
          <div className="mt-1 flex items-baseline gap-1 font-mono text-3xl font-bold tracking-tight text-foreground tabular-nums">
            <span>{oneRepMax > 0 ? Math.round(oneRepMax) : '—'}</span>
            <span className="text-sm font-medium text-muted-foreground">{unit}</span>
          </div>
          {oneRepMax > 0 && (
            <span className="mt-1 text-xs text-muted-foreground">
              Nearest plates: {roundToPlates(oneRepMax)} {unit}
            </span>
          )}
        </div>

        {/* Reps table */}
        {oneRepMax > 0 && (
          <div className="grid gap-2">
            <span className="px-1 text-xs font-semibold tracking-tight text-muted-foreground">
              Estimated rep maxes (Epley)
            </span>
            <div className="overflow-hidden rounded-2xl border border-border bg-card">
              <table className="w-full text-left text-xs">
                <thead>
                  <tr className="border-b border-border bg-muted/40 text-muted-foreground">
                    <th className="py-2.5 pl-4 pr-2 font-semibold">Reps</th>
                    <th className="px-3 py-2.5 font-semibold text-right">% of 1RM</th>
                    <th className="py-2.5 pl-2 pr-4 font-semibold text-right">Target weight</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border/60">
                  {repList.map(rep => {
                    const estWeight = rep === 1 ? oneRepMax : oneRepMax / (1 + rep / 30)
                    const percent = Math.round((estWeight / oneRepMax) * 1000) / 10
                    const plates = roundToPlates(estWeight)
                    const isInputRep = rep === r
                    return (
                      <tr
                        key={rep}
                        className={`transition ${isInputRep ? 'bg-primary/10 font-semibold' : 'hover:bg-muted/30'}`}
                      >
                        <td className="py-2 pl-4 pr-2 text-foreground font-medium">
                          {rep} {rep === 1 ? 'rep' : 'reps'}
                          {isInputRep && (
                            <span className="ml-1.5 rounded-full bg-primary/20 px-1.5 py-0.5 text-[10px] text-primary">
                              tested
                            </span>
                          )}
                        </td>
                        <td className="px-3 py-2 text-right font-mono text-muted-foreground tabular-nums">
                          {percent}%
                        </td>
                        <td className="py-2 pl-2 pr-4 text-right font-mono text-foreground font-semibold tabular-nums">
                          {plates} {unit}
                        </td>
                      </tr>
                    )
                  })}
                </tbody>
              </table>
            </div>
          </div>
        )}
      </div>
    </SettingsModal>
  )
}
