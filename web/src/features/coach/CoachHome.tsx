import { readCoachStream } from '../../../../shared/coach/stream'
import type { ImportWorkoutPlan } from '../sessions/planned-workout'
import { ChatStylePicker, ShadcnChat, type ChatStyle } from './ShadcnChat'
import { useCoachWorkoutActions } from './useCoachWorkoutActions'
import { useAppearance } from '../../app/appearance'
import { appHref } from '../../app-paths'
import { useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { Component, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import {
  RoundedDrawer,
  RoundedDrawerBody,
  RoundedDrawerClose,
  RoundedDrawerContent,
  RoundedDrawerTitle,
} from 'rounded-drawer'
import sgymLogo from '../../../../shared/assets/sgym_logo.jpg'
import {
  ArrowDown,
  ArrowUp,
  Check,
  ChevronDown,
  CircleCheck,
  Ellipsis,
  Maximize2,
  MessageCircle,
  Plus,
  RotateCcw,
  Square,
  Trash2,
  X,
} from 'lucide-react'
import { useAuthToken } from '@convex-dev/auth/react'
import { navigate } from '../../navigation'
import { Button } from '../../components/ui/button'
import { McpUiRenderer } from '../../components/McpUiRenderer'
import { ProgressChart, type ProgressChartProps } from '../../components/mcp-ui'
import { Bubble, BubbleContent } from '../../components/ui/bubble'
import { Message, MessageContent, MessageFooter } from '../../components/ui/message'
import { MessageScroller, MessageScrollerButton, MessageScrollerContent, MessageScrollerProvider, MessageScrollerViewport } from '../../components/ui/message-scroller'
import { ProgressiveBlur } from '../../components/ProgressiveBlur'
import { ActivityCheckIcon, ActivityDumbbellIcon, ActivityStarIcon, ActivityToolIcon } from '../../components/AssistantActivityIcons'
import { convexSiteUrl } from '../../lib/convex-endpoints'
import { CopyIconSwap } from '../../components/icons/CopyIcon'
import { ProfileAvatar, getProfileImageUrl } from '../home/HomeSections'

const api = anyApi

function getTimeZone() {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'America/New_York'
  } catch {
    return 'America/New_York'
  }
}

class SoftQueryErrorBoundary extends Component<{ children: ReactNode; fallback: ReactNode }, { hasError: boolean }> {
  state = { hasError: false }
  static getDerivedStateFromError() { return { hasError: true } }
  render() { return this.state.hasError ? this.props.fallback : this.props.children }
}

export function CoachHome({ isGuest = false, onExitGuest }: { isGuest?: boolean; onExitGuest?: () => void } = {}) {
  const workout = useCoachWorkoutActions(isGuest)
  const [assistantWidth, setAssistantWidth] = useState(720)
  const [chatStyle, setChatStyle] = useState<ChatStyle>(() => {
    try { return window.localStorage.getItem('sgym-chat-style') === 'shadcn' ? 'shadcn' : 'classic' } catch { return 'classic' }
  })
  const changeChatStyle = (value: ChatStyle) => {
    setChatStyle(value)
    try { window.localStorage.setItem('sgym-chat-style', value) } catch { /* The style still applies for this visit. */ }
  }
  const [isDark] = useAppearance()
  const currentUser = useQuery(api.users.me, isGuest ? 'skip' : {})


  const userKey = isGuest
    ? 'guest'
    : String((currentUser as { _id?: unknown; email?: unknown } | null | undefined)?._id ?? (currentUser as { email?: unknown } | null | undefined)?.email ?? 'anonymous')

  return <div className={chatStyle === 'shadcn' ? 'shadcn-chat' : 'coach-home-shell'} data-theme={isDark ? 'dark' : 'light'}>
    {chatStyle === 'classic' && <><ProgressiveBlur position="top" /><ProgressiveBlur position="bottom" /></>}
    <AssistantPanel
      open
      width={assistantWidth}
      onWidthChange={setAssistantWidth}
      onClose={() => {
        if (isGuest) onExitGuest?.()
        else navigate('/dashboard')
      }}
      variant="page"
      chatStyle={chatStyle}
      isGuest={isGuest}
      userKey={userKey}
      sessionContext={workout.sessionContext}
      notice={workout.notice}
      onAddExercise={isGuest ? undefined : workout.addExercise}
      onImportPlan={isGuest ? undefined : workout.importPlan}
      hasActiveWorkout={workout.hasActiveWorkout}
      onSelectExercise={workout.selectExercise}
      onOpenSession={isGuest ? undefined : workout.openSession}
      pageHeader={(menu) => chatStyle === 'shadcn' ? <div className="flex h-[68px] items-center justify-end border-b border-border px-8"><ChatStylePicker value={chatStyle} onChange={changeChatStyle} /></div> : <header className="coach-home-brand" aria-label="SGym navigation">
      <div className="coach-home-brand-left">
        <a href={appHref("/dashboard")} className="coach-home-brand-link" aria-label="Open dashboard">
          <div className="brand-mark"><img src={sgymLogo} alt="" /></div>
          <span className="coach-home-brand-title">SGym</span>
        </a>
      </div>
      <div className="coach-home-menu"><ChatStylePicker value={chatStyle} onChange={changeChatStyle} />{menu}</div>
      {isGuest
        ? <button type="button" className="coach-home-sign-in" onClick={() => onExitGuest?.()}>Sign in</button>
        : <ProfileAvatar name={currentUser?.name} email={currentUser?.email} imageUrl={getProfileImageUrl(currentUser as Record<string, unknown> | null | undefined)} />}
    </header>} />
  </div>
}

type AssistantToolTrace = { tool: string; query: string; returned: string; ms?: number; selectedBy?: 'jev' | 'coach' }
type AssistantTokenUsage = { input: number; output: number }
type CoachActivityStep = { kind: 'jev' | 'tool' | 'response'; title: string; tool?: string; confidence?: number; resultBytes?: number; result?: string; detail?: string; status: 'running' | 'done' | 'error'; startedAt?: number; ms?: number; args?: string; selectionPending?: boolean }
type CoachActivity = { steps: CoachActivityStep[]; finished?: boolean }
type CoachActivityEvent =
  | { type: 'jev_start' }
  | { type: 'jev_done'; tool: string | null; ms: number; confidence?: number; unavailable?: boolean }
  | { type: 'tool_selected'; tool: string; args: string; selectedBy: 'coach' }
  | { type: 'tool_arguments'; tool: string; args: string }
  | { type: 'tool_start'; tool: string; args: Record<string, unknown>; selectedBy: 'jev' | 'coach'; confidence?: number }
  | { type: 'tool_done'; tool: string; ms: number; selectedBy: 'jev' | 'coach'; resultBytes?: number; result?: string; error?: string }
  | { type: 'ui'; chart: ProgressChartProps }
  | { type: 'response_start' }
  | { type: 'response_done' }
  | { type: 'failed'; message: string }
type AssistantMessage = { id: string; role: 'assistant' | 'user'; content: string; error?: string; charts?: ProgressChartProps[]; traces?: AssistantToolTrace[]; activity?: CoachActivity; usage?: AssistantTokenUsage; model?: string; responseDuration?: number; followUps?: string[] }

function findLastActivityStep(steps: CoachActivityStep[], predicate: (step: CoachActivityStep) => boolean) {
  for (let index = steps.length - 1; index >= 0; index -= 1) {
    if (predicate(steps[index])) return steps[index]
  }
  return undefined
}

function hasToolArguments(args?: string) {
  if (!args?.trim()) return false
  try {
    const parsed: unknown = JSON.parse(args)
    if (parsed && typeof parsed === 'object') return Object.keys(parsed).length > 0
    return parsed !== undefined && parsed !== null
  } catch {
    return true
  }
}

function formatToolArgumentSummary(tool?: string, args?: string) {
  if (!tool || !hasToolArguments(args)) return undefined
  let values: Record<string, unknown>
  try {
    values = JSON.parse(args!) as Record<string, unknown>
  } catch {
    return undefined
  }
  const parts: string[] = []
  if (typeof values.days === 'number') parts.push(`for ${values.days} ${values.days === 1 ? 'day' : 'days'}`)
  if (typeof values.limit === 'number') parts.push(`limit ${values.limit}`)
  if (typeof values.exerciseName === 'string') parts.push(`exercise ${values.exerciseName}`)
  if (typeof values.muscle === 'string') parts.push(`muscle ${values.muscle}`)
  const known = new Set(['days', 'limit', 'exerciseName', 'muscle'])
  for (const [key, value] of Object.entries(values)) {
    if (known.has(key) || value == null || typeof value === 'object') continue
    const label = key.replace(/([A-Z])/g, ' $1').toLowerCase()
    parts.push(`${label}: ${String(value)}`)
  }
  return parts.length ? parts.join(' · ') : undefined
}
type CoachThread = { id: string; title: string; messages: AssistantMessage[]; createdAt: number; updatedAt: number }
type CoachModelOption = { id: string; label: string; tag?: string }
const fallbackCoachModels: CoachModelOption[] = [
  { id: 'openai/gpt-6-luna', label: 'GPT-6 Luna', tag: 'Flagship' },
  { id: 'anthropic/claude-haiku-5.5', label: 'Claude Haiku 5.5' },
  { id: 'meta/muse-spark-1.3-contributor', label: 'Muse Spark 1.3 Contributor' },
  { id: 'openai/gpt-5.4-nano', label: 'GPT-5.4 Nano', tag: 'Fast' },
  { id: 'openai/gpt-5-nano', label: 'GPT-5 Nano', tag: 'Fast' },
  { id: 'openai/gpt-oss-120b:nitro', label: 'GPT-OSS 120B Nitro', tag: 'Fast' },
  { id: 'upstage/solar-mini4', label: 'Solar Mini 4', tag: 'Fast' },
  { id: 'google/gemini-3.5-flash-lite', label: 'Gemini 3.5 Flash Lite', tag: 'Lite' },
  { id: 'deepseek/deepseek-v3.2', label: 'DeepSeek V3.2', tag: 'Open' },
  { id: 'qwen/qwen3-30b-a3b', label: 'Qwen3 30B A3B', tag: 'Open' },
  { id: 'openrouter/free', label: 'OpenRouter Free', tag: 'Free' },
]
const guestAllowedModelIds = new Set([
  'openai/gpt-6-luna',
  'openai/gpt-5.4-nano',
  'openai/gpt-oss-120b:nitro',
  'upstage/solar-mini4',
  'openrouter/free',
])
const fallbackGuestCoachModels: CoachModelOption[] = fallbackCoachModels.filter((model) => guestAllowedModelIds.has(model.id))

function getCoachModelTag(item: CoachModelOption): string {
  if (item.tag) return item.tag
  const idLower = item.id.toLowerCase()
  const labelLower = item.label.toLowerCase()
  if (idLower.includes('free') || labelLower.includes('free')) return 'Free'
  if (idLower.includes('luna') || idLower.includes('opus') || idLower.includes('5.6')) return 'Flagship'
  if (idLower.includes('lite') || idLower.includes('nano')) return 'Lite'
  if (idLower.includes('flash') || idLower.includes('mini')) return 'Fast'
  if (idLower.includes('sonnet') || idLower.includes('reason') || idLower.includes('r1')) return 'Reasoning'
  if (idLower.includes('deepseek') || idLower.includes('qwen')) return 'Open'
  return 'Smart'
}
const coachModelStorageKey = 'sgym-coach-model'
const coachThreadsStoragePrefix = 'sgym-coach-threads-v1'

const uiDemoPrompt = 'Show me a complete SGym UI demo using my current data. Include one body map for a recent exercise, one progress chart, one exercise list, one session overview, one muscle usage graph, and one weekly targets card. Call the required SGym tools first and use only the returned data.'
const shortUiDemoPrompt = 'Show me a full SGym UI demo'
const hardCodedDemoResponse = `Here is a sample SGym dashboard response with every inline component:

:::sgym-ui session-overview
{"sessionId":"demo_session","title":"Chest & Triceps","date":"Yesterday, 5:45 PM","duration":"48m","totalSets":7,"exercises":[{"name":"Flat Bench Press (Barbell)","exerciseType":"barbell","icon":"ExerciseIcons/benchpress","sets":5,"details":"4@135lb, 3@185lb, 1@245lb, 1@270lb, 5@235lb"},{"name":"Tricep Overhead Extensions (Cable)","exerciseType":"cable","icon":"ExerciseIcons/tricepoverheadextension","sets":2,"details":"10@70lb, 8@100lb"}]}
:::
:::sgym-ui body-map
{"title":"Demo exercise anatomy","muscles":[{"name":"Upper Chest","activation":100,"role":"primary"},{"name":"Triceps","activation":70,"role":"secondary"}],"note":"Keep the movement controlled and stop if you feel sharp pain."}
:::
:::sgym-ui progress-chart
{"title":"Demo bench press progress","metric":"Estimated 1RM","unit":"lb","points":[{"label":"Week 1","value":145},{"label":"Week 2","value":155},{"label":"Week 3","value":165}]}
:::
:::sgym-ui exercise-list
{"title":"Top Upper Chest exercises","muscle":"Upper Chest","items":[{"id":"demo_incline_db","name":"Incline Dumbbell Press","exerciseType":"strength","icon":"ExerciseIcons/benchpress","activationPercent":85,"usageInfo":"3 days ago · Best: 8@80lb"},{"id":"demo_incline_bb","name":"Incline Barbell Bench Press","exerciseType":"strength","icon":"ExerciseIcons/benchpress","activationPercent":80,"usageInfo":"2 weeks ago · Best: 5@185lb"},{"id":"demo_cable_fly","name":"Low-to-High Cable Fly","exerciseType":"strength","icon":"ExerciseIcons/cable","activationPercent":75,"usageInfo":"Nov 8, 2025 · Best: 12@30lb"}]}
:::
:::sgym-ui muscle-usage
{"title":"Demo muscle usage","period":"This week","items":[{"name":"Chest","sets":10,"activation":9},{"name":"Triceps","sets":7,"activation":6},{"name":"Shoulders","sets":5,"activation":4}]}
:::
:::sgym-ui weekly-targets
{"title":"Demo weekly targets","items":[{"name":"Chest","currentSets":10,"targetSets":12},{"name":"Back","currentSets":8,"targetSets":10},{"name":"Legs","currentSets":6,"targetSets":10}]}
:::
`

function getSavedCoachModel(models: CoachModelOption[] = fallbackCoachModels) {
  const savedModel = window.localStorage.getItem(coachModelStorageKey)
  if (savedModel && models.some((item) => item.id === savedModel)) return savedModel
  if (savedModel) return savedModel
  return models[0]?.id ?? fallbackCoachModels[0].id
}

function coachModelDisplayName(rawId: string | null | undefined, models: CoachModelOption[] = fallbackCoachModels): string | null {
  if (!rawId || !rawId.trim()) return null
  const trimmed = rawId.trim()
  const exact = models.find((item) => item.id.toLowerCase() === trimmed.toLowerCase())
  if (exact) return exact.label
  const lastSegment = trimmed.split('/').at(-1) ?? trimmed
  const segmentMatch = models.find((item) => (item.id.split('/').at(-1) ?? item.id).toLowerCase() === lastSegment.toLowerCase())
  if (segmentMatch) return segmentMatch.label
  const isFree = lastSegment.includes(':free')
  const cleaned = lastSegment.replace(':free', '')
  const result = cleaned.split('-').map((part) => /^\d/.test(part) ? part : part.charAt(0).toUpperCase() + part.slice(1)).join(' ')
  return isFree ? `${result} (Free)` : result
}

function newMessageId() {
  return typeof crypto !== 'undefined' && 'randomUUID' in crypto ? crypto.randomUUID() : `msg_${Date.now()}_${Math.floor(Math.random() * 1e9)}`
}

function newCoachThread(): CoachThread {
  const now = Date.now()
  return { id: newMessageId(), title: 'New chat', messages: [], createdAt: now, updatedAt: now }
}

function threadTitleFor(text: string) {
  const normalized = text.trim().replace(/\s+/g, ' ')
  return normalized.slice(0, 42) + (normalized.length > 42 ? '…' : '')
}

function threadsKeyFor(userKey: string) {
  return `${coachThreadsStoragePrefix}.${userKey}`
}

function loadCoachThreads(userKey: string): CoachThread[] {
  try {
    const raw = window.localStorage.getItem(threadsKeyFor(userKey))
    if (!raw) return [newCoachThread()]
    const parsed = JSON.parse(raw) as CoachThread[]
    if (!Array.isArray(parsed) || parsed.length === 0) return [newCoachThread()]
    const threads = parsed
      .filter((thread) => thread && typeof thread.id === 'string' && Array.isArray(thread.messages))
      .map((thread) => ({
        ...thread,
        messages: thread.messages.map((message) => {
          if (!message.activity || message.activity.finished) return message
          return {
            ...message,
            activity: {
              ...message.activity,
              finished: true,
              steps: message.activity.steps.map((step) => step.status === 'running'
                ? { ...step, status: 'error' as const, detail: 'Interrupted when the page was closed.' }
                : step),
            },
          }
        }),
      }))
    window.localStorage.setItem(threadsKeyFor(userKey), JSON.stringify(threads))
    return threads.length ? threads : [newCoachThread()]
  } catch {
    return [newCoachThread()]
  }
}

function formatResponseDuration(seconds: number) {
  if (seconds < 1) return `${Math.max(1, Math.round(seconds * 1000))} ms`
  return `${seconds.toFixed(1)} s`
}

function formatDataSize(bytes: number) {
  if (bytes < 1024) return `${bytes} B received`
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB received`
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB received`
}

function formatTokenCount(count: number) {
  if (count >= 1000) return `${(count / 1000).toFixed(1)}k`
  return `${count}`
}

function isDemoPrompt(text: string) {
  const normalized = text.trim().toLowerCase()
  return normalized === uiDemoPrompt.toLowerCase() || normalized === shortUiDemoPrompt.toLowerCase()
}

function formatRelativeTime(timestamp: number) {
  const diffMs = Date.now() - timestamp
  if (diffMs < 60 * 1000) return 'Just now'
  const minutes = Math.floor(diffMs / (60 * 1000))
  if (minutes < 60) return `${minutes}m ago`
  const hours = Math.floor(minutes / 60)
  if (hours < 24) return `${hours}h ago`
  const days = Math.floor(hours / 24)
  if (days < 7) return `${days}d ago`
  return new Date(timestamp).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })
}

function pendingUiTypeForActivity(activity?: CoachActivity): string | undefined {
  if (!activity || activity.finished) return undefined
  const tool = [...activity.steps].reverse().find((step) => step.kind === 'tool')?.tool
  const uiTypes: Record<string, string> = {
    sgym_bodymap: 'body-map',
    sgym_exercise_list: 'exercise-list',
    sgym_workout_recommendation: 'exercise-list',
    sgym_training_load: 'progress-chart',
    sgym_weekly_focus: 'weekly-targets',
    sgym_recent_sessions: 'session-overview',
  }
  return tool ? uiTypes[tool] : undefined
}

function AssistantMarkdown({ content, streaming, pendingBlockType, onAddExercise, onImportPlan, hasActiveWorkout, onOpenSession, onSelectExercise }: { content: string; streaming?: boolean; pendingBlockType?: string; onAddExercise?: (name: string) => void; onImportPlan?: ImportWorkoutPlan; hasActiveWorkout?: boolean; onOpenSession?: (sessionId?: string) => void; onSelectExercise?: (item: { name: string }) => void }) {
  return <McpUiRenderer content={content} streaming={streaming} pendingBlockType={pendingBlockType} onAddExercise={onAddExercise} onImportPlan={onImportPlan} hasActiveWorkout={hasActiveWorkout} onOpenSession={onOpenSession} onSelectExercise={onSelectExercise} />
}

/** True when the trace only says the request failed, which the error card already shows. */
function isFailureOnlyActivity(activity: CoachActivity) {
  return activity.steps.every((step) => step.kind === 'response' && step.status === 'error')
}

function formatToolName(tool: string) {
  return tool.replace(/^sgym_/, '').replaceAll('_', ' ')
}

function applyCoachActivity(activity: CoachActivity | undefined, event: CoachActivityEvent): CoachActivity {
  const steps = (activity?.steps ?? []).map((step) => ({ ...step }))
  if (event.type === 'jev_start') {
    steps.push({ kind: 'jev', title: 'Picking an appropriate tool call', status: 'running', startedAt: Date.now() })
  } else if (event.type === 'jev_done') {
    const step = findLastActivityStep(steps, (item) => item.kind === 'jev' && item.status === 'running')
    if (step) {
      step.status = 'done'
      step.ms = event.ms
      step.tool = event.tool ?? undefined
      step.confidence = event.confidence
      step.title = event.tool
        ? `Jev returned ${formatToolName(event.tool)} tool call`
        : event.unavailable ? 'Jev unavailable' : 'Jev did not select a tool'
      step.detail = event.tool ? undefined : 'Continuing with Coach tool selection'
    }
    if (step) step.ms = event.ms
  } else if (event.type === 'tool_selected') {
    steps.push({
      kind: 'tool', title: `Coach selected ${formatToolName(event.tool)}`, tool: event.tool,
      detail: 'Selected by Coach · Preparing arguments', args: event.args,
      status: 'running', startedAt: Date.now(), selectionPending: true,
    })
  } else if (event.type === 'tool_arguments') {
    const step = findLastActivityStep(steps, (item) => item.kind === 'tool' && item.status === 'running' && Boolean(item.selectionPending) && item.tool === event.tool)
    if (step) step.args = event.args
  } else if (event.type === 'tool_start') {
    const selectedStep = findLastActivityStep(steps, (item) => item.kind === 'tool' && item.status === 'running' && Boolean(item.selectionPending) && item.tool === event.tool)
    if (selectedStep) {
      selectedStep.selectionPending = false
      selectedStep.title = `Running ${formatToolName(event.tool)}`
      selectedStep.detail = `Selected by Coach${event.confidence === undefined ? '' : ` · ${Math.round(event.confidence * 100)}% confidence`}`
      selectedStep.args = JSON.stringify(event.args, null, 2)
      selectedStep.startedAt = Date.now()
    } else {
      steps.push({
        kind: 'tool',
        title: `Running ${formatToolName(event.tool)}`,
        tool: event.tool,
        detail: `Selected by ${event.selectedBy === 'jev' ? 'Jev' : 'Coach'}${event.confidence === undefined ? '' : ` · ${Math.round(event.confidence * 100)}% confidence`}`,
        args: JSON.stringify(event.args, null, 2),
        status: 'running',
        startedAt: Date.now(),
      })
    }
  } else if (event.type === 'tool_done') {
    const step = findLastActivityStep(steps, (item) => item.kind === 'tool' && item.status === 'running' && item.title === `Running ${formatToolName(event.tool)}`)
    if (step) {
      step.status = event.error ? 'error' : 'done'
      step.ms = event.ms
      step.resultBytes = event.resultBytes
      step.result = event.result
      const toolName = formatToolName(event.tool)
      step.title = event.error ? `${toolName.charAt(0).toUpperCase()}${toolName.slice(1)} failed` : `${toolName.charAt(0).toUpperCase()}${toolName.slice(1)} received`
      step.detail = event.error
    }
  } else if (event.type === 'response_start') {
    steps.push({ kind: 'response', title: 'Writing the response', status: 'running', startedAt: Date.now() })
  } else if (event.type === 'response_done') {
    const step = findLastActivityStep(steps, (item) => item.kind === 'response' && item.status === 'running')
    if (step) step.status = 'done'
  } else if (event.type === 'failed') {
    const step = findLastActivityStep(steps, (item) => item.status === 'running')
    if (step) {
      step.status = 'error'
      step.title = `Failed: ${step.title.replace(/^Running /, '')}`
      step.detail = event.message
    } else {
      const previousFailure = findLastActivityStep(steps, (item) => item.status === 'error')
      if (previousFailure) previousFailure.detail = event.message
      else steps.push({ kind: 'response', title: 'Request failed', detail: event.message, status: 'error' })
    }
  }
  const finished = event.type === 'response_done' || event.type === 'failed'
  return { steps, ...(finished ? { finished: true } : {}) }
}

function ResponsePreparingIndicator({ elapsedMs }: { elapsedMs: number }) {
  return <span className="assistant-response-preparing" role="status">
    <span className="assistant-response-pixels" aria-hidden="true">
      {Array.from({ length: 9 }, (_, index) => {
        const row = Math.floor(index / 3)
        const col = index % 3
        const delay = (col + Math.abs(row - 1)) * 90
        return <span key={index} style={{ animationDelay: `${delay}ms` }} />
      })}
    </span>
    <span className="assistant-response-preparing-label">Writing the response</span>
    <time className="assistant-response-preparing-time">{formatResponseDuration(elapsedMs / 1000)}</time>
  </span>
}

function ToolResultDisclosure({ result, children }: { result: string; children: ReactNode }) {
  const [open, setOpen] = useState(false)
  return <div className={`assistant-activity-result${open ? ' is-open' : ''}`}>
    <button type="button" className="assistant-activity-result-toggle" aria-expanded={open} onClick={() => setOpen((current) => !current)}>
      {children}
      <ChevronDown size={12} aria-hidden="true" />
    </button>
    <div className="assistant-activity-result-collapse" aria-hidden={!open}>
      <div className="assistant-activity-result-content"><pre>{result}</pre></div>
    </div>
  </div>
}

function AssistantActivityTrace({ activity, responseDuration, modelName, usage }: { activity: CoachActivity; responseDuration?: number; modelName?: string | null; usage?: AssistantTokenUsage }) {
  const [now, setNow] = useState(0)
  const [expanded, setExpanded] = useState(!activity.finished)
  const trayRef = useRef<HTMLDivElement>(null)
  const releaseAnchorRef = useRef<(() => void) | null>(null)
  const changeExpanded = useCallback((next: boolean, automatic = false) => {
    releaseAnchorRef.current?.()
    const tray = trayRef.current
    if (!tray || tray.classList.contains('is-expanded') === next) return
    // User toggles follow the normal document layout. Only automatic closing
    // compensates for the height change to preserve the reading position.
    if (!automatic || next) {
      setExpanded(next)
      return
    }
    let scroller = tray.parentElement
    while (scroller && !(/auto|scroll/.test(getComputedStyle(scroller).overflowY) && scroller.scrollHeight > scroller.clientHeight)) {
      scroller = scroller.parentElement
    }
    if (scroller === document.documentElement || scroller === document.body) scroller = null
    const scrollElement = scroller ?? (document.scrollingElement as HTMLElement)
    const collapseHeight = tray.querySelector('.assistant-trace-collapse')?.getBoundingClientRect().height ?? 0
    // At the top of the document there is no scroll space to absorb the
    // collapse. Keep the tray open rather than displacing the answer.
    if (automatic && !next && scrollElement.scrollTop < collapseHeight) return
    const anchor = tray.nextElementSibling ?? tray
    const anchorEdge = () => anchor === tray ? tray.getBoundingClientRect().bottom : anchor.getBoundingClientRect().top
    const target = anchorEdge()
    const viewportBottom = scroller ? scroller.getBoundingClientRect().bottom : window.innerHeight
    if (target <= viewportBottom) {
      tray.dataset.scrollAnchoring = 'true'
      const observer = new ResizeObserver(() => {
        const delta = anchorEdge() - target
        if (Math.abs(delta) > 0.5) scrollElement.scrollTo({ top: scrollElement.scrollTop + delta, behavior: 'instant' })
      })
      const release = () => {
        observer.disconnect()
        window.clearTimeout(timeout)
        delete tray.dataset.scrollAnchoring
        document.removeEventListener('wheel', release)
        document.removeEventListener('touchmove', release)
        document.removeEventListener('keydown', release)
        releaseAnchorRef.current = null
      }
      const timeout = window.setTimeout(release, 350)
      observer.observe(tray)
      document.addEventListener('wheel', release, { passive: true })
      document.addEventListener('touchmove', release, { passive: true })
      document.addEventListener('keydown', release)
      releaseAnchorRef.current = release
    }
    setExpanded(next)
  }, [])
  useEffect(() => () => releaseAnchorRef.current?.(), [])
  const running = !activity.finished
  const activeStep = findLastActivityStep(activity.steps, (step) => step.status === 'running')
  const failedStep = findLastActivityStep(activity.steps, (step) => step.status === 'error')
  const doneTools = activity.steps.filter((step) => step.kind === 'tool' && step.status !== 'running').length
  const elapsed = activity.steps.reduce((sum, step) => sum + (step.ms ?? 0), 0)
  useEffect(() => {
    if (!running) return
    const timer = window.setInterval(() => setNow(Date.now()), 250)
    return () => window.clearInterval(timer)
  }, [running])
  useEffect(() => {
    changeExpanded(running, true)
  }, [running, changeExpanded])

  const summary = running
    ? activeStep?.title ?? 'Preparing the response'
    : failedStep
      ? failedStep.title
      : `${doneTools ? `Ran ${doneTools} ${doneTools === 1 ? 'tool' : 'tools'}` : 'Jev routing complete'} · ${formatResponseDuration(elapsed / 1000)}${responseDuration === undefined ? '' : ` · ${formatResponseDuration(responseDuration)} total`}`
  const isPreparingResponse = running && (!activeStep || activeStep.kind === 'response')
  const responseElapsed = activeStep?.startedAt ? Math.max(0, now - activeStep.startedAt) : 0
  const visibleSteps = activity.steps.filter((step) => !(isPreparingResponse && step.kind === 'response' && step.status === 'running'))
  return <div ref={trayRef} className={`assistant-tool-traces assistant-activity-trace${expanded ? ' is-expanded' : ''}`}>
    <button type="button" className="assistant-traces-heading" aria-expanded={expanded} onClick={() => changeExpanded(!expanded)}>
      {!isPreparingResponse && <ActivityStarIcon />}
      {isPreparingResponse ? <ResponsePreparingIndicator elapsedMs={responseElapsed} /> : <span>{summary}</span>}
      <ChevronDown size={13} aria-hidden="true" />
    </button>
    <div className="assistant-trace-collapse" aria-hidden={!expanded}>
      <div className="assistant-trace-collapse-inner">
      <div className="assistant-trace-list" aria-live="polite">
      <button
        type="button"
        className="assistant-trace-rail"
        aria-label="Collapse tool activity"
        aria-expanded={expanded}
        tabIndex={expanded ? 0 : -1}
        onClick={() => changeExpanded(false)}
      />
      {visibleSteps.map((step, index) => {
        const duration = step.ms ?? (step.startedAt ? Math.max(0, now - step.startedAt) : undefined)
        const isCompletedWorkoutRecommendation = step.kind === 'tool' && step.tool === 'sgym_workout_recommendation' && step.status === 'done'
        const oldJevDetail = step.kind === 'jev' ? step.detail?.match(/^Jev returned (.+?) · (\d+(?:\.\d+)?)% confidence$/) : null
        const jevTool = step.tool ?? oldJevDetail?.[1]
        const jevConfidence = step.confidence ?? (oldJevDetail ? Number(oldJevDetail[2]) / 100 : undefined)
        const title = step.kind === 'jev' && jevTool ? `Jev returned ${formatToolName(jevTool)} tool call` : step.title
        const detail = step.kind === 'jev' && jevTool ? undefined : step.detail
        const argsSummary = step.kind === 'tool' ? formatToolArgumentSummary(step.tool, step.args) : undefined
        const responseMeta = step.kind === 'response' && (modelName || usage)
        return <div className="assistant-activity-row" key={`${step.kind}-${index}`} style={{ animationDelay: `${index * 45}ms` }}>
          <span className={`assistant-activity-status is-${step.status}${isCompletedWorkoutRecommendation ? ' is-workout-recommendation' : ''}`} aria-hidden="true">
            {isCompletedWorkoutRecommendation
              ? <ActivityDumbbellIcon />
              : step.status === 'running' ? <span className="assistant-activity-pixels">{Array.from({ length: 9 }, (_, pixel) => <i key={pixel} style={{ animationDelay: `${(pixel % 3 + Math.abs(Math.floor(pixel / 3) - 1)) * 90}ms` }} />)}</span> : step.status === 'error' ? '!' : step.kind === 'tool' ? <ActivityToolIcon /> : <ActivityCheckIcon />}
          </span>
          <div className="assistant-activity-copy">
            <div className="assistant-activity-heading">
              {step.result
                ? <ToolResultDisclosure result={step.result}><span className="assistant-activity-titleline"><span className="assistant-activity-title">{title}</span>{argsSummary && <span className="assistant-activity-args-summary">{argsSummary}</span>}</span></ToolResultDisclosure>
                : <span className="assistant-activity-titleline"><span className="assistant-activity-title">{title}</span>{argsSummary && <span className="assistant-activity-args-summary">{argsSummary}</span>}</span>}
              {(duration !== undefined || jevConfidence !== undefined || step.resultBytes !== undefined || responseMeta) && <span className="assistant-activity-meta">
                {duration !== undefined && <time className="assistant-activity-time">{formatResponseDuration(duration / 1000)}</time>}
                {jevConfidence !== undefined && <span className="assistant-activity-confidence">{Math.round(jevConfidence * 100)}% confidence</span>}
                {step.resultBytes !== undefined && <span className="assistant-activity-size">{formatDataSize(step.resultBytes)}</span>}
                {responseMeta && modelName && <span className="assistant-activity-model">{modelName}</span>}
                {responseMeta && usage && <span className="assistant-activity-tokens">Input {formatTokenCount(usage.input)} · Output {formatTokenCount(usage.output)}</span>}
              </span>}
            </div>
            {detail && <span className="assistant-activity-detail">{detail}</span>}
          </div>
        </div>
      })}
      </div>
    </div>
    </div>
  </div>
}

async function streamCoachResponse(
  args: { message: string; model: string; history: Array<{ role: 'user' | 'assistant'; content: string }>; conversationId: string; useJev: boolean; timeZone?: string; context?: string },
  token: string | null,
  signal: AbortSignal,
  onChunk: (chunk: string) => void,
  onActivity: (event: CoachActivityEvent) => void,
  onComplete: (data: { traces?: AssistantToolTrace[]; usage?: AssistantTokenUsage; model?: string; followUps?: string[] }) => void,
) {
  if (!convexSiteUrl) throw new Error('Configure the Convex HTTP endpoint to use Coach.')
  const response = await fetch(`${convexSiteUrl}/coach/stream`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(args),
    signal,
  })
  if (!response.ok || !response.body) {
    const error = await response.json().catch(() => ({})) as { error?: string }
    throw new Error(error.error ?? `Coach request failed (${response.status}).`)
  }

  try {
    for await (const event of readCoachStream(response.body, signal)) {
      if (event.type === 'chunk') {
        onChunk(event.content)
        // Keep paint opportunities between deltas, including coalesced packets.
        if (!document.hidden) await new Promise<void>(resolve => requestAnimationFrame(() => resolve()))
      }
      if (event.type === 'activity') onActivity(event.activity as CoachActivityEvent)
      if (event.type === 'done') onComplete(event.result as Parameters<typeof onComplete>[0])
    }
  } catch (error) {
    if (!signal.aborted) onActivity({ type: 'failed', message: error instanceof Error ? error.message : 'The coach could not respond right now.' })
    throw error
  }
}

function OptionsTrashIcon({ size = 14 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 12 12" fill="none" aria-hidden="true">
      <path d="M5 3H7C7 2.73478 6.89464 2.48043 6.70711 2.29289C6.51957 2.10536 6.26522 2 6 2C5.73478 2 5.48043 2.10536 5.29289 2.29289C5.10536 2.48043 5 2.73478 5 3ZM4 3C4 2.46957 4.21071 1.96086 4.58579 1.58579C4.96086 1.21071 5.46957 1 6 1C6.53043 1 7.03914 1.21071 7.41421 1.58579C7.78929 1.96086 8 2.46957 8 3H10.5C10.6326 3 10.7598 3.05268 10.8536 3.14645C10.9473 3.24021 11 3.36739 11 3.5C11 3.63261 10.9473 3.75979 10.8536 3.85355C10.7598 3.94732 10.6326 4 10.5 4H10.059L9.616 9.17C9.57341 9.66923 9.34499 10.1343 8.97593 10.4732C8.60686 10.8121 8.12405 11.0001 7.623 11H4.377C3.87595 11.0001 3.39314 10.8121 3.02407 10.4732C2.65501 10.1343 2.42659 9.66923 2.384 9.17L1.941 4H1.5C1.36739 4 1.24021 3.94732 1.14645 3.85355C1.05268 3.75979 1 3.63261 1 3.5C1 3.36739 1.05268 3.24021 1.14645 3.14645C1.24021 3.05268 1.36739 3 1.5 3H4ZM7.5 6C7.5 5.86739 7.44732 5.74021 7.35355 5.64645C7.25979 5.55268 7.13261 5.5 7 5.5C6.86739 5.5 6.74021 5.55268 6.64645 5.64645C6.55268 5.74021 6.5 5.86739 6.5 6V8C6.5 8.13261 6.55268 8.25979 6.64645 8.35355C6.74021 8.44732 6.86739 8.5 7 8.5C7.13261 8.5 7.25979 8.44732 7.35355 8.35355C7.44732 8.25979 7.5 8.13261 7.5 8V6ZM5 5.5C4.86739 5.5 4.74021 5.55268 4.64645 5.64645C4.55268 5.74021 4.5 5.86739 4.5 6V8C4.5 8.13261 4.55268 8.25979 4.64645 8.35355C4.74021 8.44732 4.86739 8.5 5 8.5C5.13261 8.5 5.25979 8.44732 5.35355 8.35355C5.44732 8.25979 5.5 8.13261 5.5 8V6C5.5 5.86739 5.44732 5.74021 5.35355 5.64645C5.25979 5.55268 5.13261 5.5 5 5.5Z" fill="currentColor" />
    </svg>
  )
}

function OptionsSparkleIcon({ size = 14 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M12 2l2.4 7.2L22 12l-7.6 2.8L12 22l-2.4-7.2L2 12l7.6-2.8z" />
    </svg>
  )
}

function OptionsHistoryIcon({ size = 14 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" aria-hidden="true">
      <path d="M22 12C22 6.47701 17.523 2.00001 12 2.00001C9.38179 1.9969 6.86743 3.02384 5.00001 4.85901V3.75001C5.00001 3.55109 4.92099 3.36033 4.78034 3.21968C4.63969 3.07902 4.44892 3.00001 4.25001 3.00001C4.0511 3.00001 3.86033 3.07902 3.71968 3.21968C3.57903 3.36033 3.50001 3.55109 3.50001 3.75001V7.25001C3.50001 7.66401 3.83601 8.00001 4.25001 8.00001H7.75001C7.94892 8.00001 8.13969 7.92099 8.28034 7.78034C8.42099 7.63969 8.50001 7.44892 8.50001 7.25001C8.50001 7.05109 8.42099 6.86033 8.28034 6.71968C8.13969 6.57902 7.94892 6.50001 7.75001 6.50001H5.51901C6.56115 5.27264 7.93045 4.36652 9.46754 3.88711C11.0046 3.4077 12.6463 3.37472 14.2014 3.79201C15.7565 4.20931 17.1611 5.05971 18.2516 6.24423C19.3422 7.42876 20.074 8.89867 20.3616 10.4829C20.6493 12.0671 20.4811 13.7004 19.8766 15.1928C19.2721 16.6851 18.2562 17.975 16.9471 18.9125C15.638 19.8499 14.0896 20.3962 12.4821 20.4878C10.8746 20.5794 9.27414 20.2126 7.86701 19.43L7.59701 19.28L3.61101 20.391L4.72401 16.407L4.57301 16.137C3.86717 14.8726 3.49771 13.4481 3.50001 12C3.50001 11.325 3.57901 10.668 3.72701 10.038C3.80701 9.73701 3.79201 9.15001 3.19101 9.01801C2.57801 8.88401 2.32101 9.37301 2.25601 9.73701C2.08444 10.4791 1.99921 11.2383 2.00001 12C1.99793 13.598 2.38036 15.1729 3.11501 16.592L2.04701 20.415C1.98744 20.6285 1.98569 20.8539 2.04194 21.0683C2.09818 21.2826 2.21041 21.4782 2.36712 21.6349C2.52382 21.7916 2.71937 21.9038 2.93373 21.9601C3.14809 22.0163 3.37355 22.0146 3.58701 21.955L7.41301 20.888C8.83083 21.6208 10.404 22.0022 12 22C17.523 22 22 17.523 22 12ZM8.17001 5.55001C9.30096 4.87889 10.5885 4.51694 11.9035 4.50047C13.2185 4.484 14.5147 4.81358 15.6621 5.45615C16.8095 6.09873 17.7678 7.03171 18.4408 8.16152C19.1138 9.29134 19.478 10.5783 19.4967 11.8932C19.5154 13.2082 19.188 14.5049 18.5474 15.6534C17.9067 16.8019 16.9754 17.7618 15.8467 18.4367C14.718 19.1117 13.4317 19.478 12.1168 19.4989C10.8019 19.5199 9.50459 19.1947 8.35501 18.556L7.72501 18.206L5.05101 18.951L5.79801 16.279L5.44601 15.649C4.82349 14.5337 4.49776 13.2773 4.50001 12C4.50001 11.406 4.56901 10.83 4.69901 10.277C4.7939 9.90229 4.78037 9.50833 4.66001 9.14101C4.64346 9.09333 4.62511 9.0463 4.60501 9.00001H7.75001C8.17832 9.00116 8.59218 8.84519 8.91321 8.56164C9.23423 8.2781 9.44012 7.88667 9.49188 7.4615C9.54364 7.03632 9.43767 6.60693 9.19406 6.25464C8.95044 5.90236 8.58609 5.65165 8.17001 5.55001ZM11.25 8.00001C11.0511 8.00001 10.8603 8.07903 10.7197 8.21968C10.579 8.36033 10.5 8.55109 10.5 8.75001V13.25C10.5 13.664 10.836 14 11.25 14H14.25C14.4489 14 14.6397 13.921 14.7803 13.7803C14.921 13.6397 15 13.4489 15 13.25C15 13.0511 14.921 12.8603 14.7803 12.7197C14.6397 12.579 14.4489 12.5 14.25 12.5H12V8.75001C12 8.55109 11.921 8.36033 11.7803 8.21968C11.6397 8.07903 11.4489 8.00001 11.25 8.00001Z" fill="currentColor" />
    </svg>
  )
}

function OptionsPlusIcon({ size = 14 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 12 12" fill="none" aria-hidden="true">
      <path d="M1 6C1 4.67392 1.52678 3.40215 2.46447 2.46447C3.40215 1.52678 4.67392 1 6 1C7.32608 1 8.59785 1.52678 9.53553 2.46447C10.4732 3.40215 11 4.67392 11 6C11 7.32608 10.4732 8.59785 9.53553 9.53553C8.59785 10.4732 7.32608 11 6 11C4.67392 11 3.40215 10.4732 2.46447 9.53553C1.52678 8.59785 1 7.32608 1 6ZM6 3.5C5.8894 3.5 5.78334 3.54393 5.70514 3.62214C5.62693 3.70034 5.583 3.8064 5.583 3.917V5.583H3.917C3.8064 5.583 3.70034 5.62693 3.62214 5.70514C3.54393 5.78334 3.5 5.8894 3.5 6C3.5 6.1106 3.54393 6.21666 3.62214 6.29486C3.70034 6.37307 3.8064 6.417 3.917 6.417H5.583V8.083C5.583 8.1936 5.62693 8.29966 5.70514 8.37786C5.78334 8.45607 5.8894 8.5 6 8.5C6.1106 8.5 6.21666 8.45607 6.29486 8.37786C6.37307 8.29966 6.417 8.1936 6.417 8.083V6.417H8.083C8.1936 6.417 8.29966 6.37307 8.37786 6.29486C8.45607 6.21666 8.5 6.1106 8.5 6C8.5 5.8894 8.45607 5.78334 8.37786 5.70514C8.29966 5.62693 8.1936 5.583 8.083 5.583H6.417V3.917C6.417 3.8064 6.37307 3.70034 6.29486 3.62214C6.21666 3.54393 6.1106 3.5 6 3.5Z" fill="currentColor" />
    </svg>
  )
}

type AssistantPanelProps = {
  open: boolean
  width: number
  onWidthChange: (width: number) => void
  onClose: () => void
  sessionContext?: string
  onAddExercise?: (name: string) => void
  onImportPlan?: ImportWorkoutPlan
  hasActiveWorkout?: boolean
  onOpenSession?: (sessionId?: string) => void
  onSelectExercise?: (item: { name: string }) => void
  userKey?: string
  notice?: string
  variant?: 'panel' | 'page'
  chatStyle?: ChatStyle
  pageHeader?: (menu: ReactNode) => ReactNode
  isGuest?: boolean
}

function AssistantPanel(props: AssistantPanelProps) {
  return (
    <SoftQueryErrorBoundary fallback={<AssistantPanelBody {...props} remoteCoachModels={undefined} />}>
      <AssistantPanelWithRemoteModels {...props} />
    </SoftQueryErrorBoundary>
  )
}

function CoachResponseLoading() {
  return <div className="assistant-tool-traces assistant-activity-trace is-expanded coach-response-trace" role="status" aria-label="Preparing a response" aria-live="polite">
    <div className="assistant-traces-heading" aria-hidden="true">
      <OptionsSparkleIcon size={15} />
      <span>Preparing a response</span>
      <ChevronDown size={13} />
    </div>
    <div className="assistant-trace-collapse">
      <div className="assistant-trace-collapse-inner">
        <div className="assistant-trace-list">
          <span className="assistant-trace-rail" aria-hidden="true" />
          <div className="assistant-activity-row">
            <span className="assistant-activity-status is-running" aria-hidden="true" />
            <div className="assistant-activity-copy">
              <span className="assistant-activity-title">Thinking through your request</span>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>
}

function AssistantPanelWithRemoteModels(props: AssistantPanelProps) {
  const remoteCoachModels = useQuery(
    props.isGuest ? api.coachModels.listAllowedForGuest : api.coachModels.listAllowed,
  ) as CoachModelOption[] | undefined
  return <AssistantPanelBody {...props} remoteCoachModels={remoteCoachModels} />
}

function AssistantPanelBody({ open, width, onWidthChange, onClose, sessionContext, onAddExercise, onImportPlan, hasActiveWorkout, onOpenSession, onSelectExercise, userKey = 'anonymous', notice, variant = 'panel', chatStyle = 'classic', pageHeader, isGuest = false, remoteCoachModels }: AssistantPanelProps & { remoteCoachModels: CoachModelOption[] | undefined }) {
  const latestPlannedWorkout = useQuery(api.plannedWorkouts.latestForChat, isGuest ? 'skip' : {}) as { id: string; title: string; plannedBy?: string; userQuestion?: string; scheduledFor?: string; comments?: string; exercises: Array<{ exerciseName: string; notes?: string; sets: Array<Record<string, unknown>> }>; createdAt: number } | null | undefined
  const isShadcn = chatStyle === 'shadcn'
  const [draft, setDraft] = useState('')
  const fallbackModels = isGuest ? fallbackGuestCoachModels : fallbackCoachModels
  const [model, setModel] = useState(() => getSavedCoachModel(fallbackModels))
  // Replies keep streaming when you switch chats, so track them per thread.
  const [sendingThreadIds, setSendingThreadIds] = useState<ReadonlySet<string>>(() => new Set())
  const [isResizing, setIsResizing] = useState(false)
  const [showHistory, setShowHistory] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [copiedId, setCopiedId] = useState<string | null>(null)
  const authToken = useAuthToken()
  const coachModels = remoteCoachModels && remoteCoachModels.length > 0 ? remoteCoachModels : fallbackModels
  const [threads, setThreads] = useState<CoachThread[]>(() => loadCoachThreads(userKey))
  // Reuse the loaded chat: loading again generates a different ID when history is empty.
  const [selectedThreadID, setSelectedThreadID] = useState<string>(() => threads[0].id)
  const isSending = sendingThreadIds.has(selectedThreadID)
  const [undoState, setUndoState] = useState<{ label: string; threads: CoachThread[]; selectedThreadID: string } | null>(null)
  const [showJumpToLatest, setShowJumpToLatest] = useState(false)
  useEffect(() => {
    if (!latestPlannedWorkout) return
    const idMarker = `"id":"${latestPlannedWorkout.id}"`
    setThreads((current) => {
      let normalized = false
      const cleaned = current.map((item) => ({
        ...item,
        messages: item.messages.map((message) => {
          if (!message.content.includes('<!-- sgym-plan:')) return message
          normalized = true
          return { ...message, content: message.content.replace(/<!--\s*sgym-plan:[^>]+-->\s*/g, '').trimStart() }
        }),
      }))
      const thread = cleaned.find((item) => item.id === selectedThreadID)
      if (!thread) return current
      if (thread.messages.some((message) => message.content.includes(idMarker))) {
        if (normalized) {
          try { window.localStorage.setItem(threadsKeyFor(userKey), JSON.stringify(cleaned)) } catch { /* Chat history is a convenience cache. */ }
          return cleaned
        }
        return current
      }
      const content = `:::sgym-ui workout-plan\n${JSON.stringify(latestPlannedWorkout)}\n:::`
      const message: AssistantMessage = { id: newMessageId(), role: 'assistant', content }
      const question: AssistantMessage = { id: newMessageId(), role: 'user', content: latestPlannedWorkout.userQuestion?.trim() || 'Plan a workout' }
      const updated = cleaned.map((item) => item.id === selectedThreadID ? { ...item, messages: [...item.messages, question, message], updatedAt: latestPlannedWorkout.createdAt } : item)
      try { window.localStorage.setItem(threadsKeyFor(userKey), JSON.stringify(updated)) } catch { /* Chat history is a convenience cache. */ }
      return updated
    })
  }, [latestPlannedWorkout, selectedThreadID, userKey])
  const userKeyRef = useRef(userKey)
  const abortControllersRef = useRef(new Map<string, AbortController>())
  const composerRef = useRef<HTMLTextAreaElement>(null)
  const pinPageToBottomRef = useRef(true)

  useEffect(() => {
    if (variant === 'page') composerRef.current?.focus({ preventScroll: true })
  }, [variant])

  const [modelOpen, setModelOpen] = useState(false)
  const [modelHovered, setModelHovered] = useState<number | null>(null)
  const [modelBox, setModelBox] = useState<{ top: number; height: number } | null>(null)
  const [optionsHovered, setOptionsHovered] = useState<number | null>(null)
  const [optionsBox, setOptionsBox] = useState<{ top: number; height: number } | null>(null)
  const optionsRowRefs = useRef<(HTMLElement | null)[]>([])
  const optionsRef = useRef<HTMLDetailsElement | null>(null)
  const [isCelebrating, setIsCelebrating] = useState(false)
  const modelPickerRef = useRef<HTMLDivElement>(null)
  const modelTriggerRef = useRef<HTMLButtonElement>(null)
  const modelRowRefs = useRef<(HTMLButtonElement | null)[]>([])
  const celebrationTimeoutRef = useRef<number | null>(null)

  const modelIndex = coachModels.findIndex((m) => m.id === model)

  /* Gliding highlight in the model menu — floats to the hovered
   * row, falling back to the currently-selected model */
  useLayoutEffect(() => {
    if (!modelOpen) return
    const target = modelRowRefs.current[modelHovered ?? (modelIndex >= 0 ? modelIndex : 0)]
    if (target) {
      setModelBox({ top: target.offsetTop, height: target.offsetHeight })
    }
  }, [modelOpen, modelHovered, modelIndex, coachModels.length])

  /* Gliding highlight in the chat options menu — same motion as the model selector */
  useLayoutEffect(() => {
    const target = optionsRowRefs.current[optionsHovered ?? 0]
    if (target) {
      setOptionsBox({ top: target.offsetTop, height: target.offsetHeight })
    }
  }, [optionsHovered])

  /* Dismiss the chat options menu on outside click or Escape */
  useEffect(() => {
    const close = () => {
      if (optionsRef.current?.open) {
        optionsRef.current.open = false
        setOptionsHovered(null)
      }
    }
    const handlePointerDown = (event: PointerEvent) => {
      if (optionsRef.current?.open && !optionsRef.current.contains(event.target as Node)) {
        close()
      }
    }
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') close()
    }
    document.addEventListener('pointerdown', handlePointerDown)
    document.addEventListener('keydown', handleKeyDown)
    return () => {
      document.removeEventListener('pointerdown', handlePointerDown)
      document.removeEventListener('keydown', handleKeyDown)
    }
  }, [])

  /* Clicking outside the model picker closes the menu; Escape closes as well */
  useEffect(() => {
    if (!modelOpen) return
    const handlePointerDown = (event: PointerEvent) => {
      if (!modelPickerRef.current?.contains(event.target as Node)) {
        setModelOpen(false)
        setModelHovered(null)
      }
    }
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setModelOpen(false)
        setModelHovered(null)
        modelTriggerRef.current?.focus()
      }
    }
    document.addEventListener('pointerdown', handlePointerDown)
    document.addEventListener('keydown', handleKeyDown)
    return () => {
      document.removeEventListener('pointerdown', handlePointerDown)
      document.removeEventListener('keydown', handleKeyDown)
    }
  }, [modelOpen])

  const triggerCelebration = () => {
    if (typeof window !== 'undefined' && !window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      setIsCelebrating(true)
      if (celebrationTimeoutRef.current) window.clearTimeout(celebrationTimeoutRef.current)
      celebrationTimeoutRef.current = window.setTimeout(() => setIsCelebrating(false), 900)
    }
  }

  const selectModel = (nextModelId: string) => {
    setModel(nextModelId)
    setModelOpen(false)
    setModelHovered(null)
    composerRef.current?.focus()
    const chosen = coachModels.find((m) => m.id === nextModelId)
    if (chosen && getCoachModelTag(chosen) === 'Flagship') {
      triggerCelebration()
    }
  }

  useEffect(() => {
    return () => {
      if (celebrationTimeoutRef.current) window.clearTimeout(celebrationTimeoutRef.current)
    }
  }, [])

  useEffect(() => {
    if (!coachModels.some((item) => item.id === model)) {
      const nextModel = coachModels[0]?.id
      if (nextModel) setModel(nextModel)
    }
  }, [coachModels, model])

  useEffect(() => {
    window.localStorage.setItem(coachModelStorageKey, model)
  }, [model])

  const messages = useMemo(
    () => threads.find((thread) => thread.id === selectedThreadID)?.messages ?? [],
    [threads, selectedThreadID],
  )

  useEffect(() => {
    if (variant !== 'page' || isShadcn || messages.length === 0) return
    const frame = window.requestAnimationFrame(() => {
      window.scrollTo({ top: document.documentElement.scrollHeight, behavior: 'instant' })
    })
    return () => window.cancelAnimationFrame(frame)
  }, [messages.length, selectedThreadID, variant, isShadcn])

  // Saving every chat on each streamed chunk made long histories lag, so
  // writes are batched and flushed when the page is hidden or closed.
  const pendingThreadWriteRef = useRef<{ key: string; threads: CoachThread[] } | null>(null)
  const threadWriteTimerRef = useRef<number | null>(null)

  function flushPendingThreadWrite() {
    if (threadWriteTimerRef.current != null) {
      window.clearTimeout(threadWriteTimerRef.current)
      threadWriteTimerRef.current = null
    }
    const pending = pendingThreadWriteRef.current
    pendingThreadWriteRef.current = null
    if (!pending) return
    try {
      window.localStorage.setItem(threadsKeyFor(pending.key), JSON.stringify(pending.threads))
    } catch {
      // Thread history is a convenience cache; never break the chat when storage is full.
    }
  }

  function writeThreads(next: CoachThread[] | ((current: CoachThread[]) => CoachThread[])) {
    setThreads((current) => {
      const resolved = typeof next === 'function' ? (next as (value: CoachThread[]) => CoachThread[])(current) : next
      pendingThreadWriteRef.current = { key: userKeyRef.current, threads: resolved }
      if (threadWriteTimerRef.current == null) {
        threadWriteTimerRef.current = window.setTimeout(flushPendingThreadWrite, 800)
      }
      return resolved
    })
  }

  useEffect(() => {
    const flushWhenHidden = () => { if (document.visibilityState === 'hidden') flushPendingThreadWrite() }
    window.addEventListener('pagehide', flushPendingThreadWrite)
    document.addEventListener('visibilitychange', flushWhenHidden)
    return () => {
      window.removeEventListener('pagehide', flushPendingThreadWrite)
      document.removeEventListener('visibilitychange', flushWhenHidden)
      flushPendingThreadWrite()
    }
  }, [])

  function markSending(threadId: string, sending: boolean) {
    setSendingThreadIds((current) => {
      if (current.has(threadId) === sending) return current
      const next = new Set(current)
      if (sending) next.add(threadId)
      else next.delete(threadId)
      return next
    })
  }

  function abortResponse(threadId: string) {
    abortControllersRef.current.get(threadId)?.abort()
  }

  function abortAllResponses() {
    for (const controller of abortControllersRef.current.values()) controller.abort()
    abortControllersRef.current.clear()
    setSendingThreadIds(new Set())
  }

  useEffect(() => {
    if (userKeyRef.current === userKey) return
    flushPendingThreadWrite()
    userKeyRef.current = userKey
    const loaded = loadCoachThreads(userKey)
    setThreads(loaded)
    setSelectedThreadID(loaded[0]?.id ?? newMessageId())
    abortAllResponses()
    setError(null)
    setUndoState(null)
  }, [userKey])

  function commitMessages(next: AssistantMessage[], titleIfNeeded?: string) {
    const threadId = selectedThreadID
    writeThreads((current) => current.map((thread) => {
      if (thread.id !== threadId) return thread
      return {
        ...thread,
        messages: next,
        title: titleIfNeeded && thread.title === 'New chat' ? threadTitleFor(titleIfNeeded) : thread.title,
        updatedAt: Date.now(),
      }
    }))
  }

  function patchAssistant(threadId: string, assistantId: string, patch: Partial<AssistantMessage>) {
    writeThreads((current) => current.map((thread) => {
      if (thread.id !== threadId) return thread
      return {
        ...thread,
        messages: thread.messages.map((item) => (item.id === assistantId ? { ...item, ...patch } : item)),
        updatedAt: Date.now(),
      }
    }))
  }

  function appendCoachActivity(threadId: string, assistantId: string, event: CoachActivityEvent) {
    writeThreads((current) => current.map((thread) => {
      if (thread.id !== threadId) return thread
      return {
        ...thread,
        messages: thread.messages.map((item) => item.id === assistantId
          ? event.type === 'ui'
            ? { ...item, charts: [...(item.charts ?? []), event.chart] }
            : { ...item, activity: applyCoachActivity(item.activity, event) }
          : item),
        updatedAt: Date.now(),
      }
    }))
  }

  function appendAssistantChunk(threadId: string, assistantId: string, chunk: string) {
    writeThreads((current) => current.map((thread) => {
      if (thread.id !== threadId) return thread
      return {
        ...thread,
        messages: thread.messages.map((item) => (item.id === assistantId ? { ...item, content: item.content + chunk } : item)),
        updatedAt: Date.now(),
      }
    }))
  }

  const suggestions = [
    ...(import.meta.env.DEV ? [shortUiDemoPrompt] : []),
    'What should I train today?',
    'How am I progressing?',
    'Show my weekly targets',
    'Which muscles need more work?',
    'Give me a recovery plan',
  ]

  useEffect(() => {
    if (!error) return
    const timer = window.setTimeout(() => setError(null), 6000)
    return () => window.clearTimeout(timer)
  }, [error])

  useEffect(() => {
    const field = composerRef.current
    if (!field) return
    field.style.height = 'auto'
    field.style.height = `${Math.min(field.scrollHeight, 110)}px`
  }, [draft])

  useEffect(() => {
    if (!undoState) return
    const timer = window.setTimeout(() => setUndoState(null), 6000)
    return () => window.clearTimeout(timer)
  }, [undoState])

  useEffect(() => {
    if (variant !== 'page' || isShadcn) return
    const onScroll = () => {
      const distanceFromBottom = document.documentElement.scrollHeight - (window.innerHeight + window.scrollY)
      setShowJumpToLatest(distanceFromBottom > 240)
      if (document.querySelector('[data-scroll-anchoring="true"]')) return
      pinPageToBottomRef.current = distanceFromBottom <= 160
    }
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    window.addEventListener('resize', onScroll, { passive: true })
    return () => {
      window.removeEventListener('scroll', onScroll)
      window.removeEventListener('resize', onScroll)
    }
  }, [variant, messages.length, selectedThreadID, isShadcn])

  const lastMessageError = messages[messages.length - 1]?.error
  useEffect(() => {
    // Also follow a failed reply, so its error card doesn't land behind the composer.
    if (variant !== 'page' || isShadcn || !(isSending || lastMessageError) || !pinPageToBottomRef.current || document.querySelector('[data-scroll-anchoring="true"]')) return
    window.scrollTo({ top: document.documentElement.scrollHeight })
  }, [messages, isSending, lastMessageError, variant, isShadcn])

  function jumpToLatest() {
    pinPageToBottomRef.current = true
    window.scrollTo({ top: document.documentElement.scrollHeight, behavior: 'smooth' })
  }

  useEffect(() => {
    if (!isResizing) return
    const handlePointerMove = (event: PointerEvent) => onWidthChange(Math.min(560, Math.max(300, window.innerWidth - event.clientX)))
    const handlePointerUp = () => setIsResizing(false)
    window.addEventListener('pointermove', handlePointerMove)
    window.addEventListener('pointerup', handlePointerUp)
    return () => {
      window.removeEventListener('pointermove', handlePointerMove)
      window.removeEventListener('pointerup', handlePointerUp)
    }
  }, [isResizing, onWidthChange])

  async function sendWithBase(base: AssistantMessage[], raw: string) {
    const content = raw.trim()
    if (!content || isSending) return
    const demo = isDemoPrompt(content)
    if (!demo && !authToken && !isGuest) {
      setError('Sign in again to use SGym Coach.')
      return
    }
    if (!demo && isGuest && !guestAllowedModelIds.has(model)) {
      setError('This model is not available in guest mode. Choose one of the listed guest models.')
      return
    }
    const history = base.map(({ role, content: text }) => ({ role, content: text }))
    const userMsg: AssistantMessage = { id: newMessageId(), role: 'user', content }
    const assistantMsg: AssistantMessage = { id: newMessageId(), role: 'assistant', content: '' }
    const threadId = selectedThreadID
    commitMessages([...base, userMsg, assistantMsg], content)
    setDraft('')
    setError(null)
    setUndoState(null)
    markSending(threadId, true)
    if (variant === 'page' && !isShadcn) {
      pinPageToBottomRef.current = true
      requestAnimationFrame(() => window.scrollTo({ top: document.documentElement.scrollHeight }))
    }
    // eslint-disable-next-line react-hooks/purity -- timestamp captured in the send event handler, not during render
    const startedAt = performance.now()
    if (demo) {
      appendAssistantChunk(threadId, assistantMsg.id, hardCodedDemoResponse)
      // eslint-disable-next-line react-hooks/purity -- timestamp captured in the send event handler, not during render
      patchAssistant(threadId, assistantMsg.id, { model, responseDuration: (performance.now() - startedAt) / 1000 })
      markSending(threadId, false)
      return
    }
    const controller = new AbortController()
    abortControllersRef.current.set(threadId, controller)
    try {
      await streamCoachResponse(
        { message: content, model, history, conversationId: threadId, useJev: false, timeZone: getTimeZone(), context: isGuest ? undefined : sessionContext },
        authToken,
        controller.signal,
        (chunk) => appendAssistantChunk(threadId, assistantMsg.id, chunk),
        (event) => appendCoachActivity(threadId, assistantMsg.id, event),
        (data) => patchAssistant(threadId, assistantMsg.id, {
          traces: data.traces,
          usage: data.usage,
          model: data.model ?? model,
          followUps: data.followUps,
          responseDuration: (performance.now() - startedAt) / 1000,
        }),
      )
    } catch (requestError) {
      const message = requestError instanceof DOMException && requestError.name === 'AbortError'
        ? 'Response generation was stopped.'
        : requestError instanceof Error ? requestError.message : 'The coach could not respond right now.'
      appendCoachActivity(threadId, assistantMsg.id, { type: 'failed', message })
      patchAssistant(threadId, assistantMsg.id, { error: message })
    } finally {
      if (abortControllersRef.current.get(threadId) === controller) {
        abortControllersRef.current.delete(threadId)
        markSending(threadId, false)
      }
    }
  }

  function sendMessage(value = draft) {
    void sendWithBase(messages, value)
  }

  function stopResponse() {
    abortResponse(selectedThreadID)
  }

  async function retryResponseAt(assistantIndex: number) {
    if (isSending) return
    const assistant = messages[assistantIndex]
    const lastUser = messages[assistantIndex - 1]
    if (assistant?.role !== 'assistant' || lastUser?.role !== 'user') return
    const base = messages.slice(0, assistantIndex - 1)
    commitMessages(base)
    setError(null)
    await sendWithBase(base, lastUser.content)
  }

  async function regenerateLastResponse() {
    if (isSending || messages.length === 0) return
    const assistantIndex = messages.length - 1
    if (messages[assistantIndex]?.role !== 'assistant') return
    await retryResponseAt(assistantIndex)
  }

  function startNewThread() {
    // A reply that is still streaming keeps going in its own chat.
    const current = threads.find((thread) => thread.id === selectedThreadID)
    if (current && current.messages.length === 0) {
      setShowHistory(false)
      composerRef.current?.focus()
      return
    }
    const thread = newCoachThread()
    writeThreads((existing) => [thread, ...existing])
    setSelectedThreadID(thread.id)
    setError(null)
    setShowHistory(false)
  }

  function selectThread(id: string) {
    if (id === selectedThreadID) {
      setShowHistory(false)
      return
    }
    setSelectedThreadID(id)
    setError(null)
    setShowHistory(false)
  }

  function deleteThread(id: string) {
    const deleted = threads.find((thread) => thread.id === id)
    abortResponse(id)
    const remaining = threads.filter((thread) => thread.id !== id)
    const next = remaining.length ? remaining : [newCoachThread()]
    if (deleted?.messages.length) setUndoState({ label: 'Chat deleted', threads, selectedThreadID })
    writeThreads(next)
    if (id === selectedThreadID) setSelectedThreadID(next[0].id)
  }

  function clearCurrentThread() {
    const threadId = selectedThreadID
    abortResponse(threadId)
    if (messages.length) setUndoState({ label: 'Chat cleared', threads, selectedThreadID })
    writeThreads((current) => current.map((thread) => (thread.id === threadId
      ? { ...thread, messages: [], title: 'New chat', updatedAt: Date.now() }
      : thread)))
    setError(null)
    setShowHistory(false)
  }

  function undoThreadChange() {
    if (!undoState) return
    const restored = undoState
    setUndoState(null)
    // Merge so chats created since the delete are kept.
    writeThreads((current) => {
      const restoredIds = new Set(restored.threads.map((thread) => thread.id))
      return [...current.filter((thread) => !restoredIds.has(thread.id) && thread.messages.length > 0), ...restored.threads]
        .sort((a, b) => b.updatedAt - a.updatedAt)
    })
    setSelectedThreadID(restored.selectedThreadID)
  }

  async function copyMessage(id: string, content: string) {
    try {
      await navigator.clipboard.writeText(content)
      setCopiedId(id)
      window.setTimeout(() => setCopiedId((current) => (current === id ? null : current)), 1500)
    } catch {
      // Clipboard access can fail in insecure contexts; the selection fallback still works.
    }
  }

  function focusComposer() {
    composerRef.current?.focus()
  }

  const canRetry = !isSending && messages.length > 0
  const isCancellation = error != null && (error.trim().toLowerCase() === 'cancelled' || error.toLowerCase().includes('cancel'))
  const assistantOptions = <span className="assistant-options-group">
    <button type="button" className="assistant-new-chat" aria-label="New chat" data-tip="New chat" onClick={startNewThread}><OptionsPlusIcon size={14} /></button>
    <details ref={optionsRef} className="assistant-options" onToggle={(event) => { if (!event.currentTarget.open) setOptionsHovered(null) }}>
    <summary aria-label="Chat options" data-tip="Chat options"><Ellipsis size={16} aria-hidden="true" /></summary>
    <div className="assistant-options-menu" role="menu" onMouseLeave={() => setOptionsHovered(null)} onClick={(event) => {
      // Close the menu once an item is picked.
      if (optionsRef.current && (event.target as HTMLElement).closest('[role="menuitem"]')) {
        optionsRef.current.open = false
        setOptionsHovered(null)
      }
    }}>
      {/* Single gliding highlight — mirrors the model selector */}
      <span
        aria-hidden="true"
        className="assistant-options-glider"
        style={{
          top: optionsBox?.top ?? 0,
          height: optionsBox?.height ?? 0,
          opacity: optionsBox && optionsHovered !== null ? 1 : 0,
          transition:
            'top 220ms cubic-bezier(0.23,1,0.32,1), height 220ms cubic-bezier(0.23,1,0.32,1), opacity 150ms ease',
        }}
      />
      <button type="button" role="menuitem" ref={(el) => { optionsRowRefs.current[0] = el }} onMouseEnter={() => setOptionsHovered(0)} onClick={() => setShowHistory(true)}><OptionsHistoryIcon size={14} /> Previous chats</button>
      <button type="button" role="menuitem" ref={(el) => { optionsRowRefs.current[1] = el }} onMouseEnter={() => setOptionsHovered(1)} onClick={clearCurrentThread} disabled={messages.length === 0}><OptionsTrashIcon size={14} /> Clear current chat</button>
      <button type="button" role="menuitem" onClick={() => { if (optionsRef.current) optionsRef.current.open = false; void navigate('/labs/agents') }} ref={(el) => { optionsRowRefs.current[2] = el }} onMouseEnter={() => setOptionsHovered(2)}><OptionsSparkleIcon size={14} /> Compare agents</button>
      {import.meta.env.DEV && <button type="button" role="menuitem" ref={(el) => { optionsRowRefs.current[3] = el }} onMouseEnter={() => setOptionsHovered(3)} onClick={() => void sendWithBase(messages, uiDemoPrompt)}><OptionsSparkleIcon size={14} /> Run UI demo</button>}
    </div>
    </details>
  </span>

  if (isShadcn) return <>
    {pageHeader?.(null)}
    <ShadcnChat
      messages={messages} busy={isSending} draft={draft} onDraftChange={setDraft}
      composerRef={composerRef} onSend={sendMessage} onStop={stopResponse}
      onReset={clearCurrentThread} onNewThread={startNewThread}
      onRetry={index => void retryResponseAt(index)} onCopy={(id, content) => void copyMessage(id, content)} copiedId={copiedId}
      model={model} models={coachModels} onModelChange={selectModel}
      threads={threads} selectedThreadId={selectedThreadID} onSelectThread={selectThread}
      error={error} notice={notice}
      renderReply={index => {
        const item = messages[index]
        return <div className="shadcn-reply text-sm/relaxed">
          {item.content && <AssistantMarkdown content={item.content} streaming={isSending && index === messages.length - 1} pendingBlockType={isSending && index === messages.length - 1 ? pendingUiTypeForActivity(item.activity) : undefined} onAddExercise={onAddExercise} onImportPlan={onImportPlan} hasActiveWorkout={hasActiveWorkout} onOpenSession={onOpenSession} onSelectExercise={onSelectExercise} />}
          {item.charts?.map((chart, chartIndex) => <ProgressChart key={chartIndex} {...chart} />)}
        </div>
      }}
    />
  </>

  return <>
    {variant === 'page' && pageHeader && pageHeader(assistantOptions)}
    <aside className={`assistant-panel ${open ? 'is-open' : ''} ${isResizing ? 'is-resizing' : ''}`} aria-label="SGym AI coach" data-variant={variant}>
    {variant === 'panel' && <button className="assistant-resize-handle" type="button" aria-label="Resize AI coach" aria-valuemin={300} aria-valuemax={560} aria-valuenow={width} onPointerDown={(event) => { event.preventDefault(); setIsResizing(true) }} onKeyDown={(event) => { if (event.key === 'ArrowLeft') onWidthChange(Math.min(560, width + 16)); if (event.key === 'ArrowRight') onWidthChange(Math.max(300, width - 16)) }} />}
    {variant !== 'page' && <div className="assistant-panel-header">
        <div className="assistant-title"><strong>SGym coach</strong></div>
        {assistantOptions}
        <button className="assistant-expand" onClick={() => navigate('/')} aria-label="Open AI coach full screen"><Maximize2 size={16} /></button>
        <button className="assistant-close" onClick={onClose} aria-label="Close AI coach"><X size={18} /></button>
      </div>}
    {notice && <p className="assistant-status" role="status"><span />{notice}</p>}
    {(() => {
      const transcript = <>
        {messages.length === 0 && !isSending && (
          <div className="assistant-empty">
            <span className="assistant-empty-icon"><svg width="22" height="22" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2l2.4 7.2L22 12l-7.6 2.8L12 22l-2.4-7.2L2 12l7.6-2.8z"></path></svg></span>
            <strong>SGym</strong>
            <p>Ask about your training, progress, or next workout.</p>
          </div>
        )}
        {messages.map((item, index) => {
          const isLast = index === messages.length - 1
          const activityModelName = coachModelDisplayName(item.model ?? (isLast ? model : undefined), coachModels)
          return <Message key={item.id} align={item.role === 'user' ? 'end' : 'start'} className="assistant-chat-message">
          <MessageContent><Bubble variant={item.role === 'user' ? 'default' : 'ghost'}><BubbleContent>{item.role === 'assistant'
            ? <>
                {item.activity && item.activity.steps.length > 0 && !(item.error && isFailureOnlyActivity(item.activity)) && <AssistantActivityTrace activity={item.activity} responseDuration={item.responseDuration} modelName={activityModelName} usage={item.usage} />}
                {item.content || item.charts?.length || item.error
                  ? <>
                      <div className="assistant-rich-content">
                        {item.content && <AssistantMarkdown content={item.content} streaming={isSending && isLast} pendingBlockType={isSending && isLast ? pendingUiTypeForActivity(item.activity) : undefined} onAddExercise={onAddExercise} onImportPlan={onImportPlan} hasActiveWorkout={hasActiveWorkout} onOpenSession={onOpenSession} onSelectExercise={onSelectExercise} />}
                        {item.charts?.map((chart, chartIndex) => <ProgressChart key={`${item.id}-chart-${chartIndex}`} {...chart} />)}
                        {item.error && <div className="assistant-turn-error" role="alert">
                          <div><strong>{item.error === 'Response generation was stopped.' ? 'Response stopped' : 'Couldn’t complete this response'}</strong><p>{item.error}</p></div>
                          {!isSending && <button type="button" onClick={() => void retryResponseAt(index)}><RotateCcw size={12} aria-hidden="true" /> Retry</button>}
                        </div>}
                        {item.followUps?.length ? <div className="assistant-follow-ups" aria-label="Follow-up questions">
                          <span>Follow-ups</span>
                          {item.followUps.map((question, followUpIndex) => <button key={`${item.id}-follow-up-${followUpIndex}`} type="button" disabled={isSending} onClick={() => void sendWithBase(messages.slice(0, index + 1), question)}>
                            <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M9 10 4 15l5 5"/><path d="M4 15h10a6 6 0 0 0 6-6V4"/></svg>
                            <span>{question}</span>
                          </button>)}
                        </div> : null}
                      </div>
                    </>
                  : isSending && isLast && !item.activity?.steps.length ? <CoachResponseLoading /> : null}
              </>
              : <span className="assistant-user-text">{item.content}</span>}</BubbleContent></Bubble>{item.role === 'assistant' && item.content && !(isSending && isLast) && <MessageFooter className="assistant-message-footer"><button type="button" className={copiedId === item.id ? 'is-copied' : ''} onClick={() => void copyMessage(item.id, item.content)} aria-label="Copy response"><CopyIconSwap copied={copiedId === item.id} /></button></MessageFooter>}{item.role === 'user' && <MessageFooter className="assistant-message-footer assistant-user-footer"><button type="button" className={copiedId === item.id ? 'is-copied' : ''} onClick={() => void copyMessage(item.id, item.content)} aria-label="Copy message"><CopyIconSwap copied={copiedId === item.id} /></button></MessageFooter>}</MessageContent>
        </Message>
        })}
      </>
      if (variant === 'page' && !isShadcn) {
        return <div className="assistant-message-shell">
          <div className={`assistant-messages${messages.length ? ' has-messages' : ''}`} aria-live="polite" aria-busy={isSending}>{transcript}</div>
        </div>
      }
      return <MessageScrollerProvider key={selectedThreadID}>
        <div className="assistant-message-shell">
          <MessageScroller className="assistant-messages" aria-live="polite" aria-busy={isSending}>
            <MessageScrollerViewport><MessageScrollerContent>{transcript}</MessageScrollerContent></MessageScrollerViewport>
            <MessageScrollerButton className="assistant-jump-latest" />
          </MessageScroller>
        </div>
      </MessageScrollerProvider>
    })()}
    {variant === 'page' && messages.length > 0 && <button type="button" className={`assistant-jump-latest-page${showJumpToLatest ? ' is-visible' : ''}`} onClick={jumpToLatest} aria-label="Jump to latest message" tabIndex={showJumpToLatest ? 0 : -1} aria-hidden={!showJumpToLatest}><ArrowDown size={16} aria-hidden="true" /></button>}
    {undoState && (
      <div className="assistant-error assistant-undo" role="status">
        <div className="assistant-error-copy"><strong>{undoState.label}</strong></div>
        <button type="button" className="assistant-error-retry" onClick={undoThreadChange}><RotateCcw size={12} aria-hidden="true" /> Undo</button>
        <button type="button" className="assistant-error-dismiss" onClick={() => setUndoState(null)} aria-label="Dismiss notification"><X size={13} /></button>
      </div>
    )}
    {error && (
      <div className="assistant-error" role="alert">
        <div className="assistant-error-copy">
          <strong>{isCancellation ? 'Request cancelled' : 'Coach unavailable'}</strong>
          <p>{isCancellation ? 'Response generation was stopped.' : error}</p>
        </div>
        {canRetry && <button type="button" className="assistant-error-retry" onClick={() => void regenerateLastResponse()}><RotateCcw size={12} aria-hidden="true" /> Retry</button>}
        <button type="button" className="assistant-error-dismiss" onClick={() => setError(null)} aria-label="Dismiss notification"><X size={13} /></button>
      </div>
    )}
    {messages.length === 0 && <div className="assistant-suggestions"><span>Suggested</span><div className="assistant-suggestion-row">{suggestions.map((suggestion) => <button key={suggestion} type="button" onClick={() => sendMessage(suggestion)} disabled={isSending}>{suggestion}</button>)}</div></div>}
    <form className={`assistant-composer ${isCelebrating ? 'is-celebrating' : ''}`} onSubmit={(event) => { event.preventDefault(); if (!isSending) sendMessage() }}>
      {isCelebrating && <span className="assistant-composer-sweep" aria-hidden="true" />}
      <textarea
        ref={composerRef}
        value={draft}
        rows={1}
        onChange={(event) => setDraft(event.target.value)}
        onKeyDown={(event) => {
          if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing) {
            event.preventDefault()
            // While a reply streams, Enter keeps the draft; only the stop button stops it.
            if (!isSending) sendMessage()
          }
        }}
        placeholder="Ask SGym…"
        aria-label="Ask your coach"
      />
      <div className="assistant-composer-row">
        <div className="assistant-model-picker" ref={modelPickerRef} data-model-picker>
          {/* Model trigger button */}
          <button
            ref={modelTriggerRef}
            type="button"
            aria-expanded={modelOpen}
            aria-label="Choose AI model"
            onClick={() => setModelOpen((current) => !current)}
            className={`assistant-model-trigger ${modelOpen ? 'is-open' : ''}`}
          >
            <span className="assistant-model-trigger-name">{coachModelDisplayName(model, coachModels) ?? 'Model'}</span>
            <span className="assistant-model-trigger-icon">
              <ChevronDown size={11} strokeWidth={2.4} aria-hidden="true" />
            </span>
          </button>

          {/* Model popup menu */}
          {modelOpen && (
            <div
              className="assistant-model-menu"
              role="menu"
              aria-label="AI model options"
              onMouseLeave={() => setModelHovered(null)}
              onKeyDown={(event) => {
                if (event.key === 'ArrowDown') {
                  event.preventDefault()
                  setModelHovered((prev) => {
                    const current = prev ?? (modelIndex >= 0 ? modelIndex : 0)
                    return (current + 1) % coachModels.length
                  })
                } else if (event.key === 'ArrowUp') {
                  event.preventDefault()
                  setModelHovered((prev) => {
                    const current = prev ?? (modelIndex >= 0 ? modelIndex : 0)
                    return (current - 1 + coachModels.length) % coachModels.length
                  })
                } else if (event.key === 'Enter' && modelHovered !== null) {
                  event.preventDefault()
                  const chosen = coachModels[modelHovered]
                  if (chosen) selectModel(chosen.id)
                }
              }}
            >
              {/* Single gliding highlight — floats to hovered row, falling back to selected model */}
              <span
                aria-hidden="true"
                className="assistant-model-glider"
                style={{
                  top: modelBox?.top ?? 0,
                  height: modelBox?.height ?? 0,
                  opacity: modelBox && modelHovered !== null ? 1 : 0,
                  transition:
                    'top 220ms cubic-bezier(0.23,1,0.32,1), height 220ms cubic-bezier(0.23,1,0.32,1), opacity 150ms ease',
                }}
              />

              <div className="assistant-model-list">
                {coachModels.map((item, i) => {
                  const isSelected = item.id === model
                  const tag = getCoachModelTag(item)
                  return (
                    <button
                      key={item.id}
                      type="button"
                      ref={(el) => {
                        modelRowRefs.current[i] = el
                      }}
                      role="menuitemradio"
                      aria-checked={isSelected}
                      onMouseDown={(event) => event.preventDefault()}
                      onMouseEnter={() => setModelHovered(i)}
                      onClick={() => selectModel(item.id)}
                      className={`assistant-model-option ${isSelected ? 'is-selected' : ''}`}
                    >
                      <span className="assistant-model-option-name">{item.label}</span>
                      <span className="assistant-model-option-tag">{tag}</span>
                      <span className={`assistant-model-option-check ${isSelected ? '' : 'is-hidden'}`}>
                        <Check size={13} strokeWidth={2.5} aria-hidden="true" />
                      </span>
                    </button>
                  )
                })}
              </div>

              <div className="assistant-model-divider" />

              {isGuest && (
                <p className="assistant-model-guest-note">Guest models: GPT-6 Luna, GPT-5.4 Nano, GPT-OSS 120B Nitro, Solar Mini 4, and OpenRouter Free. Sign in for personalized coaching.</p>
              )}
            </div>
          )}
        </div>
        <span className="assistant-composer-spacer" />
        {isSending
          ? <button type="button" className="assistant-send is-stop" aria-label="Stop response" onClick={stopResponse}><Square size={13} /></button>
          : <button type="submit" className="assistant-send" aria-label="Send message" disabled={!draft.trim()}><ArrowUp size={15} strokeWidth={2.5} /></button>}
      </div>
    </form>
    <RoundedDrawer open={showHistory} onOpenChange={setShowHistory}>
      <RoundedDrawerContent className="mx-auto flex w-full max-w-lg flex-col gap-3 text-left">
        <div className="target-modal-header">
          <div><p className="eyebrow">Previous chats</p><RoundedDrawerTitle id="coach-history-title">Chats</RoundedDrawerTitle></div>
          <RoundedDrawerClose className="icon-button" aria-label="Close"><X size={18} /></RoundedDrawerClose>
        </div>
        <Button onClick={startNewThread}><Plus size={14} aria-hidden="true" /> New chat</Button>
        <RoundedDrawerBody className="flex-1 overflow-y-auto text-left">
          <div className="coach-thread-list">
            {threads.map((thread) => {
              const isActive = thread.id === selectedThreadID
              return <div className={`coach-thread-row${isActive ? ' is-active' : ''}`} key={thread.id}>
                <button type="button" className="coach-thread-main" onClick={() => selectThread(thread.id)}>
                  {isActive
                    ? <CircleCheck size={16} aria-hidden="true" className="coach-thread-check" />
                    : <MessageCircle size={16} aria-hidden="true" className="coach-thread-icon" />}
                  <span><strong>{thread.title}</strong><small>{formatRelativeTime(thread.updatedAt)}</small></span>
                </button>
                <button type="button" className="icon-button" onClick={() => deleteThread(thread.id)} aria-label={`Delete ${thread.title}`}><Trash2 size={15} /></button>
              </div>
            })}
          </div>
        </RoundedDrawerBody>
      </RoundedDrawerContent>
    </RoundedDrawer>
  </aside>
  </>
}
