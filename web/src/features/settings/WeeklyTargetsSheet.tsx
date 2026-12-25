import { AppIcon } from '../../components/icons/AppIcon'
import { useState } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { SettingsModal } from './SettingsModal'

type MuscleGoal = {
  categoryId: string
  name: string
  description?: string
  targetSets: number
  isCustom?: boolean
}

export function WeeklyTargetsSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const remoteGoals = useQuery(anyApi.goals.muscleGoals, open ? {} : 'skip') as MuscleGoal[] | undefined

  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="Weekly targets"
      description="Sets per muscle group each week. Changes appear on Home and in your workout after saving."
      maxWidth="max-w-xl"
    >
      {remoteGoals === undefined ? (
        <div className="grid gap-2">
          {[1, 2, 3, 4].map(i => (
            <div key={i} className="h-16 animate-pulse rounded-2xl bg-muted/60" />
          ))}
        </div>
      ) : remoteGoals.length === 0 ? (
        <p className="text-center text-sm text-muted-foreground">No muscle categories found.</p>
      ) : (
        <WeeklyTargetsForm key={remoteGoals.length} goals={remoteGoals} onClose={onClose} />
      )}
    </SettingsModal>
  )
}

function WeeklyTargetsForm({
  goals,
}: {
  goals: MuscleGoal[]
  onClose: () => void
}) {
  const saveGoals = useMutation(anyApi.goals.setMuscleGoals)
  const [targets, setTargets] = useState<Record<string, number>>(() => {
    const map: Record<string, number> = {}
    for (const g of goals) {
      map[g.categoryId] = g.targetSets
    }
    return map
  })
  const [busy, setBusy] = useState(false)
  const [saved, setSaved] = useState(false)
  const [error, setError] = useState('')

  function changeTarget(categoryId: string, delta: number) {
    setTargets(prev => {
      const current = prev[categoryId] ?? 0
      const updated = Math.min(40, Math.max(0, current + delta))
      return { ...prev, [categoryId]: updated }
    })
    setSaved(false)
  }

  async function handleSave() {
    if (busy) return
    setBusy(true)
    setError('')
    try {
      const payload = goals.map(g => ({
        categoryId: g.categoryId,
        targetSets: targets[g.categoryId] ?? g.targetSets,
      }))
      await saveGoals({ goals: payload })
      setSaved(true)
      setTimeout(() => setSaved(false), 2500)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not save weekly targets.')
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="grid gap-5">
      {error && (
        <div role="alert" className="rounded-xl border border-destructive/20 bg-destructive/10 p-3 text-xs text-destructive">
          {error}
        </div>
      )}

      <div className="grid divide-y divide-border/60 rounded-2xl border border-border bg-card">
        {goals.map(goal => {
          const count = targets[goal.categoryId] ?? goal.targetSets
          return (
            <div key={goal.categoryId} className="flex items-center justify-between gap-4 p-3.5 sm:p-4">
              <div className="grid gap-0.5">
                <span className="text-sm font-semibold text-foreground">
                  {goal.name}
                </span>
                {goal.description && (
                  <span className="text-xs text-muted-foreground line-clamp-1">
                    {goal.description}
                  </span>
                )}
              </div>

              <div className="flex items-center gap-3">
                <span className="w-16 text-right font-mono text-sm font-semibold tabular-nums text-foreground">
                  {count} {count === 1 ? 'set' : 'sets'}
                </span>
                <div className="inline-flex items-center rounded-full border border-border bg-muted/30 p-0.5">
                  <button
                    type="button"
                    aria-label={`Decrease ${goal.name} target`}
                    disabled={count <= 0 || busy}
                    onClick={() => changeTarget(goal.categoryId, -1)}
                    className="flex size-7 items-center justify-center rounded-full text-foreground transition hover:bg-card active:scale-95 disabled:opacity-40"
                  >
                    <AppIcon name="minus" size={14} />
                  </button>
                  <button
                    type="button"
                    aria-label={`Increase ${goal.name} target`}
                    disabled={count >= 40 || busy}
                    onClick={() => changeTarget(goal.categoryId, 1)}
                    className="flex size-7 items-center justify-center rounded-full text-foreground transition hover:bg-card active:scale-95 disabled:opacity-40"
                  >
                    <AppIcon name="plus" size={14} />
                  </button>
                </div>
              </div>
            </div>
          )
        })}
      </div>

      <div className="flex items-center justify-between pt-2">
        <p className="text-xs text-muted-foreground">
          Target 0–40 weekly hard sets for optimal progressive overload.
        </p>
        <button
          type="button"
          disabled={busy}
          onClick={() => void handleSave()}
          className="inline-flex shrink-0 items-center gap-1.5 rounded-full bg-primary px-5 py-2 text-xs font-semibold text-primary-foreground shadow-xs transition hover:opacity-90 disabled:opacity-50"
        >
          {saved ? (
            <>
              <AppIcon name="check" size={14} /> Saved
            </>
          ) : busy ? (
            'Saving…'
          ) : (
            'Save targets'
          )}
        </button>
      </div>
    </div>
  )
}
