import { AppIcon } from '../../components/icons/AppIcon'
import { useEffect, useState, useSyncExternalStore } from 'react'
import { useMutation } from 'convex/react'
import { anyApi } from 'convex/server'
import { X } from 'lucide-react'

const api = anyApi
const UNDO_WINDOW_MS = 5000

type PendingDeletion = {
  sessionId: string
  title: string
  expiresAt: number
}

let currentPending: PendingDeletion | null = null
let timerId: number | null = null
let commitCallback: ((sessionId: string) => Promise<void>) | null = null
const listeners = new Set<() => void>()

function emit() {
  for (const listener of listeners) listener()
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => listeners.delete(listener)
}

function getSnapshot() {
  return currentPending
}

export function scheduleSessionDeletion(
  sessionId: string,
  title: string,
  commitDelete: (sessionId: string) => Promise<void>,
) {
  if (timerId != null) {
    window.clearTimeout(timerId)
    timerId = null
  }
  if (currentPending && commitCallback && currentPending.sessionId !== sessionId) {
    void commitCallback(currentPending.sessionId)
  }
  commitCallback = commitDelete
  currentPending = { sessionId, title, expiresAt: Date.now() + UNDO_WINDOW_MS }
  emit()

  timerId = window.setTimeout(() => {
    const pending = currentPending
    const commit = commitCallback
    currentPending = null
    commitCallback = null
    timerId = null
    emit()
    if (pending && commit) void commit(pending.sessionId)
  }, UNDO_WINDOW_MS)
}

export function undoSessionDeletion() {
  if (timerId != null) {
    window.clearTimeout(timerId)
    timerId = null
  }
  currentPending = null
  commitCallback = null
  emit()
}

export function usePendingDeletedSessionId() {
  return useSyncExternalStore(subscribe, getSnapshot, getSnapshot)?.sessionId ?? null
}

export function SessionDeletionSnackbar() {
  const pending = useSyncExternalStore(subscribe, getSnapshot, getSnapshot)
  const remove = useMutation(api.sessions.deleteSession)
  const [error, setError] = useState('')

  useEffect(() => {
    if (!pending) return
    commitCallback = async (id: string) => {
      try {
        await remove({ sessionId: id })
      } catch (err) {
        setError(err instanceof Error ? err.message : 'Could not delete workout.')
      }
    }
  }, [pending, remove])

  if (!pending && !error) return null

  return (
    <div
      role="status"
      aria-live="polite"
      className="session-deletion-snackbar fixed bottom-5 left-1/2 z-50 flex -translate-x-1/2 items-center gap-3 rounded-full border border-border bg-card px-4 py-2.5 text-sm shadow-lg"
    >
      {error ? (
        <>
          <span className="text-destructive">{error}</span>
          <button type="button" className="text-muted-foreground hover:text-foreground" aria-label="Dismiss" onClick={() => setError('')}>
            <X className="size-4" />
          </button>
        </>
      ) : pending ? (
        <>
          <span className="max-w-56 truncate font-medium text-foreground">Deleted “{pending.title}”</span>
          <button
            type="button"
            onClick={undoSessionDeletion}
            className="inline-flex items-center gap-1 rounded-full bg-primary/10 px-3 py-1 text-xs font-semibold text-primary transition hover:bg-primary/20"
          >
            <AppIcon name="undo" className="size-3.5" />
            Undo
          </button>
        </>
      ) : null}
    </div>
  )
}
