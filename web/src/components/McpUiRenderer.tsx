import { Children, cloneElement, isValidElement, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { Check, X } from 'lucide-react'
import { workoutPlanFromBlock, type ImportWorkoutPlan } from '../features/sessions/planned-workout'
import ReactMarkdown from 'react-markdown'
import type { Components } from 'react-markdown'
import remarkGfm from 'remark-gfm'
import { rehypeMentions, type MentionFinder } from '@sgym/chat'
import { appHref } from '../app-paths'
import { normalizeType, parseBlock, splitContent } from '../features/coach/card-contract'
import { SettingControlCard, isWebSettingKey } from '../features/settings/SettingControlCard'
import { MermaidDiagram } from './MermaidDiagram'
import { ExerciseBodyMap, ExerciseList, MuscleUsage, ProgressChart, SessionOverview, WeeklyTargets, type ExerciseBodyMapProps, type ExerciseListItem, type ExerciseListProps, type MuscleUsageProps, type ProgressChartProps, type SessionOverviewProps, type WeeklyTargetsProps } from './mcp-ui'

const STREAM_WORD_GAP_MS = 60

function PlannedWorkoutCard({ data: props, onImportPlan, hasActiveWorkout, onOpenSession }: { data: Record<string, unknown>; onImportPlan?: ImportWorkoutPlan; hasActiveWorkout?: boolean; onOpenSession?: (id?: string) => void }) {
  const [approved, setApproved] = useState<number[]>([])
  const [rejected, setRejected] = useState<number[]>([])
  const [busy, setBusy] = useState(false)
  const inFlight = useRef(false)
  const [sessionId, setSessionId] = useState<string | null>(null)
  const [error, setError] = useState('')
  const plan = workoutPlanFromBlock(props)
  const pending = plan?.exercises.map((exercise, index) => ({ exercise, index })).filter(item => !approved.includes(item.index) && !rejected.includes(item.index)) ?? []
  async function accept(indices: number[]) {
    if (!plan || !onImportPlan || inFlight.current) return
    inFlight.current = true
    setBusy(true); setError('')
    try {
      const addedTo = await onImportPlan({ ...plan, exercises: indices.map(index => plan.exercises[index]) })
      setSessionId(addedTo)
      setApproved(current => [...new Set([...current, ...indices])])
    } catch (e) { setError(e instanceof Error ? e.message : 'Could not add these exercises. Please try again.') }
    finally { inFlight.current = false; setBusy(false) }
  }
  const title = typeof props.title === 'string' ? props.title : 'Planned workout'
  const plannedBy = typeof props.plannedBy === 'string' ? props.plannedBy : 'AI agent'
  const exercises = Array.isArray(props.exercises) ? props.exercises as Array<{ exerciseName?: string; sets?: Array<Record<string, unknown>>; notes?: string }> : []
  const formatSet = (set: Record<string, unknown>) => {
    const reps = typeof set.reps === 'number' ? `${set.reps}` : ''
    const weight = typeof set.weightLb === 'number' ? `${Number.isInteger(set.weightLb) ? set.weightLb : set.weightLb.toFixed(1)}lb` : ''
    if (reps && weight) return `${reps}@${weight}`
    if (reps) return `${reps} reps`
    const duration = typeof set.durationMinutes === 'number' ? `${set.durationMinutes} min` : typeof set.durationSeconds === 'number' ? `${set.durationSeconds} sec` : ''
    const distance = typeof set.distanceMiles === 'number' ? `${set.distanceMiles} mi` : ''
    return [duration, distance].filter(Boolean).join(' · ') || (typeof set.notes === 'string' ? set.notes : 'Planned set')
  }
  const visible = exercises.map((exercise, index) => ({ exercise, index })).filter(item => !rejected.includes(item.index))
  const cardExercises = visible.map(({ exercise }) => ({
    name: exercise.exerciseName ?? 'Exercise',
    sets: exercise.sets?.length ?? 0,
    details: [
      (exercise.sets ?? []).map((set) => {
        const summary = formatSet(set)
        return typeof set.notes === 'string' && set.notes ? `${summary} (${set.notes})` : summary
      }).join(', '),
      exercise.notes,
    ].filter(Boolean).join(' · '),
  }))
  return <div className="mcp-planned-workout"><SessionOverview
    title={title}
    date={typeof props.scheduledFor === 'string' ? props.scheduledFor : undefined}
    plannedBy={plannedBy}
    comments={typeof props.comments === 'string' ? props.comments : undefined}
    exercises={cardExercises}
    interactive={false}
    exerciseActions={onImportPlan && plan ? index => {
      const original = visible[index].index
      const name = visible[index].exercise.exerciseName ?? 'exercise'
      return approved.includes(original)
        ? <span className="mcp-plan-approved" role="status" aria-label={`${name} added to workout`}><Check size={18} /></span>
        : <span className="mcp-plan-row-actions"><button type="button" disabled={busy} aria-label={`Reject ${name}`} onClick={() => setRejected(current => [...current, original])}><X size={18} /></button><button type="button" disabled={busy} aria-label={`Accept ${name}`} onClick={() => void accept([original])}><Check size={18} /></button></span>
    } : undefined}
  />
  {onImportPlan && plan && <div className="mcp-plan-footer">
    {pending.length > 0 ? <button type="button" className="mcp-plan-add" disabled={busy} onClick={() => void accept(pending.map(item => item.index))}>{busy ? 'Adding exercises…' : hasActiveWorkout || sessionId ? 'Add to current workout' : 'Start a workout with these exercises'}</button>
      : sessionId ? <button type="button" className="mcp-plan-add" onClick={() => onOpenSession?.()}>Open current workout</button> : <p role="status">All exercises rejected.</p>}
    {rejected.length > 0 && <button type="button" className="mcp-plan-restore" disabled={busy} onClick={() => setRejected([])}>Restore rejected exercises</button>}
    {error && <p className="mcp-plan-error" role="alert">{error}</p>}
  </div>}
  </div>
}
const queuedStreamWords: Array<() => void> = []
let streamWordTimer: number | undefined

function enqueueStreamWord(reveal: () => void) {
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    reveal()
    return
  }
  queuedStreamWords.push(reveal)
  if (streamWordTimer !== undefined) return
  const revealNext = () => {
    streamWordTimer = undefined
    queuedStreamWords.shift()?.()
    if (queuedStreamWords.length) streamWordTimer = window.setTimeout(revealNext, STREAM_WORD_GAP_MS)
  }
  revealNext()
}

function StreamedWord({ children }: { children: string }) {
  const [visible, setVisible] = useState(false)
  useEffect(() => {
    let mounted = true
    enqueueStreamWord(() => { if (mounted) setVisible(true) })
    return () => { mounted = false }
  }, [])
  return <span className={`t-stream-w${visible ? ' is-in' : ''}`}>{children}</span>
}

function streamMarkdownChildren(children: ReactNode): ReactNode {
  return Children.map(children, (child) => {
    if (typeof child === 'string') {
      return child.split(/(\s+)/).map((piece, index) => /^\s+$/.test(piece)
        ? piece
        : <StreamedWord key={index}>{piece}</StreamedWord>)
    }
    if (isValidElement<{ children?: ReactNode }>(child) && child.props.children !== undefined) {
      return cloneElement(child, undefined, streamMarkdownChildren(child.props.children))
    }
    return child
  })
}

const markdownComponents: Components = {
  a: ({ href, children }) => <a href={href && appHref(href)}>{children}</a>,
  pre: ({ children, ...props }) => {
    const child = Children.toArray(children)[0]
    if (isValidElement<{ className?: string; children?: ReactNode }>(child)) {
      const cls = child.props.className ?? ''
      if (/\blanguage-mermaid\b/.test(cls)) {
        const raw = typeof child.props.children === 'string'
          ? child.props.children
          : Array.isArray(child.props.children)
            ? child.props.children.join('')
            : ''
        return <MermaidDiagram source={raw.replace(/\n$/, '')} />
      }
    }
    return <pre {...props}>{children}</pre>
  },
}

const streamingMarkdownComponents: Components = {
  ...markdownComponents,
  pre: ({ children, ...props }) => {
    const child = Children.toArray(children)[0]
    if (isValidElement<{ className?: string; children?: ReactNode }>(child)) {
      const cls = child.props.className ?? ''
      if (/\blanguage-mermaid\b/.test(cls)) {
        const raw = typeof child.props.children === 'string'
          ? child.props.children
          : Array.isArray(child.props.children)
            ? child.props.children.join('')
            : ''
        return <MermaidDiagram source={raw.replace(/\n$/, '')} streaming />
      }
    }
    return <pre {...props}>{children}</pre>
  },
  p: ({ node, children, ...props }) => <p {...props}>{streamMarkdownChildren(children)}</p>,
  li: ({ node, children, ...props }) => <li {...props}>{streamMarkdownChildren(children)}</li>,
  h1: ({ node, children, ...props }) => <h1 {...props}>{streamMarkdownChildren(children)}</h1>,
  h2: ({ node, children, ...props }) => <h2 {...props}>{streamMarkdownChildren(children)}</h2>,
  h3: ({ node, children, ...props }) => <h3 {...props}>{streamMarkdownChildren(children)}</h3>,
  h4: ({ node, children, ...props }) => <h4 {...props}>{streamMarkdownChildren(children)}</h4>,
  h5: ({ node, children, ...props }) => <h5 {...props}>{streamMarkdownChildren(children)}</h5>,
  h6: ({ node, children, ...props }) => <h6 {...props}>{streamMarkdownChildren(children)}</h6>,
  th: ({ node, children, ...props }) => <th {...props}>{streamMarkdownChildren(children)}</th>,
  td: ({ node, children, ...props }) => <td {...props}>{streamMarkdownChildren(children)}</td>,
}

export type McpUiRendererProps = {
  content: string
  streaming?: boolean
  pendingBlockType?: string
  onAddExercise?: (name: string) => void
  onImportPlan?: ImportWorkoutPlan
  hasActiveWorkout?: boolean
  onOpenSession?: (sessionId?: string) => void
  onSelectExercise?: (item: ExerciseListItem) => void
  /** Draws Coach's exercise, muscle and equipment chips in the text. */
  mentions?: MentionFinder
}

/** Renders normal Markdown plus declarative blocks emitted by an MCP/coach response. */
export function McpUiRenderer({ content, streaming = false, pendingBlockType, onAddExercise, onImportPlan, hasActiveWorkout, onOpenSession, onSelectExercise, mentions }: McpUiRendererProps) {
  const rehypePlugins = useMemo(() => mentions ? [rehypeMentions(mentions)] : undefined, [mentions])
  const nodes: React.ReactNode[] = []
  const parts = splitContent(content, streaming)
  for (const [index, part] of parts.entries()) {
    if (part.type === 'text') {
      if (part.value) nodes.push(<ReactMarkdown key={`text-${index}`} remarkPlugins={[remarkGfm]} rehypePlugins={rehypePlugins} components={streaming ? streamingMarkdownComponents : markdownComponents}>{part.value}</ReactMarkdown>)
      continue
    }
    if (part.type === 'pending-block') {
      nodes.push(<McpUiSkeleton key={`skeleton-${index}`} blockType={part.blockType} />)
      continue
    }
    // A block type this renderer doesn't know (the model sometimes names one
    // after a tool, e.g. `training-load`) is dropped: the prose around it
    // carries the takeaway, and raw JSON in the transcript helps no one.
    if (!normalizeType(part.blockType)) continue
    if (streaming && !part.complete) {
      nodes.push(<McpUiSkeleton key={`skeleton-${index}`} blockType={part.blockType} />)
      continue
    }
    const block = parseBlock(part.blockType, part.json.trim())
    if (!block) {
      // A detected block that still won't parse (truncated stream, badly
      // broken JSON) collapses into a disclosure instead of dumping raw
      // markup into the chat transcript.
      nodes.push(
        <details className="mcp-ui-invalid" key={`invalid-${index}`}>
          <summary>Visualization data couldn't be displayed</summary>
          <pre>{part.raw}</pre>
        </details>,
      )
      continue
    }
    if (block.type === 'body-map') nodes.push(<ExerciseBodyMap key={`body-${index}`} {...(block.props as unknown as ExerciseBodyMapProps)} />)
    else if (block.type === 'exercise-list') nodes.push(<ExerciseList key={`list-${index}`} {...(block.props as unknown as ExerciseListProps)} onAddExercise={onAddExercise} onSelectExercise={onSelectExercise} />)
    else if (block.type === 'muscle-usage') nodes.push(<MuscleUsage key={`usage-${index}`} {...(block.props as unknown as MuscleUsageProps)} />)
    else if (block.type === 'weekly-targets') nodes.push(<WeeklyTargets key={`targets-${index}`} {...(block.props as unknown as WeeklyTargetsProps)} />)
    else if (block.type === 'session-overview') nodes.push(<SessionOverview key={`session-${index}`} {...(block.props as unknown as SessionOverviewProps)} onAddExercise={onAddExercise} onOpenSession={onOpenSession} />)
    else if (block.type === 'workout-plan') nodes.push(<PlannedWorkoutCard key={`plan-${index}-${workoutPlanFromBlock(block.props)?.id ?? 'preview'}`} data={block.props} onImportPlan={streaming ? undefined : onImportPlan} hasActiveWorkout={hasActiveWorkout} onOpenSession={onOpenSession} />)
    else if (block.type === 'app-setting') {
      if (typeof block.props.setting === 'string' && isWebSettingKey(block.props.setting)) nodes.push(
        <SettingControlCard
          key={`setting-${index}-${block.props.setting}`}
          setting={block.props.setting}
          proposedValue={typeof block.props.value === 'string' ? block.props.value : undefined}
          muscle={typeof block.props.muscle === 'string' ? block.props.muscle : undefined}
          updates={
            typeof block.props.updates === 'object' && block.props.updates && !Array.isArray(block.props.updates)
              ? (block.props.updates as Record<string, string>)
              : undefined
          }
          showSettingsLink
        />,
      )
      else nodes.push(<p key={`setting-${index}`} className="mcp-ui-invalid" role="status">This setting cannot be changed here. Open the app settings to review it.</p>)
    }
    else if (block.type === 'progress-chart') nodes.push(<ProgressChart key={`chart-${index}`} {...(block.props as unknown as ProgressChartProps)} />)
  }
  const pendingType = pendingBlockType ? normalizeType(pendingBlockType) : null
  const pendingBlockAlreadyShown = pendingType && parts.some((part) => {
    if (part.type === 'text') return false
    if (normalizeType(part.blockType) !== pendingType) return false
    return part.type === 'pending-block' || (part.type === 'block' && (!part.complete || Boolean(parseBlock(part.blockType, part.json.trim()))))
  })
  if (streaming && pendingType && !pendingBlockAlreadyShown) {
    nodes.push(<McpUiSkeleton key="pending-tool-skeleton" blockType={pendingType} />)
  }
  return <>{nodes}</>
}

function McpUiSkeleton({ blockType }: { blockType: string }) {
  const type = normalizeType(blockType)
  const label = type ? type.replaceAll('-', ' ') : 'visualization'
  const rows = type === 'exercise-list' ? 3 : type === 'weekly-targets' || type === 'muscle-usage' ? 4 : 2
  return <section className={`mcp-ui-skeleton${type ? ` is-${type}` : ''}`} aria-label={`Loading ${label}`} aria-busy="true">
    <span className="mcp-skeleton-heading" />
    {type === 'body-map' || type === 'progress-chart'
      ? <span className="mcp-skeleton-visual" />
      : <span className="mcp-skeleton-rows">{Array.from({ length: rows }, (_, index) => <span className="mcp-skeleton-row" key={index}><i /><i /></span>)}</span>}
  </section>
}
