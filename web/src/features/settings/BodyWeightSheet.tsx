import { AppIcon } from '../../components/icons/AppIcon'
import { useMemo, useState, type FormEvent } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Scale, Trash2, TrendingDown } from 'lucide-react'
import { Button } from '../../components/ui/button'
import { Input } from '../../components/ui/input'
import { SettingsModal } from './SettingsModal'

const api = anyApi

type WeightEntry = { id: string; weightLb: number; recordedAt: number }
type WeightProgress = {
  latestWeightLb: number | null
  previousWeightLb: number | null
  changeFromStartLb: number | null
  entries: WeightEntry[]
}

type RangeKey = '30d' | '90d' | 'all'

function dayKey(ts: number) {
  const d = new Date(ts)
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

function dayStart(ts: number) {
  const d = new Date(ts)
  d.setHours(0, 0, 0, 0)
  return d.getTime()
}

function computeWeeklyBaselineChange(entries: WeightEntry[]) {
  if (entries.length === 0) return { currentBaselineLb: null as number | null, weeklyChangeLb: null as number | null }
  const byDay = new Map<string, { dayMs: number; sum: number; count: number }>()
  for (const entry of entries) {
    const key = dayKey(entry.recordedAt)
    const existing = byDay.get(key)
    if (existing) {
      existing.sum += entry.weightLb
      existing.count += 1
    } else {
      byDay.set(key, { dayMs: dayStart(entry.recordedAt), sum: entry.weightLb, count: 1 })
    }
  }
  const days = [...byDay.values()]
    .sort((a, b) => a.dayMs - b.dayMs)
    .map((d) => ({ dayMs: d.dayMs, avg: d.sum / d.count }))

  const baselines: { dayMs: number; baseline: number; count: number }[] = []
  let start = 0
  for (let i = 0; i < days.length; i += 1) {
    while (days[i].dayMs - days[start].dayMs > 6 * 86400000) start += 1
    const window = days.slice(start, i + 1)
    const baseline = window.reduce((acc, item) => acc + item.avg, 0) / window.length
    baselines.push({ dayMs: days[i].dayMs, baseline, count: window.length })
  }

  const latest = baselines[baselines.length - 1]
  if (!latest) return { currentBaselineLb: null, weeklyChangeLb: null }

  const hasBaseline = latest.count >= 3
  let weeklyChangeLb: number | null = null
  if (hasBaseline) {
    for (let i = baselines.length - 2; i >= 0; i -= 1) {
      const diffDays = Math.round((latest.dayMs - baselines[i].dayMs) / 86400000)
      if (diffDays >= 7) {
        if (diffDays <= 13 && baselines[i].count >= 3) {
          weeklyChangeLb = latest.baseline - baselines[i].baseline
        }
        break
      }
    }
  }
  return { currentBaselineLb: latest.baseline, weeklyChangeLb }
}

export function BodyWeightSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const progress = useQuery(api.home.weightProgress, open ? { limit: 180 } : 'skip') as WeightProgress | undefined
  const addWeightEntry = useMutation(api.home.addWeightEntry)
  const deleteWeightEntry = useMutation(api.home.deleteWeightEntry)

  const [range, setRange] = useState<RangeKey>('30d')
  const [todayStart] = useState(() => dayStart(Date.now()))
  const [weightInput, setWeightInput] = useState('')
  const [saving, setSaving] = useState(false)
  const [deletingId, setDeletingId] = useState<string | null>(null)
  const [error, setError] = useState('')

  const entries = useMemo(() => progress?.entries ?? [], [progress?.entries])
  const { currentBaselineLb, weeklyChangeLb } = useMemo(() => computeWeeklyBaselineChange(entries), [entries])

  const filtered = useMemo(() => {
    if (range === 'all' || entries.length === 0) return entries
    const days = range === '30d' ? 30 : 90
    const cutoff = todayStart - (days - 1) * 86400000
    return entries.filter((e) => e.recordedAt >= cutoff)
  }, [entries, range, todayStart])

  const stats = useMemo(() => {
    if (filtered.length === 0) return null
    const values = filtered.map((e) => e.weightLb)
    const min = Math.min(...values)
    const max = Math.max(...values)
    const avg = values.reduce((a, b) => a + b, 0) / values.length
    const delta = filtered.length > 1 ? filtered[filtered.length - 1].weightLb - filtered[0].weightLb : null
    return { min, max, avg, delta }
  }, [filtered])

  async function handleAdd(event: FormEvent) {
    event.preventDefault()
    const value = Number(weightInput.replace(',', '.'))
    if (!Number.isFinite(value) || value <= 0) {
      setError('Enter a valid weight in lb.')
      return
    }
    setSaving(true)
    setError('')
    try {
      await addWeightEntry({ weightLb: value, recordedAt: Date.now() })
      setWeightInput('')
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not save weight.')
    } finally {
      setSaving(false)
    }
  }

  async function handleDelete(entryId: string) {
    setDeletingId(entryId)
    setError('')
    try {
      await deleteWeightEntry({ entryId })
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not delete entry.')
    } finally {
      setDeletingId(null)
    }
  }

  const latest = progress?.latestWeightLb
  const newestFirst = useMemo(() => [...entries].reverse(), [entries])

  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="Body weight"
      description="Track weigh-ins, 7-day baseline trend, and recent entries."
    >
      <div className="grid gap-4">
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-border bg-muted/40 p-3.5">
          <div>
            <p className="text-xs font-medium text-muted-foreground">Latest weigh-in</p>
            <p className="text-2xl font-semibold tracking-tight tabular-nums">
              {latest == null ? '—' : `${latest.toFixed(1)} lb`}
            </p>
            {currentBaselineLb != null && (
              <p className="text-xs text-muted-foreground tabular-nums">
                7-day avg: {currentBaselineLb.toFixed(1)} lb
              </p>
            )}
          </div>
          {weeklyChangeLb != null && (
            <span className="inline-flex h-7 items-center gap-1 rounded-full bg-sky-500/12 px-3 text-xs font-semibold tabular-nums text-sky-700 dark:text-sky-300">
              {weeklyChangeLb > 0 ? <AppIcon name="trend" className="size-3.5" /> : <TrendingDown className="size-3.5" />}
              {weeklyChangeLb > 0 ? '+' : ''}{weeklyChangeLb.toFixed(1)} lb / wk
            </span>
          )}
        </div>

        <form className="flex gap-2" onSubmit={(e) => void handleAdd(e)}>
          <Input
            type="number"
            inputMode="decimal"
            min="1"
            step="0.1"
            placeholder="Log weight (lb)…"
            aria-label="Body weight in pounds"
            value={weightInput}
            onChange={(e) => setWeightInput(e.target.value)}
            className="flex-1"
          />
          <Button type="submit" disabled={saving || !weightInput}>
            {saving ? 'Saving…' : 'Log'}
          </Button>
        </form>
        {error && <p className="text-sm text-destructive" role="alert">{error}</p>}

        <div className="grid gap-2">
          <div className="flex items-center justify-between gap-2">
            <span className="text-xs font-semibold text-muted-foreground uppercase tracking-wide">Trend</span>
            <div className="inline-flex rounded-full border border-border bg-muted/40 p-0.5 text-xs font-semibold" role="radiogroup" aria-label="Weight range">
              {(['30d', '90d', 'all'] as const).map((key) => (
                <button
                  key={key}
                  type="button"
                  role="radio"
                  aria-checked={range === key}
                  onClick={() => setRange(key)}
                  className={`rounded-full px-2.5 py-0.5 transition-all ${range === key ? 'bg-card text-foreground shadow-xs' : 'text-muted-foreground hover:text-foreground'}`}
                >
                  {key === 'all' ? 'All' : key.toUpperCase()}
                </button>
              ))}
            </div>
          </div>

          {filtered.length === 0 ? (
            <div className="flex flex-col items-center gap-1.5 rounded-xl border border-dashed border-border py-8 text-center text-muted-foreground">
              <Scale className="size-6 opacity-60" />
              <p className="text-sm font-medium">No weigh-ins in this range</p>
            </div>
          ) : (
            <div className="grid gap-2 rounded-xl border border-border p-3">
              <div className="flex h-24 items-end gap-1" role="img" aria-label="Weight trend chart">
                {filtered.map((entry) => {
                  const span = Math.max(0.5, (stats?.max ?? entry.weightLb) - (stats?.min ?? entry.weightLb))
                  const pct = Math.round(((entry.weightLb - (stats?.min ?? entry.weightLb)) / span) * 70 + 20)
                  return (
                    <div
                      key={entry.id}
                      title={`${new Date(entry.recordedAt).toLocaleDateString()}: ${entry.weightLb.toFixed(1)} lb`}
                      className="flex-1 rounded-t bg-sky-500/80 transition-all hover:bg-sky-500"
                      style={{ height: `${pct}%`, minWidth: '3px' }}
                    />
                  )
                })}
              </div>
              {stats && (
                <div className="flex flex-wrap justify-between gap-2 border-t border-border pt-2 text-xs text-muted-foreground tabular-nums">
                  <span>Min: <strong className="text-foreground">{stats.min.toFixed(1)}</strong> lb</span>
                  <span>Avg: <strong className="text-foreground">{stats.avg.toFixed(1)}</strong> lb</span>
                  <span>Max: <strong className="text-foreground">{stats.max.toFixed(1)}</strong> lb</span>
                  {stats.delta != null && (
                    <span>Change: <strong className="text-foreground">{stats.delta > 0 ? '+' : ''}{stats.delta.toFixed(1)}</strong> lb</span>
                  )}
                </div>
              )}
            </div>
          )}
        </div>

        <div className="grid gap-2">
          <div className="flex items-center justify-between">
            <span className="text-xs font-semibold text-muted-foreground uppercase tracking-wide">History</span>
            <span className="text-xs text-muted-foreground tabular-nums">{newestFirst.length} entries</span>
          </div>
          {newestFirst.length === 0 ? (
            <p className="text-sm text-muted-foreground">No weight entries logged yet.</p>
          ) : (
            <ul className="grid max-h-60 divide-y divide-border overflow-y-auto rounded-xl border border-border">
              {newestFirst.map((entry) => (
                <li key={entry.id} className="flex items-center justify-between gap-3 px-3 py-2 text-sm">
                  <div className="grid">
                    <span className="font-semibold tabular-nums">{entry.weightLb.toFixed(1)} lb</span>
                    <span className="text-xs text-muted-foreground">
                      {new Date(entry.recordedAt).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}
                    </span>
                  </div>
                  <button
                    type="button"
                    className="rounded-lg p-1.5 text-muted-foreground transition hover:bg-destructive/10 hover:text-destructive disabled:opacity-50"
                    aria-label={`Delete ${entry.weightLb.toFixed(1)} lb entry`}
                    disabled={deletingId === entry.id}
                    onClick={() => void handleDelete(entry.id)}
                  >
                    <Trash2 className="size-4" />
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>
    </SettingsModal>
  )
}
