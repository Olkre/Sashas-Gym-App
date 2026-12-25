import { useEffect, useRef, useState, type FormEvent, type KeyboardEvent } from 'react'
import { useAction, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import ReactMarkdown from 'react-markdown'
import remarkGfm from 'remark-gfm'
import { ArrowUp, ChevronRight, Sparkles } from 'lucide-react'
import { cn } from '../../lib/utils'
import { SettingControlCard, isWebSettingKey, type WebSettingChange, type WebSettingKey } from './SettingControlCard'
import { SettingsModal } from './SettingsModal'
import { settingsIntent, webCoachPlaces, webSettingLocation, webSettingRow } from './SettingsRegistry'

export type { WebSettingChange, WebSettingKey }

const api = anyApi

type CoachModel = { id: string; label?: string }
type SettingsCoachReply = {
  content: string
  settingChange?: { setting: string; value: string; muscle?: string; updates?: Record<string, string> }
  /** A registry id Coach pointed to for a where/how question, shown with an Open button. */
  openSetting?: string
}
type ChatTurn =
  | { id: number; role: 'user'; content: string }
  | { id: number; role: 'assistant'; reply: SettingsCoachReply }
  | { id: number; role: 'error'; content: string }

const SUGGESTIONS = ['Switch to kilograms', 'Turn on dark mode', 'Where do I export my data?', 'Make my profile private']

/** Current values, plus the registry: where every row lives and what it accepts. */
function coachContext(snapshot: Record<string, unknown>): string {
  return JSON.stringify({ appSettings: snapshot, settingsRegistry: webCoachPlaces() })
}

/** A plain request like "switch to kilos" is proposed at once, without waiting on the model. */
function answerOnPage(question: string): SettingsCoachReply | null {
  const change = settingsIntent(question)
  return change ? { content: '', settingChange: change } : null
}

function preferredModelId(models: CoachModel[] | undefined) {
  const preferredId = typeof window !== 'undefined' ? window.localStorage.getItem('sgym-coach-model') : null
  return models?.find((m) => m.id === preferredId)?.id ?? models?.[0]?.id
}

function CoachText({ content }: { content: string }) {
  return (
    <div className="grid gap-2 text-sm leading-relaxed [&_a]:underline [&_code]:rounded [&_code]:bg-background/60 [&_code]:px-1 [&_ol]:list-decimal [&_ol]:pl-5 [&_strong]:font-semibold [&_ul]:list-disc [&_ul]:pl-5">
      <ReactMarkdown remarkPlugins={[remarkGfm]}>{content}</ReactMarkdown>
    </div>
  )
}

function AssistantTurn({
  reply,
  onOpenInSettings,
  onOpenPlace,
}: {
  reply: SettingsCoachReply
  onOpenInSettings: (setting: WebSettingKey) => void
  onOpenPlace: (id: string) => void
}) {
  const proposed = reply.settingChange && isWebSettingKey(reply.settingChange.setting)
    ? { ...reply.settingChange, setting: reply.settingChange.setting }
    : null
  const openPlace = !proposed && reply.openSetting ? webSettingRow(reply.openSetting) : undefined
  const openLocation = openPlace ? webSettingLocation(openPlace.id) : undefined

  return (
    <div className="grid max-w-[92%] justify-items-start gap-2">
      {reply.content.trim() && (
        <div className="rounded-2xl rounded-bl-md bg-muted px-3.5 py-2.5 text-foreground">
          <CoachText content={reply.content} />
        </div>
      )}
      {proposed && (
        <div className="w-full">
          <SettingControlCard
            setting={proposed.setting}
            proposedValue={proposed.value}
            muscle={proposed.muscle}
            updates={proposed.updates}
            showSettingsLink
            onOpenSettings={onOpenInSettings}
          />
        </div>
      )}
      {openPlace && openLocation && (
        <button
          type="button"
          onClick={() => onOpenPlace(openPlace.id)}
          className="flex items-center gap-2 rounded-2xl border border-border bg-background px-3.5 py-2.5 text-left text-sm transition hover:bg-muted"
        >
          <span className="grid gap-0.5">
            <span className="font-semibold text-foreground">Open in Settings</span>
            <span className="text-xs text-muted-foreground">{openLocation}</span>
          </span>
          <ChevronRight className="size-4 shrink-0 text-muted-foreground" />
        </button>
      )}
    </div>
  )
}

function ProfileSettingsCoachBody({
  initialRequest = '',
  snapshot,
  onOpenInSettings,
  onOpenPlace,
}: {
  initialRequest?: string
  snapshot: Record<string, unknown>
  onOpenInSettings: (setting: WebSettingKey) => void
  onOpenPlace: (id: string) => void
}) {
  const models = useQuery(api.coachModels.listAllowed, {}) as CoachModel[] | undefined
  const chat = useAction(api.coach.chat)

  const [draft, setDraft] = useState('')
  const [turns, setTurns] = useState<ChatTurn[]>([])
  const [asking, setAsking] = useState(false)
  const nextId = useRef(0)
  const autoAsked = useRef(false)
  const scroller = useRef<HTMLDivElement>(null)
  const input = useRef<HTMLTextAreaElement>(null)

  useEffect(() => {
    const element = scroller.current
    if (element) element.scrollTo({ top: element.scrollHeight, behavior: 'smooth' })
  }, [turns, asking])

  async function send(question: string) {
    const text = question.trim()
    if (!text || asking) return
    const history = turns.flatMap((turn) =>
      turn.role === 'user' ? [{ role: 'user', content: turn.content }]
        : turn.role === 'assistant' && turn.reply.content.trim() ? [{ role: 'assistant', content: turn.reply.content }]
          : [])
    setTurns((current) => [...current, { id: nextId.current++, role: 'user', content: text }])
    setDraft('')

    const onPage = answerOnPage(text)
    if (onPage) {
      setTurns((current) => [...current, { id: nextId.current++, role: 'assistant', reply: onPage }])
      return
    }
    const modelId = preferredModelId(models)
    if (!modelId) {
      setTurns((current) => [...current, { id: nextId.current++, role: 'error', content: 'Coach models are still loading or unavailable.' }])
      return
    }
    setAsking(true)
    try {
      const reply = (await chat({
        message: text,
        model: modelId,
        mode: 'settings',
        history: history.slice(-8),
        context: coachContext(snapshot),
      })) as SettingsCoachReply
      setTurns((current) => [...current, { id: nextId.current++, role: 'assistant', reply }])
    } catch (err) {
      const message = err instanceof Error ? err.message : 'Could not reach Coach.'
      setTurns((current) => [...current, { id: nextId.current++, role: 'error', content: message }])
    } finally {
      setAsking(false)
      input.current?.focus()
    }
  }

  // A search with no matches opens this sheet with the query already asked.
  useEffect(() => {
    const initial = initialRequest.trim()
    if (autoAsked.current || !initial) return
    if (!answerOnPage(initial) && !models?.length) return
    autoAsked.current = true
    void Promise.resolve().then(() => send(initial))
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [initialRequest, models])

  function handleSubmit(event: FormEvent) {
    event.preventDefault()
    void send(draft)
  }

  function handleKeyDown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing) {
      event.preventDefault()
      void send(draft)
    }
  }

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div ref={scroller} className="flex min-h-0 flex-1 flex-col gap-3 overflow-y-auto py-4">
        {turns.length === 0 && !asking && (
          <div className="m-auto grid max-w-sm justify-items-center gap-3 text-center">
            <span className="flex size-11 items-center justify-center rounded-full bg-primary/10 text-primary">
              <Sparkles className="size-5" />
            </span>
            <p className="text-sm text-muted-foreground">
              Tell Coach what to change or ask where a setting lives. You review every change before it applies.
            </p>
            <div className="flex flex-wrap justify-center gap-2">
              {SUGGESTIONS.map((suggestion) => (
                <button
                  key={suggestion}
                  type="button"
                  onClick={() => void send(suggestion)}
                  className="rounded-full border border-border px-3 py-1.5 text-xs font-medium text-foreground transition hover:bg-muted"
                >
                  {suggestion}
                </button>
              ))}
            </div>
          </div>
        )}

        {turns.map((turn) => {
          if (turn.role === 'user') {
            return (
              <div key={turn.id} className="max-w-[80%] self-end whitespace-pre-wrap rounded-2xl rounded-br-md bg-primary px-3.5 py-2.5 text-sm text-primary-foreground">
                {turn.content}
              </div>
            )
          }
          if (turn.role === 'error') {
            return (
              <p key={turn.id} role="alert" className="max-w-[92%] rounded-2xl rounded-bl-md bg-destructive/10 px-3.5 py-2.5 text-sm text-destructive">
                {turn.content}
              </p>
            )
          }
          return <AssistantTurn key={turn.id} reply={turn.reply} onOpenInSettings={onOpenInSettings} onOpenPlace={onOpenPlace} />
        })}

        {asking && (
          <div className="flex w-fit items-center gap-1 rounded-2xl rounded-bl-md bg-muted px-4 py-3" aria-label="Coach is thinking">
            {[0, 1, 2].map((dot) => (
              <span key={dot} className="size-1.5 animate-pulse rounded-full bg-muted-foreground/70" style={{ animationDelay: `${dot * 160}ms` }} />
            ))}
          </div>
        )}
      </div>

      <form onSubmit={handleSubmit} className="flex items-end gap-2 rounded-3xl border border-border bg-background p-1.5 pl-4 focus-within:border-ring">
        <textarea
          ref={input}
          rows={1}
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={handleKeyDown}
          placeholder="Message Coach"
          aria-label="Message Coach about a setting"
          className="max-h-32 min-h-8 flex-1 resize-none bg-transparent py-1.5 text-sm text-foreground outline-none [field-sizing:content] placeholder:text-muted-foreground"
        />
        <button
          type="submit"
          disabled={asking || !draft.trim()}
          aria-label="Send"
          className={cn(
            'flex size-8 shrink-0 items-center justify-center rounded-full bg-primary text-primary-foreground transition',
            'disabled:bg-muted disabled:text-muted-foreground',
          )}
        >
          <ArrowUp className="size-4" />
        </button>
      </form>
    </div>
  )
}

export function ProfileSettingsCoachSheet({
  open,
  initialRequest = '',
  snapshot,
  onOpenInSettings,
  onOpenPlace,
  onClose,
}: {
  open: boolean
  initialRequest?: string
  snapshot: Record<string, unknown>
  onApply?: (change: WebSettingChange) => Promise<void> | void
  onOpenInSettings: (setting: WebSettingKey) => void
  onOpenPlace: (id: string) => void
  onClose: () => void
}) {
  return (
    <SettingsModal
      open={open}
      onClose={onClose}
      title="Ask Coach"
      description="Change a setting or ask where to find it."
      height="min(calc(100dvh - 32px), 760px)"
      bodyClassName="flex min-h-0 flex-1 flex-col text-left"
    >
      {open && (
        <ProfileSettingsCoachBody
          key={initialRequest}
          initialRequest={initialRequest}
          snapshot={snapshot}
          onOpenInSettings={onOpenInSettings}
          onOpenPlace={onOpenPlace}
        />
      )}
    </SettingsModal>
  )
}
