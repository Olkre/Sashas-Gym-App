import type { ChatMessage } from "./message"

/** A saved chat. Kept in this browser's localStorage only. */
export type Conversation = {
  id: string
  title: string
  updatedAt: number
  messages: ChatMessage[]
  model?: string
  running?: boolean
  messagesLoaded?: boolean
  error?: string | null
}

const STORAGE_KEY = "chat-history"
const MAX_CONVERSATIONS = 100

export type HistoryStore = {
  subscribe?: (listener: () => void) => () => void
  cancel?: (id: string) => void
  isDeleted?: (id: string) => boolean
  loadHistory: () => Conversation[]
  saveConversation: (id: string, messages: ChatMessage[], model?: string) => void
  deleteConversation: (id: string) => void
}

/** A store captures its namespace, so a late callback cannot write into the
 * next signed-in account. Hosts must remount the chat when this store changes. */
export function createHistoryStore(storageKey: string): HistoryStore {
  if (!storageKey.trim()) throw new Error("A history namespace is required")
  function loadHistory(): Conversation[] {
    try {
      const raw = localStorage.getItem(storageKey)
      const list = raw ? (JSON.parse(raw) as Conversation[]) : []
      return Array.isArray(list)
        ? list.filter(c => c && typeof c.id === "string" && typeof c.title === "string" && Number.isFinite(c.updatedAt) && Array.isArray(c.messages)).sort((a, b) => b.updatedAt - a.updatedAt)
        : []
    } catch {
      return []
    }
  }
  function write(list: Conversation[]) {
    try {
      localStorage.setItem(storageKey, JSON.stringify(list.slice(0, MAX_CONVERSATIONS)))
    } catch {
      // Storage full or blocked: history just won't persist.
    }
  }
  function saveConversation(id: string, messages: ChatMessage[], model?: string) {
    const list = loadHistory()
    const existing = list.find(c => c.id === id)
    const rest = list.filter(c => c.id !== id)
    if (messages.length === 0) {
      if (existing) write(rest)
      return
    }
    const changed = !existing || JSON.stringify(existing.messages) !== JSON.stringify(messages) || existing.model !== model
    if (!changed) return
    write([{ id, title: titleFor(messages), updatedAt: Date.now(), messages, model: model ?? existing?.model }, ...rest])
  }
  return { loadHistory, saveConversation, deleteConversation: id => write(loadHistory().filter(c => c.id !== id)) }
}

export const browserHistory = createHistoryStore(STORAGE_KEY)
export const { loadHistory, saveConversation, deleteConversation } = browserHistory

export function titleFor(messages: ChatMessage[]) {
  const first = messages.find((m) => m.role === "user")?.content ?? "New chat"
  const line = first.replace(/\s+/g, " ").trim()
  return line.length > 48 ? `${line.slice(0, 47)}…` : line
}

/** Groups chats into Today / Yesterday / Previous 7 days / Older. */
export function groupByDate(list: Conversation[], now = new Date()) {
  const startOfToday = new Date(now).setHours(0, 0, 0, 0)
  const day = 24 * 60 * 60 * 1000
  const groups: { label: string; items: Conversation[] }[] = [
    { label: "Today", items: [] },
    { label: "Yesterday", items: [] },
    { label: "Previous 7 days", items: [] },
    { label: "Older", items: [] },
  ]
  for (const c of list) {
    const i =
      c.updatedAt >= startOfToday
        ? 0
        : c.updatedAt >= startOfToday - day
          ? 1
          : c.updatedAt >= startOfToday - 7 * day
            ? 2
            : 3
    groups[i].items.push(c)
  }
  return groups.filter((g) => g.items.length > 0)
}
