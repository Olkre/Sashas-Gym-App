import * as React from "react"
import {
  ArrowUpIcon,
  ChartNoAxesCombinedIcon,
  MessageSquareIcon,
  SquareIcon,
  XIcon,
} from "@/components/icons"
import { ReplyBody } from "@/components/reply-body"

import { ChatSidebar } from "@/components/chat-sidebar"
import { ModelPicker, useRainbowSweep } from "@/components/model-picker"
import { QuestionCard } from "@/components/question-card"
import { questionAnswerText, type QuestionAnswer } from "@/lib/questions"
import { CopyButton, ReplyFooter } from "@/components/reply-footer"
import { Bubble, BubbleContent } from "@/components/ui/bubble"
import { Button } from "@/components/ui/button"
import {
  Empty,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from "@/components/ui/empty"
import {
  InputGroup,
  InputGroupAddon,
  InputGroupButton,
  InputGroupTextarea,
} from "@/components/ui/input-group"
import { Message, MessageContent } from "@/components/ui/message"
import {
  MessageScroller,
  MessageScrollerButton,
  MessageScrollerContent,
  MessageScrollerItem,
  MessageScrollerProvider,
  MessageScrollerViewport,
} from "@/components/ui/message-scroller"
import {
  SidebarInset,
  SidebarProvider,
  SidebarTrigger,
} from "@/components/ui/sidebar"
import { ToolTrace } from "@/components/tool-trace"
import { streamChat, warmSgym, type ChatMessage, type ToolStep } from "@/lib/chat"
import { isChartInsight, type ChatEvent } from "@/lib/sse"
import {
  browserHistory,
  type HistoryStore,
  titleFor,
  type Conversation,
} from "@/lib/history"
import {
  customModelOption,
  isCustomModelId,
  MODELS,
  resolveModel,
  type ChatModelOption,
} from "@/lib/models"
import type { ChatTransport } from "@/lib/transport"
import type { ComposerInputProps } from "@/lib/composer-input"
import { MentionText, type MentionFinder } from "@/lib/mentions"
import { captureOrigin, land, type Origin } from "@/lib/send-flight"
import { useVisualViewport } from "@/hooks/use-visual-viewport"
import { EllipsisIcon, FileTextIcon, MessageCirclePlusIcon, PlusIcon } from "lucide-react"
import {
  ATTACHMENT_ACCEPT,
  ATTACHMENT_ONLY_MESSAGE,
  combinedAttachmentText,
  readTextAttachment,
  type TextAttachment,
} from "@/lib/attachments"
import { chatIdFromPath, chatPath, goTo, isChatRoute } from "@/lib/host"

const MODEL_STORAGE_KEY = "chat-model"
const FITNESS_CHARTS_PROMPT =
  "Show all my fitness charts using my SGym data: training load for the last 28 days, weekly muscle group progress, and a PR progress chart for the most recently trained strength exercise."


const CUSTOM_MODELS_STORAGE_KEY = "chat-custom-models"
const MAX_CUSTOM_MODELS = 8

function loadCustomModels(): string[] {
  try {
    const saved: unknown = JSON.parse(
      localStorage.getItem(CUSTOM_MODELS_STORAGE_KEY) ?? "[]"
    )
    return Array.isArray(saved)
      ? saved.filter(isCustomModelId).slice(0, MAX_CUSTOM_MODELS)
      : []
  } catch {
    return []
  }
}

function loadModel(options: readonly ChatModelOption[] = MODELS): string {
  try {
    const saved = localStorage.getItem(MODEL_STORAGE_KEY)
    return resolveModel(saved, options)
  } catch {
    return resolveModel(undefined, options)
  }
}

function hasBody(message: ChatMessage) {
  return (
    message.content.length > 0 ||
    Boolean(message.image) ||
    Boolean(message.question) ||
    (message.tools?.length ?? 0) > 0
  )
}

function applyEvent(message: ChatMessage, event: ChatEvent): ChatMessage {
  const chartKind =
    event.type === "chart"
      ? "lift"
      : event.type === "training-load" || event.type === "weekly-focus"
        ? event.type
        : event.type === "insight"
          ? event.insight.kind === "custom"
            ? `custom-${event.insight.data.kind}`
            : event.insight.kind
          : undefined
  if (chartKind && !message.chartGroupOrder?.includes(chartKind)) {
    message = {
      ...message,
      chartGroupOrder: [...(message.chartGroupOrder ?? []), chartKind],
    }
  }

  if (event.type === "question") {
    return {
      ...message,
      question: { id: event.id, request: event.request },
      followUps: undefined,
    }
  }
  if (event.type === "exercise-context") {
    return { ...message, exerciseContext: event.context }
  }
  if (event.type === "text") {
    return {
      ...message,
      content: message.content + event.text,
      textAt: message.textAt ?? Date.now(),
    }
  }
  if (event.type === "tool") {
    const step: ToolStep = {
      id: event.id,
      name: event.name,
      status: event.status,
      detail: event.detail,
      input: event.input,
      output: event.output,
      summary: event.summary,
      ms: event.ms,
      error: event.error,
    }
    const tools = message.tools ?? []
    const prev = tools.find((t) => t.id === step.id)
    const now = Date.now()
    step.startedAt = prev?.startedAt ?? now
    if (step.status !== "running") step.endedAt = prev?.endedAt ?? now
    const exists = Boolean(prev)
    return {
      ...message,
      tools: exists
        ? tools.map((t) => (t.id === step.id ? step : t))
        : [...tools, step],
    }
  }
  if (event.type === "chart") {
    return {
      ...message,
      charts: [...(message.charts ?? []), { id: event.id, chart: event.chart }],
    }
  }
  if (event.type === "training-load") {
    return {
      ...message,
      trainingLoads: [
        ...(message.trainingLoads ?? []),
        { id: event.id, data: event.data },
      ],
    }
  }
  if (event.type === "insight") {
    // One recovery card per reply: a later call (say for
    // a second window) replaces the earlier one. Custom charts all stay.
    // Insight-tool cards (compare, anomaly, allocation) always stack.
    const kind = event.insight.kind
    const incoming = event.insight
    const kept = (message.insights ?? []).filter((i) =>
      !isChartInsight(incoming)
        ? true
        : incoming.kind === "session"
          ? // Session cards stack (a live one and the last finished one).
            !(
              i.insight.kind === "session" &&
              i.insight.data.id === incoming.data.id
            )
          : kind === "custom" ||
            kind === "exercises" ||
            i.insight.kind !== kind
    )
    return {
      ...message,
      insights: [...kept, { id: event.id, insight: event.insight }],
    }
  }
  if (event.type === "weekly-focus") {
    return {
      ...message,
      weeklyFocus: [
        ...(message.weeklyFocus ?? []),
        { id: event.id, data: event.data },
      ],
    }
  }
  if (event.type === "timing") {
    return {
      ...message,
      timing: {
        model: message.timing?.model ?? "",
        ...message.timing,
        spans: event.spans,
        serverMs: event.totalMs,
        tokensPerSecond: event.tokensPerSecond ?? message.timing?.tokensPerSecond,
        usage: event.usage ?? message.timing?.usage,
      },
    }
  }
  if (event.type === "followups") {
    return { ...message, followUps: event.items }
  }
  return message
}

export type AppProps = {
  onComposerActivity?: () => void
  composerInput?: React.ComponentType<ComposerInputProps>
  /** Draws the composer's exercise, muscle and equipment chips in sent
   * messages and replies too. */
  mentions?: MentionFinder
  transport?: ChatTransport
  /** Remount on account/store change so in-memory messages stay isolated. */
  historyStore?: HistoryStore
  modelOptions?: readonly ChatModelOption[]
  /** Lets the picker take any typed-in model ID (the server checks too). */
  customModelsEnabled?: boolean
  imagesEnabled?: boolean
  /** CSV and text files, sent as text after the message (as on iOS). */
  filesEnabled?: boolean
  retryEnabled?: boolean
  notice?: React.ReactNode
  /** A question asked elsewhere in the host app. Sent once, in a new chat, when the chat is shown. */
  prompt?: { id: string; text: string }
  onPromptSent?: () => void
  /** Replaces the empty chat, e.g. with the host app's own mark and prompts. */
  renderEmpty?: (send: (prompt: string) => void) => React.ReactNode
  renderReply?: (message: ChatMessage, streaming: boolean) => React.ReactNode
  /** Chat-only chrome for a native host; retains composer and new-chat action. */
  presentation?: "app" | "embedded"
  /** Extra sidebar rows under "New chat", e.g. the host app's pages. */
  nav?: React.ReactNode
  /** Sidebar page links grouped with the theme control at the bottom. */
  footerNav?: React.ReactNode
  /** Sidebar title. */
  brand?: string
  /** Host page to show instead of the chat. The chat stays mounted, so
   * replies keep streaming while it is hidden. */
  page?: React.ReactNode
  /** With a page: show the chat instead (the page stays mounted, hidden). */
  chatVisible?: boolean
  /** The host's current pathname. Embedded hosts navigate without
   * popstate, so the chat follows this instead. */
  pathname?: string
}

export function App({
  transport,
  historyStore = browserHistory,
  modelOptions: catalogModels = MODELS,
  customModelsEnabled = false,
  imagesEnabled = true,
  filesEnabled = false,
  renderReply,
  composerInput: ComposerInput,
  mentions,
  onComposerActivity,
  notice,
  renderEmpty,
  prompt,
  onPromptSent,
  retryEnabled = true,
  presentation = "app",
  nav,
  footerNav,
  brand,
  page,
  chatVisible = !page,
  pathname,
}: AppProps = {}) {
  const { loadHistory, saveConversation, deleteConversation } = historyStore
  const [customModelIds, setCustomModelIds] = React.useState<string[]>(() =>
    customModelsEnabled ? loadCustomModels() : []
  )
  const modelOptions = React.useMemo(
    () =>
      customModelsEnabled
        ? [
            ...catalogModels,
            ...customModelIds
              .filter((id) => !catalogModels.some((option) => option.id === id))
              .map(customModelOption),
          ]
        : catalogModels,
    [catalogModels, customModelIds, customModelsEnabled]
  )
  const showChat = chatVisible
  const warmCatalog = React.useRef<{
    catalogTicket: string
    expiresAt: number
  } | null>(null)
  React.useEffect(() => {
    if (!showChat) return
    const controller = new AbortController()
    let timer: ReturnType<typeof setTimeout> | undefined
    let inFlight = false
    let disposed = false

    async function warm() {
      if (disposed || inFlight) return
      if (document.visibilityState === "hidden") {
        timer = setTimeout(warm, 30_000)
        return
      }
      const remaining = (warmCatalog.current?.expiresAt ?? 0) - Date.now()
      if (remaining > 60_000) {
        timer = setTimeout(warm, remaining - 60_000)
        return
      }
      inFlight = true
      try {
        const result = await warmSgym(controller.signal, transport)
        if (!disposed && result) warmCatalog.current = result
      } catch {
        // A normal chat request can still connect if prefetch fails.
      } finally {
        inFlight = false
        if (!disposed) {
          const remaining = (warmCatalog.current?.expiresAt ?? 0) - Date.now()
          timer = setTimeout(warm, remaining > 60_000 ? remaining - 60_000 : 30_000)
        }
      }
    }

    function onVisibilityChange() {
      if (document.visibilityState !== "visible") return
      if (timer) clearTimeout(timer)
      void warm()
    }
    void warm()
    document.addEventListener("visibilitychange", onVisibilityChange)
    return () => {
      disposed = true
      controller.abort()
      if (timer) clearTimeout(timer)
      document.removeEventListener("visibilitychange", onVisibilityChange)
    }
  }, [showChat, transport])
  const [initialChat] = React.useState(() => {
    const history = loadHistory()
    const id = chatIdFromPath() ?? crypto.randomUUID()
    return {
      history,
      id,
      messages:
        history.find((conversation) => conversation.id === id)?.messages ?? [],
      model: history.find((conversation) => conversation.id === id)?.model,
    }
  })
  const [messages, setMessages] = React.useState<ChatMessage[]>(
    initialChat.messages
  )
  const [chatId, setChatId] = React.useState(initialChat.id)
  const activeChatId = React.useRef(initialChat.id)
  const [history, setHistory] = React.useState(initialChat.history)
  const [input, setInput] = React.useState("")
  const changeComposerInput = (value: string) => {
    setInput(value)
    if (showChat && value.trim()) onComposerActivity?.()
  }
  const [image, setImage] = React.useState<string | null>(null)
  const [files, setFiles] = React.useState<TextAttachment[]>([])
  const fileInputRef = React.useRef<HTMLInputElement>(null)

  async function attachFiles(list: FileList | null) {
    for (const file of Array.from(list ?? [])) {
      try {
        const attachment = await readTextAttachment(file)
        setFiles((current) => [...current, attachment])
      } catch (error) {
        setError(error instanceof Error ? error.message : "Couldn't read that file")
      }
    }
  }
  const [error, setError] = React.useState<string | null>(null)
  const [streaming, setStreaming] = React.useState(false)
  const [runningChatIds, setRunningChatIds] = React.useState<ReadonlySet<string>>(
    () => new Set()
  )
  const [userMessageSettled, setUserMessageSettled] = React.useState(true)
  const [model, setModel] = React.useState(() => resolveModel(initialChat.model ?? loadModel(modelOptions), modelOptions))
  const aborts = React.useRef(new Map<string, AbortController>())
  const models = React.useRef(new Map<string, string>([[initialChat.id, resolveModel(initialChat.model ?? loadModel(modelOptions), modelOptions)]]))
  React.useEffect(() => {
    const controllers = aborts.current
    return () => {
      for (const controller of controllers.values()) controller.abort()
      controllers.clear()
    }
  }, [])
  React.useEffect(() => {
    if (!historyStore.subscribe) return
    const restore = () => {
      const next = loadHistory()
      setHistory(next)
      if (historyStore.isDeleted?.(activeChatId.current)) {
        aborts.current.get(activeChatId.current)?.abort()
        setMessages([])
        setError("This chat was deleted. Start a new chat.")
        return
      }
      const saved = next.find(row => row.id === activeChatId.current)
      if (saved && saved.messagesLoaded !== false && !aborts.current.has(activeChatId.current)) {
        setMessages(saved.messages)
        if (saved.model) setModel(resolveModel(saved.model, modelOptions))
        setError(saved.error ?? null)
      }
    }
    restore()
    return historyStore.subscribe(restore)
  }, [historyStore, loadHistory, streaming, chatId, modelOptions])
  const remoteRunning = history.find(row => row.id === chatId)?.running ?? false
  const displayStreaming = streaming || remoteRunning
  const [composer, setComposer] = React.useState<HTMLFormElement | null>(null)
  const sweep = useRainbowSweep()
  // Keep the shell sized to the visible Safari viewport (keyboard + chrome).
  useVisualViewport()

  // The composer floats over the message list; track its height so the list
  // can scroll its last message clear of it.
  const [composerHeight, setComposerHeight] = React.useState(0)
  React.useLayoutEffect(() => {
    if (!composer) return
    const observer = new ResizeObserver(() =>
      setComposerHeight(composer.offsetHeight)
    )
    observer.observe(composer)
    return () => observer.disconnect()
  }, [composer])

  function send(value = input) {
    const text = value.trim()
    if ((!text && !image && !files.length) || aborts.current.has(chatId) || remoteRunning) return
    if (!modelOptions.some(option => option.id === model)) {
      setError("Choose an available model before sending")
      return
    }
    if (image && !imagesEnabled) {
      setError("Images are not available with this Coach backend yet")
      return
    }
    const content = text || ATTACHMENT_ONLY_MESSAGE
    const attached = files.length ? combinedAttachmentText(files, content) : null
    const user: ChatMessage = {
      id: crypto.randomUUID(),
      role: "user",
      content: files.length ? content : text,
      image: image ?? undefined,
      ...(attached ? { attachmentNames: files.map((file) => file.name), attachedText: attached.text || undefined } : {}),
    }
    setUserMessageSettled(false)
    flight.current = { id: user.id, from: captureOrigin(composerInputRef.current) }
    setInput("")
    setImage(null)
    setFiles([])
    void run([...messages, user])
    if (attached?.truncated) setError("Only part of the attached data fit in one message. Send the rest in another message.")
  }

  // Send animation: once the new bubble renders, fly the text into it.
  const composerInputRef = React.useRef<HTMLElement>(null)
  const setComposerInput = React.useCallback((element: HTMLElement | null) => {
    composerInputRef.current = element
  }, [])

  const flight = React.useRef<{ id: string; from: Origin | null } | null>(null)
  React.useLayoutEffect(() => {
    const pending = flight.current
    if (!pending) return
    const bubble = document.querySelector<HTMLElement>(
      `[data-fly-id="${pending.id}"]`
    )
    if (!bubble) {
      flight.current = null
      setUserMessageSettled(true)
      return
    }
    flight.current = null
    if (pending.from) {
      land(bubble, pending.from, () => setUserMessageSettled(true))
    } else {
      setUserMessageSettled(true)
    }
  }, [messages])

  function pasteImage(clipboard: DataTransfer) {
    const file = Array.from(clipboard.items)
      .find((item) => item.type.startsWith("image/"))
      ?.getAsFile()
    if (!file) return false
    if (!imagesEnabled) {
      setError("Images are not available with this Coach backend yet")
    } else if (file.size > 5 * 1024 * 1024) {
      setError("Images must be 5 MB or smaller")
    } else if (!["image/png", "image/jpeg", "image/webp", "image/gif"].includes(file.type)) {
      setError("Paste a PNG, JPEG, WebP, or GIF image")
    } else {
      const reader = new FileReader()
      reader.onload = () => {
        if (typeof reader.result === "string") setImage(reader.result)
      }
      reader.readAsDataURL(file)
    }
    return true
  }

  /** Drops the last reply and asks for a new one. */
  function retry() {
    if (!retryEnabled || aborts.current.has(chatId) || remoteRunning) return
    const end = messages.findLastIndex((m) => m.role === "user")
    if (end === -1) return
    void run(messages.slice(0, end + 1))
  }

  async function run(history: ChatMessage[]) {
    const runChatId = chatId
    const runModel = model
    const reply: ChatMessage = {
      id: crypto.randomUUID(),
      role: "assistant",
      content: "",
      startedAt: Date.now(),
      timing: { model: runModel, spans: [] },
    }
    const sentAt = performance.now()
    let firstEventMs: number | undefined
    let settled = false
    const updateRun = (update: (current: ChatMessage[]) => ChatMessage[]) => {
      if (runChatId === activeChatId.current) setMessages(update)
      else {
        const saved = loadHistory().find((c) => c.id === runChatId)
        saveConversation(runChatId, update(saved?.messages ?? []), runModel)
        setHistory(loadHistory())
      }
    }
    const setTiming = (patch: Partial<NonNullable<ChatMessage["timing"]>>) =>
      updateRun((current) =>
        current.map((m) =>
          m.id === reply.id && m.timing
            ? { ...m, timing: { ...m.timing, ...patch } }
            : m
        )
      )
    setMessages([...history, reply])
    setError(null)
    setStreaming(true)

    const controller = new AbortController()
    aborts.current.set(runChatId, controller)
    setRunningChatIds((current) => new Set(current).add(runChatId))
    try {
      await streamChat(
        history,
        runModel,
        (event) => {
          if (firstEventMs === undefined) {
            firstEventMs = Math.round(performance.now() - sentAt)
            setTiming({ firstEventMs })
          }
          // The text is done: free the composer while follow-ups load.
          if (event.type === "settled") {
            setTiming({ totalMs: Math.round(performance.now() - sentAt) })
            settled = true
            if (aborts.current.get(runChatId) === controller && runChatId === activeChatId.current) setStreaming(false)
            return
          }
          updateRun((current) =>
            current.map((m) => (m.id === reply.id ? applyEvent(m, event) : m))
          )
        },
        controller.signal,
        runChatId,
        warmCatalog.current && warmCatalog.current.expiresAt > Date.now()
          ? warmCatalog.current.catalogTicket
          : undefined,
        transport
      )
    } catch (err) {
      if (!controller.signal.aborted && runChatId === activeChatId.current) {
        setError(err instanceof Error ? err.message : "Something went wrong")
      }
    } finally {
      if (!settled) {
        setTiming({ totalMs: Math.round(performance.now() - sentAt) })
      }
      // Drop the reply placeholder if nothing came back.
      updateRun((current) =>
        current.filter((m) => m.id !== reply.id || hasBody(m))
      )
      // A newer reply may have started after this one settled.
      if (aborts.current.get(runChatId) === controller) {
        aborts.current.delete(runChatId)
        setRunningChatIds((current) => {
          const next = new Set(current)
          next.delete(runChatId)
          return next
        })
        if (runChatId === activeChatId.current) setStreaming(false)
      }
    }
  }

  function answerQuestion(messageId: string, answers: QuestionAnswer[]) {
    if (streaming || messages.at(-1)?.id !== messageId) return
    const message = messages.find((m) => m.id === messageId)
    if (!message?.question || message.question.answers) return
    const text = questionAnswerText(message.question.request, answers)
    if (!text.trim()) return
    const answered = messages.map((m) =>
      m.id === messageId && m.question
        ? { ...m, question: { ...m.question, answers } }
        : m
    )
    const user: ChatMessage = {
      id: crypto.randomUUID(),
      role: "user",
      content: text,
    }
    void run([...answered, user])
  }

  function addCustomModel(id: string) {
    if (!customModelsEnabled || !isCustomModelId(id)) return
    if (!modelOptions.some((option) => option.id === id)) {
      const nextIds = [id, ...customModelIds.filter((saved) => saved !== id)].slice(
        0,
        MAX_CUSTOM_MODELS
      )
      setCustomModelIds(nextIds)
      try {
        localStorage.setItem(CUSTOM_MODELS_STORAGE_KEY, JSON.stringify(nextIds))
      } catch {
        // Private mode: the ID lasts until reload.
      }
    }
    selectModel(id)
  }

  function changeModel(next: string) {
    if (!modelOptions.some(option => option.id === next)) return
    selectModel(next)
  }

  function selectModel(next: string) {
    setModel(next)
    models.current.set(chatId, next)
    focusComposer()
    try {
      localStorage.setItem(MODEL_STORAGE_KEY, next)
    } catch {
      // Private mode: the choice just won't be remembered.
    }
  }

  function stop() {
    historyStore.cancel?.(chatId)
    aborts.current.get(chatId)?.abort()
  }

  // Save the open chat whenever a reply finishes (or it is rated).
  React.useEffect(() => {
    if (!streaming) saveConversation(chatId, messages, model)
  }, [chatId, messages, streaming, model, saveConversation])

  // Keep browser navigation and the selected conversation in sync. Unknown
  // chat URLs open as empty chats, so a copied link remains a valid route.
  React.useEffect(() => {
    if (isChatRoute() && chatIdFromPath() !== initialChat.id) {
      goTo(chatPath(initialChat.id), true)
    }
  }, [initialChat.id])

  const embedded = pathname !== undefined
  const restoreRef = React.useRef(() => {})
  React.useEffect(() => {
    if (embedded) return
    const restore = () => restoreRef.current()
    window.addEventListener("popstate", restore)
    return () => window.removeEventListener("popstate", restore)
  }, [embedded])

  // Embedded: follow the host's route changes.
  React.useEffect(() => {
    if (pathname !== undefined && isChatRoute(pathname)) restoreRef.current()
  }, [pathname])

  function restoreFromLocation() {
    if (!isChatRoute()) return
    const id = chatIdFromPath()
    if (!id) {
      // Bare /chat: standalone starts a new chat; embedded hosts link here
      // from their nav, so it reopens the current one.
      const nextId =
        messages.length && !embedded ? crypto.randomUUID() : chatId
      if (nextId !== chatId) openChat(nextId, [], false)
      goTo(chatPath(nextId), true)
      return
    }
    if (id === chatId) return
    const saved = loadHistory().find((conversation) => conversation.id === id)
    openChat(id, saved?.messages ?? [], false)
  }

  /** Saves the open chat (even mid-reply) and opens another one. */
  function openChat(id: string, next: ChatMessage[], pushHistory = true) {
    saveConversation(chatId, messages, model)
    if (pushHistory) goTo(chatPath(id))
    activeChatId.current = id
    setChatId(id)
    setMessages(next)
    const savedModel = loadHistory().find((c) => c.id === id)?.model
    const nextModel = resolveModel(savedModel ?? loadModel(modelOptions), modelOptions)
    models.current.set(id, nextModel)
    setModel(nextModel)
    setStreaming(aborts.current.has(id))
    setError(null)
    setInput("")
    setImage(null)
    setHistory(loadHistory())
  }
  React.useLayoutEffect(() => {
    restoreRef.current = restoreFromLocation
  })

  // Wait a frame so menus/sheets have closed and the composer is mounted.
  function focusComposer() {
    requestAnimationFrame(() => composerInputRef.current?.focus())
  }

  function newChat() {
    focusComposer()
    if (historyStore.isDeleted?.(chatId)) { openChat(crypto.randomUUID(), []); return }
    if (messages.length === 0) {
      if (!showChat) goTo(chatPath(chatId))
      return
    }
    openChat(crypto.randomUUID(), [])
  }

  function selectChat(id: string) {
    if (id === chatId) {
      if (!showChat) goTo(chatPath(id))
      return
    }
    const saved = loadHistory().find((c) => c.id === id)
    if (saved) openChat(id, saved.messages)
  }

  function removeChat(id: string) {
    aborts.current.get(id)?.abort()
    if (id === chatId) {
      stop()
      const nextId = crypto.randomUUID()
      if (isChatRoute()) goTo(chatPath(nextId), true)
      activeChatId.current = nextId
      setChatId(nextId)
      setMessages([])
      setStreaming(false)
      const nextModel = loadModel(modelOptions)
      models.current.set(nextId, nextModel)
      setModel(nextModel)
      setError(null)
    }
    deleteConversation(id)
    setHistory(loadHistory())
  }

  // The open chat, shown in the sidebar before it has been saved.
  const sentPrompt = React.useRef("")
  React.useEffect(() => {
    if (!prompt || !showChat || sentPrompt.current === prompt.id) return
    if (!modelOptions.some((option) => option.id === model)) return
    // After this render, so a new chat has settled before the question goes out.
    const frame = requestAnimationFrame(() => {
      if (messages.length) {
        newChat()
        return
      }
      sentPrompt.current = prompt.id
      send(prompt.text)
      onPromptSent?.()
    })
    return () => cancelAnimationFrame(frame)
  })

  const conversations: Conversation[] =
    messages.length === 0
      ? history.filter((c) => c.id !== chatId)
      : history.some((c) => c.id === chatId)
        ? history.map((c) =>
            c.id === chatId ? { ...c, title: titleFor(messages) } : c
          )
        : [
            {
              id: chatId,
              title: titleFor(messages),
              updatedAt: Number.MAX_SAFE_INTEGER,
              messages,
            },
            ...history,
          ]

  const lastId = messages[messages.length - 1]?.id

  return (
    <SidebarProvider data-chat-presentation={presentation}>
      {presentation !== "embedded" && <ChatSidebar
        conversations={conversations}
        activeId={showChat ? chatId : ""}
        runningIds={new Set([...runningChatIds, ...history.filter(row => row.running).map(row => row.id)])}
        nav={nav}
        footerNav={footerNav}
        brand={brand}
        onSelect={selectChat}
        onNew={newChat}
        onDelete={removeChat}
      />}
      {page && (
        <div
          hidden={showChat}
          data-slot="host-page"
          className="host-page relative flex w-full min-w-0 flex-1 flex-col bg-background"
        >
          {page}
        </div>
      )}
      <SidebarInset className="chat-page overflow-hidden" hidden={!showChat}>
        {/* Phones only: the sidebar is a sheet there, so keep a way to open it. */}
        <header className={`chat-mobile-header flex shrink-0 items-center gap-1 border-b border-border/50 pb-2 ${presentation === "embedded" ? "" : "md:hidden"}`}>
          {presentation !== "embedded" && <SidebarTrigger className="shrink-0"><EllipsisIcon /></SidebarTrigger>}
          <h1 className="min-w-0 flex-1 truncate px-1 text-sm font-medium">
            {messages.length ? titleFor(messages) : "Chat"}
          </h1>
          <Button
            variant="ghost"
            size="icon-sm"
            onClick={newChat}
            disabled={messages.length === 0 && !historyStore.isDeleted?.(chatId)}
            aria-label="New chat"
            className="shrink-0"
          >
            <MessageCirclePlusIcon />
          </Button>
        </header>

        {notice && <div role="status" className="px-4 py-2 text-center text-sm text-muted-foreground">{notice}</div>}
        <div
          className="relative flex min-h-0 flex-1 flex-col"
          style={
            { "--composer-h": `${composerHeight}px` } as React.CSSProperties
          }
        >
          <MessageScrollerProvider key={chatId}>
            <MessageScroller className="flex-1">
              <MessageScrollerViewport className="[--scroll-fade-size:--spacing(4)]">
                <MessageScrollerContent className="mx-auto w-full max-w-2xl px-4 pt-6 pb-[calc(var(--composer-h)+--spacing(6))]">
                  {messages.length === 0 && renderEmpty ? renderEmpty(send) : messages.length === 0 ? (
                    <Empty className="flex-1">
                      <EmptyHeader>
                        <EmptyMedia variant="icon">
                          <MessageSquareIcon />
                        </EmptyMedia>
                        <EmptyTitle>Start a conversation</EmptyTitle>
                        <EmptyDescription>
                          Ask anything. Replies stream in as they are written.
                        </EmptyDescription>
                      </EmptyHeader>
                      <Button
                        variant="outline"
                        onClick={() => send(FITNESS_CHARTS_PROMPT)}
                      >
                        <ChartNoAxesCombinedIcon />
                        Show my fitness charts
                      </Button>
                    </Empty>
                  ) : (
                    messages
                      .filter(
                        (m) => hasBody(m) || (displayStreaming && m.id === lastId)
                      )
                      .map((message) => (
                        <MessageScrollerItem
                          key={message.id}
                          // Rows clip their paint (content-visibility), so leave
                          // room for hover pills that bleed past the text edge.
                          className="-mx-3 px-3"
                          messageId={message.id}
                          scrollAnchor={message.role === "user"}
                        >
                          <Message
                            align={message.role === "user" ? "end" : "start"}
                            className="group/msg"
                          >
                            <MessageContent>
                              <Bubble
                                variant={
                                  message.role === "user"
                                    ? "secondary"
                                    : "ghost"
                                }
                                className={
                                  message.role === "user" ? "mt-1" : "w-full"
                                }
                              >
                                {message.role === "user" ? (
                                  <>
                                    {message.image && (
                                      <img
                                        src={message.image}
                                        alt="Pasted attachment"
                                        className="mb-2 max-h-72 max-w-full rounded-lg object-contain"
                                      />
                                    )}
                                    <BubbleContent
                                      className="bubble-dot whitespace-pre-wrap"
                                      data-fly-id={message.id}
                                    >
                                      <MentionText text={message.content} find={mentions} />
                                    </BubbleContent>
                                    {message.attachmentNames?.length ? (
                                      <div className="mt-1 flex flex-wrap justify-end gap-1">
                                        {message.attachmentNames.map((name, index) => (
                                          <span key={`${name}-${index}`} className="flex items-center gap-1 rounded-full bg-muted px-2 py-0.5 text-xs text-muted-foreground">
                                            <FileTextIcon className="size-3.5" aria-hidden="true" />
                                            {name}
                                          </span>
                                        ))}
                                      </div>
                                    ) : null}
                                    {/* Copy shows on hover, or always on touch screens. */}
                                    <div className="flex justify-end opacity-0 transition-opacity duration-150 group-hover/msg:opacity-100 focus-within:opacity-100 pointer-coarse:opacity-100">
                                      <CopyButton text={message.content} />
                                    </div>
                                  </>
                                ) : (
                                  <BubbleContent className="flex w-full flex-col gap-3 overflow-visible">
                                    {(message.tools?.length ||
                                      (message.startedAt !== undefined &&
                                        (message.id !== lastId ||
                                          userMessageSettled))) && (
                                      <div className="thinking-enter">
                                        <ToolTrace
                                          message={message}
                                          working={
                                            displayStreaming && message.id === lastId
                                          }
                                        />
                                      </div>
                                    )}
                                    {renderReply ? renderReply(message, displayStreaming && message.id === lastId) : <ReplyBody
                                      message={message}
                                      mentions={mentions}
                                      streaming={
                                        displayStreaming && message.id === lastId
                                      }
                                      onAsk={(q) => send(q)}
                                      onEditInsight={(id, insight) =>
                                        setMessages((current) =>
                                          current.map((m) =>
                                            m.id === message.id
                                              ? {
                                                  ...m,
                                                  insights: m.insights?.map((x) =>
                                                    x.id === id ? { ...x, insight } : x
                                                  ),
                                                }
                                              : m
                                          )
                                        )
                                      }
                                    />}
                                    {message.question && (
                                      <QuestionCard
                                        key={message.question.id}
                                        request={message.question.request}
                                        answers={message.question.answers}
                                        active={message.id === lastId}
                                        busy={displayStreaming}
                                        onSubmit={(answers) =>
                                          answerQuestion(message.id, answers)
                                        }
                                      />
                                    )}
                                    {!(displayStreaming && message.id === lastId) &&
                                      message.content &&
                                      !message.question && (
                                        <ReplyFooter
                                          message={message}
                                          canRetry={retryEnabled && message.id === lastId}
                                          latest={message.id === lastId}
                                          models={modelOptions}
                                          onRetry={retry}
                                          onFollowUp={(text) => send(text)}
                                        />
                                      )}
                                  </BubbleContent>
                                )}
                              </Bubble>
                            </MessageContent>
                          </Message>
                        </MessageScrollerItem>
                      ))
                  )}
                  {error && (
                    <MessageScrollerItem>
                      <Message>
                        <MessageContent>
                          <Bubble variant="destructive">
                            <BubbleContent>{error}</BubbleContent>
                          </Bubble>
                        </MessageContent>
                      </Message>
                    </MessageScrollerItem>
                  )}
                </MessageScrollerContent>
              </MessageScrollerViewport>
              <MessageScrollerButton className="data-[direction=end]:bottom-[calc(var(--composer-h)+--spacing(2))]" />
            </MessageScroller>
          </MessageScrollerProvider>

          <form
            ref={setComposer}
            className="chat-composer absolute inset-x-0 bottom-0 mx-auto w-full max-w-3xl pt-2"
            onSubmit={(event) => {
              event.preventDefault()
              send()
            }}
          >
            <InputGroup
              // An empty draft disables the send button, which would otherwise
              // dim the whole group and let the sharp backdrop show through.
              className="isolate border-0 bg-muted/70 backdrop-blur-xl backdrop-saturate-150 has-disabled:bg-muted/70 has-disabled:opacity-100 has-[[data-slot=input-group-control]:focus-visible]:border-0 has-[[data-slot=input-group-control]:focus-visible]:ring-0 dark:bg-muted/45 dark:has-disabled:bg-muted/45"
            >
              {sweep.canvas}
              {files.length > 0 && (
                <InputGroupAddon align="block-start" className="flex-wrap justify-start gap-2">
                  {files.map((file, index) => (
                    <span key={`${file.name}-${index}`} className="flex items-center gap-1 rounded-full bg-muted py-0.5 pr-0.5 pl-2 text-xs text-muted-foreground">
                      <FileTextIcon className="size-3.5" aria-hidden="true" />
                      <span className="max-w-40 truncate">{file.name}</span>
                      <InputGroupButton size="icon-xs" aria-label={`Remove ${file.name}`} onClick={() => setFiles((current) => current.filter((_, i) => i !== index))}>
                        <XIcon />
                      </InputGroupButton>
                    </span>
                  ))}
                </InputGroupAddon>
              )}
              {image && (
                <InputGroupAddon align="block-start" className="justify-between">
                  <div className="flex items-center gap-2">
                    <img src={image} alt="Image attachment preview" className="size-14 rounded-md object-cover" />
                    <span className="text-xs text-muted-foreground">Image attached</span>
                  </div>
                  <InputGroupButton aria-label="Remove image" onClick={() => setImage(null)}>
                    <XIcon />
                  </InputGroupButton>
                </InputGroupAddon>
              )}
              {ComposerInput ? (
                <ComposerInput inputRef={setComposerInput} value={input} onChange={changeComposerInput}
                  onSend={send} onPaste={pasteImage} visible={showChat} />
              ) : (
                <InputGroupTextarea
                  ref={setComposerInput}
                  value={input}
                  onChange={(event) => changeComposerInput(event.target.value)}
                  onPaste={(event) => {
                    if (pasteImage(event.clipboardData)) event.preventDefault()
                  }}
                  onKeyDown={(event) => {
                    if (
                      event.key === "Enter" &&
                      !event.shiftKey &&
                      !event.nativeEvent.isComposing
                    ) {
                      event.preventDefault()
                      send()
                    }
                  }}
                  placeholder="Send a message..."
                  aria-label="Message"
                  rows={1}
                  className="max-h-48"
                  autoFocus
                />
              )}
              <InputGroupAddon align="block-end" className="justify-between">
                <div className="flex items-center gap-1">
                  {filesEnabled && (
                    <>
                      <input
                        ref={fileInputRef}
                        type="file"
                        accept={ATTACHMENT_ACCEPT}
                        multiple
                        hidden
                        onChange={(event) => {
                          void attachFiles(event.target.files)
                          event.target.value = ""
                        }}
                      />
                      <InputGroupButton size="icon-sm" className="rounded-full" aria-label="Attach CSV or text file" title="Attach CSV or text file" onClick={() => fileInputRef.current?.click()}>
                        <PlusIcon />
                      </InputGroupButton>
                    </>
                  )}
                  <ModelPicker
                    value={model}
                    models={modelOptions}
                    onChange={changeModel}
                    onAddCustom={customModelsEnabled ? addCustomModel : undefined}
                    container={composer}
                    onFlagship={sweep.play}
                  />
                </div>
                {displayStreaming ? (
                  <InputGroupButton
                    variant="default"
                    size="icon-sm"
                    className="rounded-full"
                    onClick={stop}
                    aria-label="Stop"
                  >
                    <SquareIcon />
                  </InputGroupButton>
                ) : (
                  <InputGroupButton
                    type="submit"
                    variant="default"
                    size="icon-sm"
                    className="rounded-full"
                    disabled={(!input.trim() && !image && !files.length) || !modelOptions.some(option => option.id === model)}
                    aria-label="Send"
                  >
                    <ArrowUpIcon />
                  </InputGroupButton>
                )}
              </InputGroupAddon>
            </InputGroup>
          </form>
        </div>
      </SidebarInset>
    </SidebarProvider>
  )
}

export default App
