import { useState } from 'react'
import { useMutation, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { SettingsModal } from './SettingsModal'

type Blocked = { userId: string; name: string }

export function BlockedAthletesSheet({ open, onClose }: { open: boolean; onClose: () => void }) {
  const blocked = useQuery(anyApi.users.listBlockedUsers, open ? {} : 'skip') as Blocked[] | undefined
  const unblock = useMutation(anyApi.users.unblockUser)
  const [busyId, setBusyId] = useState<string | null>(null)
  const [error, setError] = useState('')

  async function handleUnblock(userId: string) {
    if (busyId) return
    setBusyId(userId)
    setError('')
    try {
      await unblock({ userId })
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not unblock athlete.')
    } finally {
      setBusyId(null)
    }
  }

  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="Blocked athletes"
      description="Manage accounts you have blocked from viewing or interacting with your profile."
      maxWidth="max-w-md"
    >
      <div className="grid gap-4">
        {error && (
          <div role="alert" className="rounded-xl border border-destructive/20 bg-destructive/10 p-3 text-xs text-destructive">
            {error}
          </div>
        )}

        {blocked === undefined ? (
          <div className="grid gap-2">
            {[1, 2].map(i => (
              <div key={i} className="h-12 animate-pulse rounded-2xl bg-muted/60" />
            ))}
          </div>
        ) : blocked.length === 0 ? (
          <div className="rounded-2xl border border-dashed border-border p-6 text-center">
            <p className="text-sm font-medium text-muted-foreground">No blocked athletes.</p>
          </div>
        ) : (
          <ul className="grid divide-y divide-border/60 rounded-2xl border border-border bg-card">
            {blocked.map(athlete => (
              <li key={athlete.userId} className="flex items-center justify-between gap-3 p-3.5">
                <span className="text-sm font-semibold text-foreground">{athlete.name}</span>
                <button
                  type="button"
                  disabled={busyId === athlete.userId}
                  onClick={() => void handleUnblock(athlete.userId)}
                  className="rounded-full border border-border px-3 py-1 text-xs font-semibold text-foreground transition hover:bg-muted disabled:opacity-50"
                >
                  {busyId === athlete.userId ? 'Unblocking…' : 'Unblock'}
                </button>
              </li>
            ))}
          </ul>
        )}

        <div className="flex justify-end pt-2">
          <button
            type="button"
            onClick={onClose}
            className="rounded-full bg-primary px-5 py-2 text-xs font-semibold text-primary-foreground transition hover:opacity-90"
          >
            Done
          </button>
        </div>
      </div>
    </SettingsModal>
  )
}
