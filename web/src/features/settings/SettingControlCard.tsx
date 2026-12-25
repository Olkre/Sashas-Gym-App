import { AppIcon } from '../../components/icons/AppIcon'
import { useEffect, useState } from 'react'
import { Switch } from '@base-ui/react/switch'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ArrowRight, Brain, Check, CheckCircle2, ListChecks, Minus, Moon, Plus, Scale, Shield, Trash2, UserRound } from 'lucide-react'
import { appHref } from '../../app-paths'
import { useAppearance } from '../../app/appearance'
import { navigate } from '../../navigation'
import { Button } from '../../components/ui/button'
import { Input } from '../../components/ui/input'
import { cn } from '../../lib/utils'
import { BodyAnatomyPreview } from './BodyAnatomyPreview'

const api = anyApi

export type WebSettingKey =
  | 'weightUnit'
  | 'heightUnit'
  | 'darkAppearance'
  | 'bodyMapAnatomy'
  | 'privateProfile'
  | 'weeklyTarget'
  | 'trainingSetup'
  | 'coachMemory'
  | 'displayName'

export type WebSettingChange = {
  setting: WebSettingKey
  value: string
  muscle?: string
  updates?: Record<string, string>
}

type MuscleGoal = {
  categoryId: string
  name: string
  description?: string
  targetSets: number
}

export const WEB_SETTING_META: Record<
  WebSettingKey,
  {
    title: string
    subtitle: string
    section: string
    anchor: string
    options: { value: string; label: string }[]
  }
> = {
  weightUnit: {
    title: 'Weight unit',
    subtitle: 'Default units for loads and calculations',
    section: 'Settings → Preferences',
    anchor: '/settings/preferences#setting-weightUnit',
    options: [
      { value: 'lb', label: 'lb' },
      { value: 'kg', label: 'kg' },
    ],
  },
  heightUnit: {
    title: 'Height unit',
    subtitle: 'Display height in inches or centimeters',
    section: 'Settings → Preferences',
    anchor: '/settings/preferences#setting-heightUnit',
    options: [
      { value: 'in', label: 'in' },
      { value: 'cm', label: 'cm' },
    ],
  },
  darkAppearance: {
    title: 'Dark appearance',
    subtitle: 'Applies to every screen on this browser',
    section: 'Settings → Appearance',
    anchor: '/settings/preferences#setting-darkAppearance',
    options: [
      { value: 'on', label: 'On' },
      { value: 'off', label: 'Off' },
    ],
  },
  bodyMapAnatomy: {
    title: 'Body-map anatomy',
    subtitle: 'Muscle diagram appearance',
    section: 'Settings → Preferences',
    anchor: '/settings/preferences#setting-bodyMapAnatomy',
    options: [
      { value: 'male', label: 'Male' },
      { value: 'female', label: 'Female' },
    ],
  },
  privateProfile: {
    title: 'Private profile',
    subtitle: 'Hides your workouts from community activity and rankings',
    section: 'Settings → Profile',
    anchor: '/settings#setting-privateProfile',
    options: [
      { value: 'on', label: 'On' },
      { value: 'off', label: 'Off' },
    ],
  },
  weeklyTarget: {
    title: 'Weekly target',
    subtitle: 'Sets per muscle group each week',
    section: 'Settings → Training',
    anchor: '/settings/weekly-targets',
    options: [],
  },
  trainingSetup: {
    title: 'Training setup',
    subtitle: 'Goal, experience, schedule, equipment, and stats',
    section: 'Settings → Training',
    anchor: '/settings/training-setup',
    options: [],
  },
  coachMemory: {
    title: 'Coach memory',
    subtitle: 'Facts, preferences, and constraints Coach remembers',
    section: 'Settings → Training',
    anchor: '/settings/coach-memory',
    options: [],
  },
  displayName: {
    title: 'Display name',
    subtitle: 'Your name shown on your profile and leaderboard',
    section: 'Settings → Profile',
    anchor: '/settings#setting-displayName',
    options: [],
  },
}

const TRAINING_SETUP_LABELS: Record<string, string> = {
  goal: 'Primary goal',
  experience: 'Experience',
  days: 'Days / week',
  equipment: 'Equipment',
  favorites: 'Favorite exercises',
  weightLb: 'Body weight (lb)',
  heightCm: 'Height (cm)',
}

export function readHeightUnit(): 'in' | 'cm' {
  return typeof window !== 'undefined' && localStorage.getItem('FastGym.heightUnit') === 'in' ? 'in' : 'cm'
}

export function writeHeightUnit(next: 'in' | 'cm') {
  if (typeof window === 'undefined') return
  localStorage.setItem('FastGym.heightUnit', next)
  window.dispatchEvent(new CustomEvent('FastGym.heightUnitChanged', { detail: next }))
}

export function isWebSettingKey(value: string): value is WebSettingKey {
  return value in WEB_SETTING_META
}

export function readWebSettingsSnapshot(
  me?: { name?: string | null; gender?: string | null; isPrivate?: boolean | null } | null,
  trainingSetup?: Record<string, string | undefined> | null,
): Record<string, unknown> {
  const unit = typeof window !== 'undefined' && localStorage.getItem('FastGym.weightUnit') === 'kg' ? 'kg' : 'lb'
  const heightUnit = readHeightUnit()
  const dark = typeof document !== 'undefined' && document.documentElement.dataset.theme === 'dark' ? 'on' : 'off'
  return {
    weightUnit: unit,
    heightUnit,
    darkAppearance: dark,
    bodyMapAnatomy: me?.gender === 'female' ? 'female' : 'male',
    privateProfile: me?.isPrivate ? 'on' : 'off',
    ...(me?.name ? { displayName: me.name } : {}),
    ...(trainingSetup ? { trainingSetup } : {}),
  }
}

export function SettingControlCard({
  setting,
  proposedValue,
  muscle,
  updates,
  showSettingsLink = true,
  onOpenSettings,
}: {
  setting: WebSettingKey
  proposedValue?: string
  muscle?: string
  updates?: Record<string, string>
  showSettingsLink?: boolean
  onOpenSettings?: (setting: WebSettingKey) => void
}) {
  const meta = WEB_SETTING_META[setting]
  const me = useQuery(api.users.me, setting === 'bodyMapAnatomy' || setting === 'privateProfile' || setting === 'displayName' ? {} : 'skip') as
    | { name?: string | null; gender?: string | null; isPrivate?: boolean | null }
    | null
    | undefined
  const goals = useQuery(api.goals.muscleGoals, setting === 'weeklyTarget' ? {} : 'skip') as MuscleGoal[] | undefined
  const setupData = useQuery(api.coachMemory.trainingSetup, setting === 'trainingSetup' ? {} : 'skip') as
    | { answers?: Record<string, string> }
    | null
    | undefined
  const memoryData = useQuery(api.coachMemory.list, setting === 'coachMemory' ? {} : 'skip') as
    | { entries: Array<{ id: string; kind: 'reason' | 'preference' | 'constraint'; text: string }> }
    | undefined
  const updateGender = useMutation(api.users.setProfileGender)
  const setPrivacy = useMutation(api.users.setProfilePrivacy)
  const updateDisplayName = useMutation(api.users.updateDisplayName)
  const saveGoals = useMutation(api.goals.setMuscleGoals)
  const saveTrainingSetup = useMutation(api.coachMemory.saveTrainingSetup)
  const saveMemory = useMutation(api.coachMemory.save)
  const removeMemory = useMutation(api.coachMemory.remove)
  const [dark, setDark] = useAppearance()
  const [unit, setUnit] = useState<'lb' | 'kg'>(() =>
    typeof window !== 'undefined' && localStorage.getItem('FastGym.weightUnit') === 'kg' ? 'kg' : 'lb',
  )
  const [heightUnit, setHeightUnit] = useState<'in' | 'cm'>(readHeightUnit)
  const [setupDraft, setSetupDraft] = useState<Record<string, string>>(() => updates ?? {})
  const [heightInDraft, setHeightInDraft] = useState<string>(() => {
    const cm = Number(updates?.heightCm)
    return updates?.heightCm && Number.isFinite(cm) ? String(Math.round((cm / 2.54) * 10) / 10) : ''
  })
  const [nameDraft, setNameDraft] = useState(() => proposedValue ?? '')
  const [memoryKind, setMemoryKind] = useState<'reason' | 'preference' | 'constraint'>(
    updates?.kind === 'reason' || updates?.kind === 'constraint' ? updates.kind : 'preference',
  )
  const [memoryText, setMemoryText] = useState(() => updates?.text ?? '')
  const [editingMemoryId, setEditingMemoryId] = useState<string | null>(null)
  const [editingMemoryText, setEditingMemoryText] = useState('')
  const [busy, setBusy] = useState(false)
  const [applied, setApplied] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => {
    const onUnitChanged = (event: Event) => {
      const next = (event as CustomEvent<string>).detail
      if (next === 'lb' || next === 'kg') setUnit(next)
    }
    const onHeightUnitChanged = (event: Event) => {
      const next = (event as CustomEvent<string>).detail
      if (next === 'in' || next === 'cm') {
        setHeightUnit(next)
        if (next === 'in') {
          const cm = Number(setupDraft.heightCm)
          if (Number.isFinite(cm) && cm > 0) setHeightInDraft(String(Math.round((cm / 2.54) * 10) / 10))
        }
      }
    }
    window.addEventListener('FastGym.weightUnitChanged', onUnitChanged)
    window.addEventListener('FastGym.heightUnitChanged', onHeightUnitChanged)
    return () => {
      window.removeEventListener('FastGym.weightUnitChanged', onUnitChanged)
      window.removeEventListener('FastGym.heightUnitChanged', onHeightUnitChanged)
    }
  }, [setupDraft.heightCm])

  const matchedGoal =
    setting === 'weeklyTarget' && goals && muscle
      ? goals.find((g) => g.name.toLowerCase() === muscle.trim().toLowerCase()) ??
        goals.find((g) => g.name.toLowerCase().includes(muscle.trim().toLowerCase()))
      : undefined

  const currentValue =
    setting === 'weightUnit'
      ? unit
      : setting === 'heightUnit'
        ? heightUnit
        : setting === 'darkAppearance'
          ? dark
            ? 'on'
            : 'off'
        : setting === 'bodyMapAnatomy'
          ? me?.gender === 'female'
            ? 'female'
            : 'male'
          : setting === 'privateProfile'
            ? me?.isPrivate
              ? 'on'
              : 'off'
            : setting === 'displayName'
              ? me?.name ?? ''
              : setting === 'trainingSetup'
                ? JSON.stringify(setupData?.answers ?? {})
                : matchedGoal
                  ? String(matchedGoal.targetSets)
                  : ''

  async function applyValue(nextValue: string) {
    if (busy) return
    if (setting !== 'trainingSetup' && setting !== 'displayName' && nextValue === currentValue) return
    setBusy(true)
    setError('')
    try {
      if (setting === 'weightUnit' && (nextValue === 'lb' || nextValue === 'kg')) {
        setUnit(nextValue)
        localStorage.setItem('FastGym.weightUnit', nextValue)
        window.dispatchEvent(new CustomEvent('FastGym.weightUnitChanged', { detail: nextValue }))
      } else if (setting === 'heightUnit' && (nextValue === 'in' || nextValue === 'cm')) {
        setHeightUnit(nextValue)
        writeHeightUnit(nextValue)
      } else if (setting === 'darkAppearance') {
        setDark(nextValue === 'on')
      } else if (setting === 'bodyMapAnatomy' && (nextValue === 'male' || nextValue === 'female')) {
        await updateGender({ gender: nextValue })
      } else if (setting === 'privateProfile') {
        await setPrivacy({ isPrivate: nextValue === 'on' })
      } else if (setting === 'displayName') {
        const trimmedName = (nameDraft || nextValue).trim()
        if (!trimmedName) throw new Error('Enter a display name.')
        await updateDisplayName({ name: trimmedName })
      } else if (setting === 'trainingSetup') {
        const merged = { ...(setupData?.answers ?? {}), ...setupDraft }
        await saveTrainingSetup({ answers: merged })
      } else if (setting === 'weeklyTarget' && goals && matchedGoal) {
        const parsed = Math.min(40, Math.max(0, Math.round(Number(nextValue))))
        if (!Number.isFinite(parsed)) throw new Error('Invalid target sets.')
        await saveGoals({
          goals: goals.map((g) => ({
            categoryId: g.categoryId,
            targetSets: g.categoryId === matchedGoal.categoryId ? parsed : g.targetSets,
          })),
        })
      }
      setApplied(true)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not update setting.')
    } finally {
      setBusy(false)
    }
  }

  const icon =
    setting === 'weightUnit' ? (
      <Scale className="size-4 text-sky-600 dark:text-sky-400" />
    ) : setting === 'heightUnit' ? (
      <AppIcon name="ruler" size={16} className="size-4 text-sky-600 dark:text-sky-400" />
    ) : setting === 'darkAppearance' ? (
      <Moon className="size-4 text-slate-600 dark:text-slate-300" />
    ) : setting === 'bodyMapAnatomy' ? (
      <UserRound className="size-4 text-pink-500" />
    ) : setting === 'weeklyTarget' ? (
      <AppIcon name="target" size={16} className="size-4 text-red-500" />
    ) : setting === 'trainingSetup' ? (
      <ListChecks className="size-4 text-indigo-500" />
    ) : setting === 'coachMemory' ? (
      <Brain className="size-4 text-violet-500" />
    ) : (
      <Shield className="size-4 text-emerald-600 dark:text-emerald-400" />
    )

  const displayTitle = setting === 'weeklyTarget' && (matchedGoal?.name || muscle) ? `${matchedGoal?.name ?? muscle} weekly target` : meta.title
  const proposedLabel =
    setting === 'coachMemory'
      ? null
      : setting === 'trainingSetup'
      ? 'setup changes'
      : setting === 'displayName' && proposedValue
        ? `"${proposedValue}"`
        : setting === 'weeklyTarget' && proposedValue
          ? `${proposedValue} sets/wk`
          : proposedValue
            ? meta.options.find((o) => o.value === proposedValue)?.label ?? proposedValue
            : null
  const isCurrent =
    setting === 'trainingSetup'
      ? applied || (Object.keys(setupDraft).length > 0 && Object.entries(setupDraft).every(([k, v]) => (setupData?.answers?.[k] ?? '') === v))
      : setting === 'displayName'
        ? applied || (nameDraft.trim() !== '' && currentValue === nameDraft.trim())
        : proposedValue != null && currentValue === proposedValue

  return (
    <div className="my-2 grid gap-3 rounded-2xl border border-border bg-card p-3.5 text-card-foreground shadow-xs">
      <div className="flex items-center justify-between gap-3">
        <div className="flex min-w-0 items-center gap-2.5">
          <span className="grid size-9 shrink-0 place-items-center rounded-xl bg-muted">{icon}</span>
          <div className="grid min-w-0">
            <span className="truncate text-sm font-semibold text-foreground">{displayTitle}</span>
            <span className="truncate text-xs text-muted-foreground">{meta.subtitle}</span>
          </div>
        </div>

        {setting === 'weightUnit' && (
          <div
            className="inline-flex shrink-0 rounded-full border border-border bg-muted/40 p-0.5 text-xs font-semibold"
            role="radiogroup"
            aria-label="Weight unit"
          >
            {(['lb', 'kg'] as const).map((opt) => (
              <button
                key={opt}
                type="button"
                role="radio"
                aria-checked={unit === opt}
                disabled={busy}
                onClick={() => void applyValue(opt)}
                className={cn(
                  'rounded-full px-3 py-1 transition-all',
                  unit === opt ? 'bg-card font-bold text-foreground shadow-xs' : 'text-muted-foreground hover:text-foreground',
                )}
              >
                {opt}
              </button>
            ))}
          </div>
        )}

        {setting === 'heightUnit' && (
          <div
            className="inline-flex shrink-0 rounded-full border border-border bg-muted/40 p-0.5 text-xs font-semibold"
            role="radiogroup"
            aria-label="Height unit"
          >
            {(['in', 'cm'] as const).map((opt) => (
              <button
                key={opt}
                type="button"
                role="radio"
                aria-checked={heightUnit === opt}
                disabled={busy}
                onClick={() => void applyValue(opt)}
                className={cn(
                  'rounded-full px-3 py-1 transition-all',
                  heightUnit === opt ? 'bg-card font-bold text-foreground shadow-xs' : 'text-muted-foreground hover:text-foreground',
                )}
              >
                {opt}
              </button>
            ))}
          </div>
        )}

        {setting === 'bodyMapAnatomy' && (
          <div
            className="inline-flex shrink-0 rounded-full border border-border bg-muted/40 p-0.5 text-xs font-semibold"
            role="radiogroup"
            aria-label="Body-map anatomy"
          >
            {(['male', 'female'] as const).map((opt) => (
              <button
                key={opt}
                type="button"
                role="radio"
                aria-checked={currentValue === opt}
                disabled={busy}
                onClick={() => void applyValue(opt)}
                className={cn(
                  'rounded-full px-3 py-1 capitalize transition-all',
                  currentValue === opt
                    ? 'bg-card font-bold text-foreground shadow-xs'
                    : 'text-muted-foreground hover:text-foreground',
                )}
              >
                {opt}
              </button>
            ))}
          </div>
        )}

        {(setting === 'darkAppearance' || setting === 'privateProfile') && (
          <Switch.Root
            className="privacy-switch shrink-0"
            checked={currentValue === 'on'}
            disabled={busy}
            onCheckedChange={(checked) => void applyValue(checked ? 'on' : 'off')}
            aria-label={meta.title}
          >
            <Switch.Thumb className="privacy-switch-thumb" />
          </Switch.Root>
        )}

        {setting === 'weeklyTarget' && matchedGoal && (
          <div className="flex shrink-0 items-center gap-2">
            <button
              type="button"
              disabled={busy || matchedGoal.targetSets <= 0}
              onClick={() => void applyValue(String(Math.max(0, matchedGoal.targetSets - 1)))}
              className="grid size-7 place-items-center rounded-full border border-border bg-muted/60 text-foreground transition hover:bg-muted disabled:opacity-40"
              aria-label={`Decrease ${matchedGoal.name} target`}
            >
              <Minus className="size-3.5" />
            </button>
            <span className="min-w-12 text-center text-xs font-bold tabular-nums text-foreground">
              {matchedGoal.targetSets} sets
            </span>
            <button
              type="button"
              disabled={busy || matchedGoal.targetSets >= 40}
              onClick={() => void applyValue(String(Math.min(40, matchedGoal.targetSets + 1)))}
              className="grid size-7 place-items-center rounded-full border border-border bg-muted/60 text-foreground transition hover:bg-muted disabled:opacity-40"
              aria-label={`Increase ${matchedGoal.name} target`}
            >
              <Plus className="size-3.5" />
            </button>
          </div>
        )}
      </div>

      {setting === 'bodyMapAnatomy' && (
        <BodyAnatomyPreview
          value={currentValue === 'female' ? 'female' : 'male'}
          disabled={busy}
          onSelect={(gender) => void applyValue(gender)}
        />
      )}

      {setting === 'displayName' && (
        <Input
          value={nameDraft}
          disabled={busy}
          maxLength={80}
          onChange={(e) => {
            setNameDraft(e.target.value)
            setApplied(false)
          }}
          placeholder="Display name"
          aria-label="Display name"
        />
      )}

      {setting === 'trainingSetup' && (
        <div className="grid gap-2">
          {Object.entries(setupDraft).map(([key, val]) => {
            const isHeightIn = key === 'heightCm' && heightUnit === 'in'
            return (
              <label key={key} className="grid gap-1">
                <span className="text-xs font-medium text-muted-foreground">
                  {isHeightIn ? 'Height (in)' : TRAINING_SETUP_LABELS[key] ?? key}
                </span>
                <Input
                  value={isHeightIn ? heightInDraft : val}
                  disabled={busy}
                  onChange={(e) => {
                    const next = e.target.value
                    if (isHeightIn) {
                      setHeightInDraft(next)
                      const parsed = Number(next)
                      const cm = next.trim() && Number.isFinite(parsed) && parsed > 0
                        ? String(Math.round(parsed * 2.54 * 100) / 100)
                        : ''
                      setSetupDraft((prev) => ({ ...prev, heightCm: cm }))
                    } else {
                      setSetupDraft((prev) => ({ ...prev, [key]: next }))
                    }
                    setApplied(false)
                  }}
                />
              </label>
            )
          })}
        </div>
      )}

      {setting === 'coachMemory' && (
        <div className="grid gap-2">
          {memoryData === undefined ? (
            <div className="h-10 animate-pulse rounded-xl bg-muted/60" />
          ) : memoryData.entries.length === 0 ? (
            <p className="text-xs text-muted-foreground">No saved memories yet. Add one below.</p>
          ) : (
            <div className="grid gap-1.5">
              {memoryData.entries.map((entry) => (
                <div key={entry.id} className="flex items-center gap-2 rounded-xl border border-border bg-muted/30 px-2.5 py-1.5 text-xs">
                  <span className="shrink-0 rounded-md bg-muted px-1.5 py-0.5 text-[10px] font-semibold uppercase tracking-wide text-muted-foreground">
                    {entry.kind}
                  </span>
                  {editingMemoryId === entry.id ? (
                    <>
                      <Input
                        value={editingMemoryText}
                        disabled={busy}
                        maxLength={240}
                        className="h-7 flex-1 text-xs"
                        onChange={(e) => setEditingMemoryText(e.target.value)}
                      />
                      <button
                        type="button"
                        disabled={busy || !editingMemoryText.trim()}
                        onClick={async () => {
                          setBusy(true); setError('')
                          try {
                            await saveMemory({ id: entry.id, kind: entry.kind, text: editingMemoryText.trim() })
                            setEditingMemoryId(null)
                          } catch (err) {
                            setError(err instanceof Error ? err.message : 'Could not update note.')
                          } finally { setBusy(false) }
                        }}
                        aria-label="Save memory"
                        className="rounded-md p-1 text-primary hover:bg-muted"
                      >
                        <Check className="size-3.5" />
                      </button>
                    </>
                  ) : (
                    <>
                      <button
                        type="button"
                        onClick={() => { setEditingMemoryId(entry.id); setEditingMemoryText(entry.text) }}
                        className="min-w-0 flex-1 truncate text-left text-foreground hover:underline"
                        title="Click to edit"
                      >
                        {entry.text}
                      </button>
                      <button
                        type="button"
                        disabled={busy}
                        onClick={async () => {
                          setBusy(true); setError('')
                          try { await removeMemory({ id: entry.id }) }
                          catch (err) { setError(err instanceof Error ? err.message : 'Could not delete note.') }
                          finally { setBusy(false) }
                        }}
                        aria-label="Delete memory"
                        className="rounded-md p-1 text-muted-foreground hover:bg-muted hover:text-destructive"
                      >
                        <Trash2 className="size-3.5" />
                      </button>
                    </>
                  )}
                </div>
              ))}
            </div>
          )}

          <div className="flex items-center gap-1.5 pt-1">
            <select
              value={memoryKind}
              disabled={busy}
              onChange={(e) => setMemoryKind(e.target.value as 'reason' | 'preference' | 'constraint')}
              aria-label="Memory kind"
              className="h-8 rounded-lg border border-border bg-card px-2 text-xs text-foreground outline-hidden"
            >
              <option value="preference">Preference</option>
              <option value="reason">Reason</option>
              <option value="constraint">Constraint</option>
            </select>
            <Input
              value={memoryText}
              disabled={busy}
              maxLength={240}
              placeholder="Add a memory note…"
              className="h-8 flex-1 text-xs"
              onChange={(e) => setMemoryText(e.target.value)}
            />
            <Button
              type="button"
              size="sm"
              disabled={busy || !memoryText.trim()}
              onClick={async () => {
                setBusy(true); setError('')
                try {
                  await saveMemory({ kind: memoryKind, text: memoryText.trim() })
                  setMemoryText('')
                  setApplied(true)
                } catch (err) {
                  setError(err instanceof Error ? err.message : 'Could not save memory note.')
                } finally { setBusy(false) }
              }}
            >
              Add
            </Button>
          </div>
        </div>
      )}

      <div className="flex flex-wrap items-center justify-between gap-2 border-t border-border/60 pt-2.5 text-xs">
        <div className="flex items-center gap-2">
          {proposedLabel &&
            (isCurrent ? (
              <span className="inline-flex items-center gap-1 font-medium text-muted-foreground">
                <CheckCircle2 className="size-3.5 text-emerald-500" />
                {applied ? 'Setting updated' : `Set to ${proposedLabel}`}
              </span>
            ) : (
              <Button type="button" size="sm" disabled={busy} onClick={() => void applyValue(proposedValue!)}>
                {busy ? 'Applying…' : `Apply ${proposedLabel}`}
              </Button>
            ))}
        </div>

        {showSettingsLink &&
          (onOpenSettings ? (
            <button
              type="button"
              onClick={() => onOpenSettings(setting)}
              className="inline-flex items-center gap-1 font-medium text-primary hover:underline"
            >
              <span>{meta.section}</span>
              <ArrowRight className="size-3.5" />
            </button>
          ) : (
            <a
              href={appHref(meta.anchor)}
              onClick={(e) => {
                if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return
                e.preventDefault()
                void navigate(meta.anchor)
              }}
              className="inline-flex items-center gap-1 font-medium text-primary hover:underline"
            >
              <span>{meta.section}</span>
              <ArrowRight className="size-3.5" />
            </a>
          ))}
      </div>

      {error && (
        <p className="text-xs text-destructive" role="alert">
          {error}
        </p>
      )}
    </div>
  )
}
