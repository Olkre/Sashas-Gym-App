import type { ChatMessage, HistoryStore } from '@sgym/chat'
import { splitAttachmentText } from '../../../../chat/src/lib/attachments'

type Conversation = ReturnType<HistoryStore['loadHistory']>[number]
export type CloudSummary = { scopeUserId: string; id: string; title: string; updatedAt: number; model: string; running: boolean }
export type CloudState = { scopeUserId: string; deleted: boolean; running: boolean; pending: ChatMessage | null; error: string | null }

/** Reactive cache only. The authenticated server owns transcript writes; a
 * browser snapshot can never overwrite another device's completed messages. */
export class CloudHistoryStore implements HistoryStore {
  private rows = new Map<string, Conversation>()
  private loaded = new Set<string>()
  private deleted = new Set<string>()
  private activeId: string | undefined
  private seenRemote = new Set<string>()
  private remoteIds = new Set<string>()
  private listeners = new Set<() => void>()
  constructor(private userId: string, private removeRemote: (id: string) => Promise<unknown>, private cancelRemote: (id: string) => Promise<unknown>) {}
  private emit() { for (const listener of this.listeners) listener() }
  subscribe = (listener: () => void) => { this.listeners.add(listener); return () => { this.listeners.delete(listener) } }
  loadHistory = () => [...this.rows.values()].filter(row => !this.deleted.has(row.id) && (!this.seenRemote.has(row.id) || this.remoteIds.has(row.id) || row.id === this.activeId)).sort((a, b) => b.updatedAt - a.updatedAt)
  saveConversation = (id: string, messages: ChatMessage[], model?: string) => {
    if (this.deleted.has(id)) return
    const old = this.rows.get(id)
    this.rows.set(id, { id, title: old?.title ?? messages.find(m => m.role === 'user')?.content.slice(0, 48) ?? 'New chat', updatedAt: old?.updatedAt ?? Date.now(), messages, model: model ?? old?.model, running: old?.running, messagesLoaded: true, error: old?.error })
    // No notification here: local streaming updates are already in React.
  }
  deleteConversation = (id: string) => {
    const previous = this.rows.get(id)
    this.deleted.add(id); this.rows.delete(id); this.emit()
    void this.removeRemote(id).catch(() => {
      this.deleted.delete(id)
      if (previous) this.rows.set(id, { ...previous, error: 'Could not delete this chat. Try again.' })
      this.emit()
    })
  }
  cancel = (id: string) => { void this.cancelRemote(id).catch(() => { const row = this.rows.get(id); if (row) this.rows.set(id, { ...row, error: 'Could not stop this chat. Try again.' }); this.emit() }) }
  isDeleted = (id: string) => this.deleted.has(id)
  setActive(id: string | undefined) { this.activeId = id; this.emit() }
  receiveList(summaries: CloudSummary[]) {
    this.remoteIds = new Set(summaries.filter(row => row.scopeUserId === this.userId).map(row => row.id))
    for (const id of this.remoteIds) this.seenRemote.add(id)
    for (const summary of summaries) {
      if (summary.scopeUserId !== this.userId || this.deleted.has(summary.id)) continue
      const old = this.rows.get(summary.id)
      this.rows.set(summary.id, { ...summary, messages: old?.messages ?? [], messagesLoaded: this.loaded.has(summary.id), error: old?.error })
    }
    // A disappeared loaded list row is a server deletion only when active
    // state confirms its tombstone; older unloaded pages remain recoverable.
    this.emit()
  }
  receiveMessages(id: string, messages: (ChatMessage & { scopeUserId: string })[], state: CloudState) {
    if (state.scopeUserId !== this.userId) return
    if (state.deleted) { this.deleted.add(id); this.rows.delete(id); this.emit(); return }
    if (this.deleted.has(id) || messages.some(message => message.scopeUserId !== this.userId)) return
    const old = this.rows.get(id)
    // The server joins typed text and attachment text; show the file names instead.
    const transcript = messages.map(({ scopeUserId: _, ...message }) => message.role === 'user' ? { ...message, ...splitAttachmentText(message.content) } : message).reverse()
    if (state.pending && !transcript.some(m => m.id === state.pending?.id)) transcript.push(state.pending)
    this.loaded.add(id)
    if (old || transcript.length) this.rows.set(id, { id, title: old?.title ?? transcript.find(m => m.role === 'user')?.content.slice(0, 48) ?? 'New chat', model: old?.model,
      updatedAt: old?.updatedAt ?? Date.now(), messages: transcript, messagesLoaded: true, running: state.running, error: state.error })
    this.emit()
  }
}
