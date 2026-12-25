// Coach for the demo account: real replies from the server's guest Coach,
// with a small allowance per visitor. Past it, the visitor is asked to sign in.
import { convexSiteUrl as siteUrl } from '../../lib/convex-endpoints'
import { useMemo } from 'react'
import { CoachEmptyState } from '../coach/CoachEmptyState'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ChatApp, createHistoryStore, type ChatAppProps, type ChatModelOption, type ChatTransport } from '@sgym/chat'
import { readCoachStream } from '../../../../shared/coach/stream'
import { McpUiRenderer } from '../../components/McpUiRenderer'
import { useCoachWorkoutActions } from '../coach/useCoachWorkoutActions'
import { requestDemoSignIn } from './demo'

/** Replies a visitor gets before the demo asks them to sign in. */
export const DEMO_COACH_MESSAGES = 3
const MAX_MESSAGE_CHARS = 600
const MAX_HISTORY_MESSAGES = 6
const USES_KEY = 'sgym-demo-coach-uses'
const HISTORY_KEY = 'sgym-demo-coach-v1'

// Demo chats start fresh on every visit.
try { window.localStorage.removeItem(HISTORY_KEY) } catch { /* Storage may be unavailable. */ }
const history = createHistoryStore(HISTORY_KEY)

/** Shown before the server's guest list loads, so a model is chosen when Coach first renders. */
const STARTING_MODELS: ChatModelOption[] = [{ id: 'openai/gpt-6-luna', label: 'GPT-6 Luna' }]

/** Counted per browser and week, so a reload does not reset the allowance. */
function usesThisWeek() {
  const week = Math.floor(Date.now() / (7 * 86_400_000))
  try {
    const stored = JSON.parse(window.localStorage.getItem(USES_KEY) ?? 'null') as { week: number; count: number } | null
    return { week, count: stored?.week === week ? stored.count : 0 }
  } catch {
    return { week, count: 0 }
  }
}

function recordUse() {
  const { week, count } = usesThisWeek()
  try { window.localStorage.setItem(USES_KEY, JSON.stringify({ week, count: count + 1 })) } catch { /* Storage may be unavailable. */ }
}

function demoTransport(models: readonly ChatModelOption[], getContext: () => string | undefined): ChatTransport {
  return {
    async stream(request, emit, signal) {
      if (!siteUrl) throw new Error('Coach is not configured for this environment.')
      if (usesThisWeek().count >= DEMO_COACH_MESSAGES) {
        const message = `The demo includes ${DEMO_COACH_MESSAGES} Coach replies. Sign in to keep chatting.`
        requestDemoSignIn(message)
        throw new Error(message)
      }
      if (!models.some((model) => model.id === request.model)) throw new Error('This model is not available in the demo.')
      const messages = request.messages.map((message) => ({ role: message.role, content: message.content }))
      const latest = messages.at(-1)
      if (!latest || latest.role !== 'user' || !latest.content.trim()) throw new Error('A message is required.')
      if (latest.content.length > MAX_MESSAGE_CHARS) throw new Error(`Demo messages are limited to ${MAX_MESSAGE_CHARS} characters.`)
      recordUse()
      const response = await fetch(`${siteUrl}/coach/stream`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          message: latest.content,
          history: messages.slice(0, -1).slice(-MAX_HISTORY_MESSAGES),
          model: request.model,
          timeZone: request.timeZone,
          context: getContext(),
        }),
        credentials: 'omit',
        signal,
      })
      if (!response.ok || !response.body) {
        const error = await response.json().catch(() => ({})) as { error?: string }
        throw new Error(error.error ?? `Coach request failed (${response.status}).`)
      }
      for await (const event of readCoachStream(response.body, signal)) {
        if (event.type === 'chunk') emit({ type: 'text', text: event.content })
        if (event.type === 'activity' && event.activity.type === 'failed') throw new Error(typeof event.activity.message === 'string' ? event.activity.message : 'Coach could not respond.')
        if (event.type === 'done') {
          const followUps = event.result.followUps
          if (Array.isArray(followUps)) emit({ type: 'followups', items: followUps.filter((item): item is string => typeof item === 'string').slice(0, 3) })
          emit({ type: 'settled' })
          emit({ type: 'done' })
        }
      }
    },
  }
}

export function DemoCoachChat(props: ChatAppProps) {
  const loaded = useQuery(anyApi.coachModels.listAllowedForGuest, {}) as ChatModelOption[] | undefined
  const models = loaded?.length ? loaded : STARTING_MODELS
  const actions = useCoachWorkoutActions(false)
  const context = actions.sessionContext
  const transport = useMemo(() => demoTransport(models, () => (context ? JSON.stringify({ workout: context }) : undefined)), [models, context])
  const renderReply = (message: { content: string }, streaming: boolean) => <div className="assistant-markdown space-y-3">
    <McpUiRenderer content={message.content} streaming={streaming} mentions={props.mentions}
      onAddExercise={streaming ? undefined : actions.addExercise}
      onImportPlan={streaming ? undefined : actions.importPlan}
      hasActiveWorkout={actions.hasActiveWorkout}
      onOpenSession={actions.openSession}
      onSelectExercise={streaming ? undefined : actions.selectExercise} />
  </div>
  return <ChatApp {...props} renderEmpty={send => <CoachEmptyState send={send} />} transport={transport} historyStore={history} retryEnabled={false}
    modelOptions={models} imagesEnabled={false} renderReply={renderReply}
    notice={actions.notice || `Demo: ${DEMO_COACH_MESSAGES} Coach replies, on a sample account.`} />
}
