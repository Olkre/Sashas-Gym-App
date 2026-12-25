import { useState, type FormEvent } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { SettingsModal } from './SettingsModal'
import { Plus, Trash2, Edit2, Check, AlertTriangle } from 'lucide-react'

type MemoryEntry = {
  id: string
  kind: 'reason' | 'preference' | 'constraint'
  text: string
  updatedAt?: number
}

type MemorySnapshot = {
  revision: number
  entries: MemoryEntry[]
}

const KIND_LABELS: Record<string, string> = {
  reason: 'Training reason',
  preference: 'Preference',
  constraint: 'Training constraint',
}

const KIND_COLORS: Record<string, string> = {
  reason: 'bg-blue-500/10 text-blue-600 dark:text-blue-400 border-blue-500/20',
  preference: 'bg-emerald-500/10 text-emerald-600 dark:text-emerald-400 border-emerald-500/20',
  constraint: 'bg-amber-500/10 text-amber-600 dark:text-amber-400 border-amber-500/20',
}

export function CoachMemorySheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const data = useQuery(anyApi.coachMemory.list, open ? {} : 'skip') as MemorySnapshot | undefined
  const saveMemory = useMutation(anyApi.coachMemory.save)
  const removeMemory = useMutation(anyApi.coachMemory.remove)
  const clearMemories = useMutation(anyApi.coachMemory.clear)

  const [isAdding, setIsAdding] = useState(false)
  const [newKind, setNewKind] = useState<'reason' | 'preference' | 'constraint'>('preference')
  const [newText, setNewText] = useState('')

  const [editingId, setEditingId] = useState<string | null>(null)
  const [editingKind, setEditingKind] = useState<'reason' | 'preference' | 'constraint'>('preference')
  const [editingText, setEditingText] = useState('')

  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [confirmClear, setConfirmClear] = useState(false)

  const entries = data?.entries ?? []

  async function handleAdd(e: FormEvent) {
    e.preventDefault()
    if (!newText.trim() || busy) return
    setBusy(true)
    setError('')
    try {
      await saveMemory({ kind: newKind, text: newText.trim() })
      setNewText('')
      setIsAdding(false)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not save memory note.')
    } finally {
      setBusy(false)
    }
  }

  function startEdit(entry: MemoryEntry) {
    setEditingId(entry.id)
    setEditingKind(entry.kind)
    setEditingText(entry.text)
  }

  async function handleSaveEdit(id: string) {
    if (!editingText.trim() || busy) return
    setBusy(true)
    setError('')
    try {
      await saveMemory({ id, kind: editingKind, text: editingText.trim() })
      setEditingId(null)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not update note.')
    } finally {
      setBusy(false)
    }
  }

  async function handleDelete(id: string) {
    if (busy) return
    setBusy(true)
    setError('')
    try {
      await removeMemory({ id })
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not delete note.')
    } finally {
      setBusy(false)
    }
  }

  async function handleClearAll() {
    if (busy) return
    setBusy(true)
    setError('')
    try {
      await clearMemories({})
      setConfirmClear(false)
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not clear memories.')
    } finally {
      setBusy(false)
    }
  }

  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="Coach memory"
      description="Facts, preferences, and constraints Coach remembers across chats."
      maxWidth="max-w-2xl"
    >
      <div className="grid gap-5">
        {/* Header action / Add button */}
        <div className="flex items-center justify-between">
          <span className="text-sm font-medium text-muted-foreground">
            {data === undefined ? 'Loading memories…' : `${entries.length} / 30 notes`}
          </span>
          {!isAdding && (
            <button
              type="button"
              disabled={entries.length >= 30 || busy}
              onClick={() => { setIsAdding(true); setError('') }}
              className="inline-flex items-center gap-1.5 rounded-full bg-primary px-3.5 py-1.5 text-xs font-semibold text-primary-foreground shadow-xs transition hover:opacity-90 disabled:opacity-50"
            >
              <Plus className="size-3.5" />
              Add memory
            </button>
          )}
        </div>

        {error && (
          <div role="alert" className="rounded-xl border border-destructive/20 bg-destructive/10 p-3 text-xs text-destructive">
            {error}
          </div>
        )}

        {/* Add note card */}
        {isAdding && (
          <form onSubmit={handleAdd} className="grid gap-3 rounded-2xl border border-border bg-muted/30 p-4">
            <div className="flex items-center justify-between">
              <span className="text-xs font-semibold tracking-tight text-foreground">New memory note</span>
              <button
                type="button"
                onClick={() => setIsAdding(false)}
                className="text-xs text-muted-foreground hover:text-foreground"
              >
                Cancel
              </button>
            </div>

            <div className="flex gap-2">
              {(['preference', 'constraint', 'reason'] as const).map(k => (
                <button
                  key={k}
                  type="button"
                  onClick={() => setNewKind(k)}
                  className={`rounded-full border px-3 py-1 text-xs font-medium transition ${
                    newKind === k
                      ? KIND_COLORS[k] + ' font-semibold shadow-xs'
                      : 'border-border bg-card text-muted-foreground hover:bg-muted'
                  }`}
                >
                  {KIND_LABELS[k]}
                </button>
              ))}
            </div>

            <textarea
              required
              rows={2}
              maxLength={240}
              placeholder="e.g. Shoulder impingement on overhead movements; prefer dumbbells over barbells"
              value={newText}
              onChange={e => setNewText(e.target.value)}
              className="w-full resize-none rounded-xl border border-border bg-card p-2.5 text-sm outline-hidden focus:border-ring"
            />

            <div className="flex items-center justify-between text-xs text-muted-foreground">
              <span>{newText.length} / 240 characters</span>
              <button
                type="submit"
                disabled={!newText.trim() || busy}
                className="inline-flex items-center gap-1 rounded-full bg-primary px-4 py-1.5 font-semibold text-primary-foreground transition hover:opacity-90 disabled:opacity-50"
              >
                Save
              </button>
            </div>
          </form>
        )}

        {/* Notes list */}
        {data === undefined ? (
          <div className="grid gap-2">
            {[1, 2].map(i => (
              <div key={i} className="h-16 animate-pulse rounded-2xl bg-muted/60" />
            ))}
          </div>
        ) : entries.length === 0 ? (
          <div className="rounded-2xl border border-dashed border-border p-8 text-center">
            <p className="text-sm font-semibold text-foreground">No saved memories</p>
            <p className="mt-1 text-xs text-muted-foreground">
              Coach automatically remembers durable training preferences and constraints you share during conversations, or you can add notes manually above.
            </p>
          </div>
        ) : (
          <ul className="grid gap-2.5">
            {entries.map(entry => {
              const isEditing = editingId === entry.id
              return (
                <li
                  key={entry.id}
                  className="group relative flex flex-col gap-2 rounded-2xl border border-border bg-card p-3.5 transition hover:shadow-xs"
                >
                  {isEditing ? (
                    <div className="grid gap-2.5">
                      <div className="flex gap-2">
                        {(['preference', 'constraint', 'reason'] as const).map(k => (
                          <button
                            key={k}
                            type="button"
                            onClick={() => setEditingKind(k)}
                            className={`rounded-full border px-2.5 py-0.5 text-xs font-medium transition ${
                              editingKind === k
                                ? KIND_COLORS[k] + ' font-semibold'
                                : 'border-border bg-card text-muted-foreground'
                            }`}
                          >
                            {KIND_LABELS[k]}
                          </button>
                        ))}
                      </div>
                      <textarea
                        rows={2}
                        maxLength={240}
                        value={editingText}
                        onChange={e => setEditingText(e.target.value)}
                        className="w-full resize-none rounded-xl border border-border bg-muted/30 p-2 text-sm outline-hidden focus:border-ring"
                      />
                      <div className="flex justify-end gap-2">
                        <button
                          type="button"
                          onClick={() => setEditingId(null)}
                          className="rounded-full border border-border px-3 py-1 text-xs text-muted-foreground hover:bg-muted"
                        >
                          Cancel
                        </button>
                        <button
                          type="button"
                          disabled={!editingText.trim() || busy}
                          onClick={() => void handleSaveEdit(entry.id)}
                          className="inline-flex items-center gap-1 rounded-full bg-primary px-3 py-1 text-xs font-semibold text-primary-foreground hover:opacity-90"
                        >
                          <Check className="size-3" /> Save
                        </button>
                      </div>
                    </div>
                  ) : (
                    <>
                      <div className="flex items-start justify-between gap-3">
                        <span
                          className={`inline-flex items-center rounded-full border px-2.5 py-0.5 text-[11px] font-semibold ${
                            KIND_COLORS[entry.kind] ?? 'bg-muted text-foreground'
                          }`}
                        >
                          {KIND_LABELS[entry.kind] ?? entry.kind}
                        </span>
                        <div className="flex items-center gap-1 opacity-70 transition group-hover:opacity-100">
                          <button
                            type="button"
                            onClick={() => startEdit(entry)}
                            aria-label="Edit note"
                            className="flex size-7 items-center justify-center rounded-full text-muted-foreground hover:bg-muted hover:text-foreground"
                          >
                            <Edit2 className="size-3.5" />
                          </button>
                          <button
                            type="button"
                            onClick={() => void handleDelete(entry.id)}
                            aria-label="Delete note"
                            className="flex size-7 items-center justify-center rounded-full text-muted-foreground hover:bg-destructive/10 hover:text-destructive"
                          >
                            <Trash2 className="size-3.5" />
                          </button>
                        </div>
                      </div>
                      <p className="text-sm leading-relaxed text-foreground">{entry.text}</p>
                    </>
                  )}
                </li>
              )
            })}
          </ul>
        )}

        {/* Clear all memory option */}
        {entries.length > 0 && (
          <div className="mt-2 border-t border-border/60 pt-4">
            {confirmClear ? (
              <div className="flex items-center justify-between rounded-2xl border border-destructive/20 bg-destructive/10 p-3.5">
                <div className="flex items-center gap-2 text-xs font-medium text-destructive">
                  <AlertTriangle className="size-4 shrink-0" />
                  <span>Remove all {entries.length} notes? This cannot be undone.</span>
                </div>
                <div className="flex gap-2">
                  <button
                    type="button"
                    onClick={() => setConfirmClear(false)}
                    className="rounded-full border border-border bg-card px-3 py-1 text-xs font-medium text-foreground hover:bg-muted"
                  >
                    Cancel
                  </button>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void handleClearAll()}
                    className="rounded-full bg-destructive px-3 py-1 text-xs font-semibold text-destructive-foreground hover:opacity-90"
                  >
                    Clear all
                  </button>
                </div>
              </div>
            ) : (
              <button
                type="button"
                onClick={() => setConfirmClear(true)}
                className="text-xs font-medium text-destructive transition hover:underline"
              >
                Clear all memory
              </button>
            )}
          </div>
        )}

        {/* Informative footer */}
        <p className="text-xs leading-relaxed text-muted-foreground">
          Coach automatically remembers training reasons, preferences, and constraints you share during conversations. These private notes help across chats and devices. Up to 30 notes, 240 characters each.
        </p>
      </div>
    </SettingsModal>
  )
}
