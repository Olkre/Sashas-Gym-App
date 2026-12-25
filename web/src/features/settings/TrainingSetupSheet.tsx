import { useEffect, useState, type FormEvent } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { SettingsModal } from './SettingsModal'
import { Check } from 'lucide-react'
import { cn } from '../../lib/utils'
import { readHeightUnit, writeHeightUnit } from './SettingControlCard'

type SetupAnswers = {
  goal?: string
  experience?: string
  days?: string
  equipment?: string
  favorites?: string
  weightLb?: string
  heightCm?: string
}

type TrainingSetupData = {
  pending: boolean
  answers: SetupAnswers
}

export function TrainingSetupSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const data = useQuery(anyApi.coachMemory.trainingSetup, open ? {} : 'skip') as TrainingSetupData | null | undefined

  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="Training setup"
      description="Tell Coach about your background, available equipment, and preferences."
      maxWidth="max-w-xl"
    >
      {data === undefined ? (
        <div className="grid gap-3">
          {[1, 2, 3].map(i => (
            <div key={i} className="h-14 animate-pulse rounded-2xl bg-muted/60" />
          ))}
        </div>
      ) : (
        <TrainingSetupForm
          key={JSON.stringify(data?.answers ?? {})}
          initialAnswers={data?.answers ?? {}}
          onClose={onClose}
        />
      )}
    </SettingsModal>
  )
}

function TrainingSetupForm({
  initialAnswers,
  onClose,
}: {
  initialAnswers: SetupAnswers
  onClose: () => void
}) {
  const saveSetup = useMutation(anyApi.coachMemory.saveTrainingSetup)
  const [answers, setAnswers] = useState<SetupAnswers>(initialAnswers)
  const [heightUnit, setHeightUnit] = useState<'in' | 'cm'>(readHeightUnit)
  const [heightDraft, setHeightDraft] = useState<string>(() => {
    const cm = Number(initialAnswers.heightCm)
    if (!initialAnswers.heightCm || !Number.isFinite(cm)) return ''
    return readHeightUnit() === 'in' ? String(Math.round((cm / 2.54) * 10) / 10) : initialAnswers.heightCm
  })
  const [busy, setBusy] = useState(false)
  const [saved, setSaved] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => {
    const onHeightUnitChanged = (event: Event) => {
      const next = (event as CustomEvent<string>).detail
      if (next !== 'in' && next !== 'cm') return
      setHeightUnit(next)
      setHeightDraft((prev) => {
        const cm = Number(answers.heightCm)
        if (!Number.isFinite(cm) || cm <= 0) return prev
        return next === 'in' ? String(Math.round((cm / 2.54) * 10) / 10) : String(Math.round(cm * 10) / 10)
      })
    }
    window.addEventListener('FastGym.heightUnitChanged', onHeightUnitChanged)
    return () => window.removeEventListener('FastGym.heightUnitChanged', onHeightUnitChanged)
  }, [answers.heightCm])

  function switchHeightUnit(next: 'in' | 'cm') {
    if (next === heightUnit) return
    const currentNum = Number(heightDraft)
    if (heightDraft.trim() && Number.isFinite(currentNum) && currentNum > 0) {
      const cm = heightUnit === 'in' ? currentNum * 2.54 : currentNum
      const converted = next === 'in' ? Math.round((cm / 2.54) * 10) / 10 : Math.round(cm * 10) / 10
      setHeightDraft(String(converted))
      setAnswers((prev) => ({ ...prev, heightCm: String(Math.round(cm * 100) / 100) }))
    }
    setHeightUnit(next)
    writeHeightUnit(next)
  }

  function updateField(key: keyof SetupAnswers, value: string) {
    setAnswers(prev => ({ ...prev, [key]: value }))
    setSaved(false)
  }

  async function handleSave(e: FormEvent) {
    e.preventDefault()
    if (busy) return
    setBusy(true)
    setError('')
    try {
      await saveSetup({ answers })
      setSaved(true)
      setTimeout(() => setSaved(false), 2500)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not save training setup.')
    } finally {
      setBusy(false)
    }
  }

  return (
    <form onSubmit={handleSave} className="grid gap-4">
      {error && (
        <div role="alert" className="rounded-xl border border-destructive/20 bg-destructive/10 p-3 text-xs text-destructive">
          {error}
        </div>
      )}

      <div className="grid gap-1.5">
        <label htmlFor="setup-goal" className="text-xs font-semibold text-foreground">
          Primary training goal
        </label>
        <input
          id="setup-goal"
          type="text"
          placeholder="e.g. Hypertrophy (build muscle) or powerlifting"
          value={answers.goal ?? ''}
          onChange={e => updateField('goal', e.target.value)}
          className="w-full rounded-xl border border-border bg-card px-3 py-2 text-sm outline-hidden focus:border-ring"
        />
      </div>

      <div className="grid gap-1.5">
        <label htmlFor="setup-experience" className="text-xs font-semibold text-foreground">
          Training experience
        </label>
        <select
          id="setup-experience"
          value={answers.experience ?? ''}
          onChange={e => updateField('experience', e.target.value)}
          className="w-full rounded-xl border border-border bg-card px-3 py-2 text-sm outline-hidden focus:border-ring"
        >
          <option value="">Select experience level</option>
          <option value="Beginner (< 1 year)">Beginner (&lt; 1 year)</option>
          <option value="Intermediate (1–3 years)">Intermediate (1–3 years)</option>
          <option value="Advanced (3+ years)">Advanced (3+ years)</option>
        </select>
      </div>

      <div className="grid gap-1.5">
        <label htmlFor="setup-days" className="text-xs font-semibold text-foreground">
          Training days per week (1–7)
        </label>
        <input
          id="setup-days"
          type="number"
          min={1}
          max={7}
          placeholder="e.g. 4"
          value={answers.days ?? ''}
          onChange={e => updateField('days', e.target.value)}
          className="w-full rounded-xl border border-border bg-card px-3 py-2 text-sm outline-hidden focus:border-ring"
        />
      </div>

      <div className="grid gap-1.5">
        <label htmlFor="setup-equipment" className="text-xs font-semibold text-foreground">
          Available equipment
        </label>
        <input
          id="setup-equipment"
          type="text"
          placeholder="e.g. Commercial gym with barbells, cables, and machines"
          value={answers.equipment ?? ''}
          onChange={e => updateField('equipment', e.target.value)}
          className="w-full rounded-xl border border-border bg-card px-3 py-2 text-sm outline-hidden focus:border-ring"
        />
      </div>

      <div className="grid gap-1.5">
        <label htmlFor="setup-favorites" className="text-xs font-semibold text-foreground">
          Favorite exercises
        </label>
        <input
          id="setup-favorites"
          type="text"
          placeholder="e.g. Incline dumbbell press, Barbell squat, RDL"
          value={answers.favorites ?? ''}
          onChange={e => updateField('favorites', e.target.value)}
          className="w-full rounded-xl border border-border bg-card px-3 py-2 text-sm outline-hidden focus:border-ring"
        />
      </div>

      <div className="grid grid-cols-2 gap-3">
        <div className="grid gap-1.5">
          <label htmlFor="setup-weight" className="text-xs font-semibold text-foreground">
            Body weight (lb)
          </label>
          <input
            id="setup-weight"
            type="number"
            step="0.1"
            min={40}
            max={600}
            placeholder="e.g. 175"
            value={answers.weightLb ?? ''}
            onChange={e => updateField('weightLb', e.target.value)}
            className="w-full rounded-xl border border-border bg-card px-3 py-2 text-sm outline-hidden focus:border-ring"
          />
        </div>

        <div className="grid gap-1.5">
          <div className="flex items-center justify-between gap-2">
            <label htmlFor="setup-height" className="text-xs font-semibold text-foreground">
              Height ({heightUnit})
            </label>
            <div
              className="inline-flex rounded-full border border-border bg-muted/40 p-0.5 text-[11px] font-semibold"
              role="radiogroup"
              aria-label="Height unit"
            >
              {(['in', 'cm'] as const).map((opt) => (
                <button
                  key={opt}
                  type="button"
                  role="radio"
                  aria-checked={heightUnit === opt}
                  onClick={() => switchHeightUnit(opt)}
                  className={cn(
                    'rounded-full px-2 py-0.5 transition-all',
                    heightUnit === opt
                      ? 'bg-card font-bold text-foreground shadow-xs'
                      : 'text-muted-foreground hover:text-foreground',
                  )}
                >
                  {opt}
                </button>
              ))}
            </div>
          </div>
          <input
            id="setup-height"
            type="number"
            step="0.1"
            min={heightUnit === 'in' ? 39 : 100}
            max={heightUnit === 'in' ? 99 : 250}
            placeholder={heightUnit === 'in' ? 'e.g. 70' : 'e.g. 180'}
            value={heightDraft}
            onChange={e => {
              const raw = e.target.value
              setHeightDraft(raw)
              setSaved(false)
              if (!raw.trim()) {
                setAnswers(prev => ({ ...prev, heightCm: '' }))
                return
              }
              const parsed = Number(raw)
              if (Number.isFinite(parsed) && parsed > 0) {
                const cm = heightUnit === 'in' ? Math.round(parsed * 2.54 * 100) / 100 : parsed
                setAnswers(prev => ({ ...prev, heightCm: String(cm) }))
              }
            }}
            className="w-full rounded-xl border border-border bg-card px-3 py-2 text-sm outline-hidden focus:border-ring"
          />
        </div>
      </div>

      <div className="flex items-center justify-end gap-3 pt-3">
        <button
          type="button"
          onClick={onClose}
          className="rounded-full border border-border px-4 py-2 text-xs font-semibold text-muted-foreground hover:bg-muted"
        >
          Close
        </button>
        <button
          type="submit"
          disabled={busy}
          className="inline-flex items-center gap-1.5 rounded-full bg-primary px-5 py-2 text-xs font-semibold text-primary-foreground shadow-xs transition hover:opacity-90 disabled:opacity-50"
        >
          {saved ? (
            <>
              <Check className="size-3.5" /> Saved
            </>
          ) : busy ? (
            'Saving…'
          ) : (
            'Save setup'
          )}
        </button>
      </div>
    </form>
  )
}
