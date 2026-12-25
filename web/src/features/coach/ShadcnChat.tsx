import type { ReactNode, RefObject } from 'react'
import { ArrowUp, Check, ChevronDown, CircleAlert, Copy, LoaderCircle, MessageCircleDashed, Plus, RotateCw, Square, Sparkles, Wrench } from 'lucide-react'
import { Button } from './shadcn-ui/button'
import { Empty, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from './shadcn-ui/empty'
import { InputGroup, InputGroupAddon, InputGroupButton, InputGroupTextarea } from './shadcn-ui/input-group'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from './shadcn-ui/dropdown-menu'
import { Message, MessageContent, MessageFooter } from './shadcn-ui/message'
import { Bubble, BubbleContent } from './shadcn-ui/bubble'
import { MessageScroller, MessageScrollerButton, MessageScrollerContent, MessageScrollerItem, MessageScrollerProvider, MessageScrollerViewport } from './shadcn-ui/message-scroller'
import { Trace, TraceCollapsible, TraceCollapsibleContent, TraceCollapsibleTrigger, TraceDescription, TraceIcon, TraceLine, TraceTitle } from './shadcn-ui/trace'
import { CodeBlock, CodeBlockActions, CodeBlockContent, CodeBlockCopyButton, CodeBlockHeader, CodeBlockLine, CodeBlockTitle } from './shadcn-ui/code-block'
import { useHighlightedCode } from '../../hooks/use-highlighted-code'

export type ChatStyle = 'classic' | 'shadcn'

export function ChatStylePicker({ value, onChange }: { value: ChatStyle; onChange: (value: ChatStyle) => void }) {
  return <label className="coach-chat-style">
    <span className="sr-only">Chat style</span>
    <select aria-label="Chat style" value={value} onChange={event => onChange(event.target.value as ChatStyle)}>
      <option value="classic">Classic chat</option>
      <option value="shadcn">shadcn chat</option>
    </select>
  </label>
}

function ToolOutput({ title, value }: { title: string; value: string }) {
  let text = value
  try { text = JSON.stringify(JSON.parse(value), null, 2) } catch { /* Tool output may be plain text. */ }
  const lines = useHighlightedCode(text, 'json')
  return <CodeBlock size="sm" className="my-2">
    <CodeBlockHeader><CodeBlockTitle>{title}</CodeBlockTitle><CodeBlockActions><CodeBlockCopyButton value={text} aria-label={`Copy ${title.toLowerCase()}`} /></CodeBlockActions></CodeBlockHeader>
    <CodeBlockContent wrap className="max-h-72">{lines.map((line, index) => <CodeBlockLine key={index}>{line}</CodeBlockLine>)}</CodeBlockContent>
  </CodeBlock>
}

type Step = {
  kind: 'jev' | 'tool' | 'response'
  title: string
  status: 'running' | 'done' | 'error'
  detail?: string
  args?: string
  result?: string
  ms?: number
}

/** Uses the existing Coach events; this view never starts a separate agent. */
export function ShadcnActivityTrace({ steps, finished, duration, modelName }: { steps: Step[]; finished?: boolean; duration?: number; modelName?: string | null }) {
  return <Trace className="mb-5" aria-label="Coach activity">
    {steps.map((step, index) => {
      const running = !finished && step.status === 'running'
      const interrupted = finished && step.status === 'running'
      const Icon = running ? LoaderCircle : step.status === 'error' || interrupted ? CircleAlert : step.kind === 'tool' ? Wrench : Check
      const line = <TraceLine status={running ? 'running' : step.status === 'error' || interrupted ? 'error' : undefined}>
        <TraceIcon><Icon className={running ? 'animate-spin motion-reduce:animate-none' : undefined} /></TraceIcon>
        <TraceTitle>{interrupted ? `Interrupted: ${step.title}` : step.title}</TraceTitle>
        {step.ms !== undefined && <TraceDescription>{(step.ms / 1000).toFixed(1)}s</TraceDescription>}
      </TraceLine>
      return step.args || step.result || step.detail
        ? <TraceCollapsible key={index}><TraceCollapsibleTrigger>{line}</TraceCollapsibleTrigger><TraceCollapsibleContent>
            {step.detail && <p className="text-xs">{step.detail}</p>}
            {step.args && <ToolOutput title="Input" value={step.args} />}
            {step.result && <ToolOutput title="Output" value={step.result} />}
          </TraceCollapsibleContent></TraceCollapsible>
        : <div key={index}>{line}</div>
    })}
    {(duration !== undefined || modelName) && <p className="mt-1 text-xs text-muted-foreground">{[modelName, duration !== undefined ? `${duration.toFixed(1)}s` : undefined].filter(Boolean).join(' · ')}</p>}
  </Trace>
}

export function ShadcnPreparing() {
  return <Trace role="status"><TraceLine status="running"><TraceIcon><Sparkles /></TraceIcon><TraceTitle>Preparing a response</TraceTitle></TraceLine></Trace>
}

type ChatMessage = {
  id: string
  role: 'user' | 'assistant'
  content: string
  error?: string
  activity?: { steps: Step[]; finished?: boolean }
  responseDuration?: number
  model?: string
  followUps?: string[]
}

type ShadcnChatProps = {
  messages: ChatMessage[]
  busy: boolean
  draft: string
  onDraftChange: (value: string) => void
  composerRef: RefObject<HTMLTextAreaElement | null>
  onSend: (value?: string) => void
  onStop: () => void
  onReset: () => void
  onNewThread: () => void
  onRetry: (index: number) => void
  onCopy: (id: string, content: string) => void
  copiedId: string | null
  renderReply: (index: number) => ReactNode
  model: string
  models: { id: string; label: string }[]
  onModelChange: (value: string) => void
  threads: { id: string; title: string }[]
  selectedThreadId: string
  onSelectThread: (id: string) => void
  error: string | null
  notice?: string
}

// Composition copied from shadcn's Chat pattern. Only the data and actions are SGym's.
// https://ui.shadcn.com/docs/ai-elements/base/chat
export function ShadcnChat({ composerRef, ...props }: ShadcnChatProps) {
  const { messages, busy, draft } = props
  return <MessageScrollerProvider key={props.selectedThreadId} autoScroll>
    <div className="relative mx-auto flex w-full max-w-3xl flex-col gap-4 border-x border-border">
      <div className="flex h-[calc(100dvh-68px-var(--training-tabs))] min-h-80 w-full flex-col gap-4 min-[1000px]:h-[calc(100dvh-68px)]">
        <div className="flex items-start justify-between gap-4 p-8 pb-4">
          <div className="flex flex-col gap-1">
            <div className="font-medium">{messages.length ? props.threads.find(thread => thread.id === props.selectedThreadId)?.title : 'New Thread'}</div>
            <div className="text-sm text-muted-foreground">Ask about your training, progress, or next workout.</div>
          </div>
          <Button variant="outline" size="icon" aria-label="Reset conversation" title="Reset" onClick={props.onReset} disabled={busy}><RotateCw /></Button>
        </div>
        <div className="min-h-0 flex-1">
          {messages.length === 0 ? <Empty className="h-full"><EmptyHeader>
            <EmptyMedia variant="icon"><MessageCircleDashed /></EmptyMedia>
            <EmptyTitle>What should we train?</EmptyTitle>
            <EmptyDescription>Your coach can review your progress, plan workouts, and help you train. Press send to start.</EmptyDescription>
          </EmptyHeader></Empty> : <MessageScroller>
            <MessageScrollerViewport><MessageScrollerContent aria-busy={busy} className="gap-6 px-8 py-0">
              {messages.map((message, index) => <MessageScrollerItem key={message.id} messageId={message.id} scrollAnchor={message.role === 'user'}>
                <Message align={message.role === 'user' ? 'end' : 'start'}><MessageContent className="gap-3">
                  {message.role === 'user' ? <Bubble align="end" variant="muted"><BubbleContent>{message.content}</BubbleContent></Bubble> : <>
                    {message.activity?.steps.length ? <ShadcnActivityTrace steps={message.activity.steps} finished={message.activity.finished || !busy || index !== messages.length - 1} duration={message.responseDuration} /> : busy && index === messages.length - 1 && !message.content ? <ShadcnPreparing /> : null}
                    {props.renderReply(index)}
                    {message.error && <div role="alert" className="text-sm text-destructive">{message.error}<Button variant="ghost" size="sm" disabled={busy} onClick={() => props.onRetry(index)}>Retry</Button></div>}
                    {!busy && message.followUps?.map(question => <Button key={question} variant="outline" size="sm" className="h-auto justify-start whitespace-normal text-left" onClick={() => props.onSend(question)}>{question}</Button>)}
                    {message.content && !busy && <MessageFooter><Button variant="ghost" size="icon-xs" aria-label="Copy response" onClick={() => props.onCopy(message.id, message.content)}>{props.copiedId === message.id ? <Check /> : <Copy />}</Button></MessageFooter>}
                  </>}
                </MessageContent></Message>
              </MessageScrollerItem>)}
            </MessageScrollerContent></MessageScrollerViewport>
            <MessageScrollerButton />
          </MessageScroller>}
        </div>
        <div className="p-8 pt-0">
          {props.notice && <p role="status" className="mb-3 text-sm text-muted-foreground">{props.notice}</p>}
          {props.error && <p role="alert" className="mb-3 text-sm text-destructive">{props.error}</p>}
          <form className="w-full" onSubmit={event => { event.preventDefault(); if (!busy) props.onSend() }}>
            <InputGroup>
              <InputGroupTextarea ref={composerRef} value={draft} onChange={event => props.onDraftChange(event.target.value)} placeholder="Ask your coach…" aria-label="Message" className="min-h-14" onKeyDown={event => {
                if (event.key === 'Enter' && !event.shiftKey && !event.nativeEvent.isComposing) { event.preventDefault(); if (!busy) props.onSend() }
              }} />
              <InputGroupAddon align="block-end" className="pt-1">
                <DropdownMenu><DropdownMenuTrigger render={<InputGroupButton aria-label="Chat actions" type="button" size="icon-sm" variant="outline" />}><Plus /></DropdownMenuTrigger>
                  <DropdownMenuContent align="start" side="top" className="w-56">
                    <DropdownMenuItem onClick={props.onNewThread} disabled={busy}><Plus />New chat</DropdownMenuItem>
                    <DropdownMenuItem onClick={() => props.onSend('Show me a full SGym UI demo')} disabled={busy}><Sparkles />Show workout components</DropdownMenuItem>
                    <DropdownMenuSeparator />
                    {props.threads.map(thread => <DropdownMenuItem key={thread.id} onClick={() => props.onSelectThread(thread.id)}>{thread.title}{thread.id === props.selectedThreadId && <Check className="ml-auto" />}</DropdownMenuItem>)}
                  </DropdownMenuContent>
                </DropdownMenu>
                <DropdownMenu><DropdownMenuTrigger render={<InputGroupButton type="button" aria-label="Choose AI model" />}>
                  {props.models.find(model => model.id === props.model)?.label ?? props.model}<ChevronDown />
                </DropdownMenuTrigger><DropdownMenuContent align="start" side="top" className="w-64">
                  {props.models.map(model => <DropdownMenuItem key={model.id} onClick={() => props.onModelChange(model.id)}>{model.label}{model.id === props.model && <Check className="ml-auto" />}</DropdownMenuItem>)}
                </DropdownMenuContent></DropdownMenu>
                {busy ? <InputGroupButton type="button" variant="default" size="icon-sm" className="ml-auto" aria-label="Stop response" onClick={props.onStop}><Square /></InputGroupButton>
                  : <InputGroupButton type="submit" variant="default" size="icon-sm" disabled={!draft.trim()} className="ml-auto" aria-label="Send"><ArrowUp /></InputGroupButton>}
              </InputGroupAddon>
            </InputGroup>
          </form>
        </div>
      </div>
    </div>
  </MessageScrollerProvider>
}
