import { appHref } from './app-paths'
import { useRef, useState, type FormEvent } from 'react'
import { useAction, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ArrowLeft, ArrowUpRight, Check, ChevronDown, Copy, Download, FlaskConical, LoaderCircle, Play, RotateCcw, Trophy } from 'lucide-react'
import { Button } from './components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from './components/ui/card'
import { Textarea } from './components/ui/textarea'
import { McpUiRenderer } from './components/McpUiRenderer'
import './agent-lab.css'

const api = anyApi
type Harness = 'shipped' | 'sgym' | 'vercel' | 'openai' | 'pi'
type Result = {
  harness: Harness; status: 'complete' | 'error'; content: string; error: string | null
  model: string; ms: number; steps: number; usage: { input: number; output: number }
  traces: { tool: string; query: string; returned: string; ms: number }[]; maxOutputTokens: number
  warning?: string | null
}
type RunInput = { message: string; model: string; timeZone: string; maxOutputTokens: 700 | 2400 | 4000; allowSessionEdits: boolean }
type Run = { id: string; input: RunInput; harnesses: Harness[]; results: Partial<Record<Harness, Result>>; streaming: Partial<Record<Harness, string>>; pending: Harness[]; winner: Harness | null }
const harnesses: { id: Harness; label: string; short: string; description: string; className: string; source: string }[] = [
  { id: 'sgym', label: 'SGym expanded', short: 'Custom loop', description: 'The expanded SGym loop with training history, requested completed-session property edits, and room for a detailed answer.', className: 'sgym', source: 'https://openai.com/index/unrolling-the-codex-agent-loop/' },
  { id: 'pi', label: 'SGym Pi Durable', short: 'Pi · Cloudflare', description: 'Pi Durable runs the SGym tool loop in a Cloudflare Durable Object, with the same model, tools, and budgets.', className: 'pi', source: 'https://github.com/cloudflare/agents/blob/main/docs/agents/harnesses/pi.md' },
  { id: 'vercel', label: 'Vercel AI SDK', short: 'ToolLoopAgent', description: 'Vercel’s maintained agent loop handles model calls, parallel tools, and stopping conditions.', className: 'vercel', source: 'https://ai-sdk.dev/docs/agents/building-agents' },
  { id: 'openai', label: 'OpenAI Agents SDK', short: 'Runner', description: 'OpenAI’s SDK orchestrates the same question, model, and SGym tools in its own runner.', className: 'openai', source: 'https://openai.github.io/openai-agents-js/guides/running-agents/' },
  { id: 'shipped', label: 'Current coach settings', short: 'Production coach', description: 'Production Coach prompt and shared MCP read tools at the selected output budget. Workout writes are disabled for this comparison.', className: 'shipped', source: 'https://github.com/openai/openai-agents-js' },
]
const examples = [
  { label: 'Plan my next workout', question: 'Look at my last 5 workouts, my weekly muscle balance, and my active workout if I have one. What should I train next? Give exercises, sets, reps, and starting weights grounded in my history.' },
  { label: 'Understand my bench progress', question: 'Analyze my bench press progress over the last 90 days. Have I plateaued? Use the logged sets to explain your reasoning and suggest a concrete 4-week plan.' },
  { label: 'Find neglected muscles', question: 'Which individual muscles have I neglected over the last 30 days? Compare direct and weighted sets, explain the limits of category goals, and suggest how to rebalance next week.' },
]
const futureOptions = [
  { name: 'Codex harness', detail: 'Managed Agents API or a hosted App Server. The closest test of Codex’s actual context and tool orchestration.', url: 'https://developers.openai.com/api/docs/guides/agents-api/overview' },
  { name: 'Vercel eve', detail: 'A full agent framework with skills, durable workflows, and sandbox workspaces for longer coaching tasks.', url: 'https://vercel.com/eve' },
  { name: 'Cloudflare Think', detail: 'An experimental durable harness with conversation persistence, compaction, and resumable streams.', url: 'https://developers.cloudflare.com/agents/harnesses/think/' },
]

export function AgentLab({ isGuest = false }: { isGuest?: boolean }) {
  const models = useQuery(api.coachModels.listAllowed, {}) as { id: string; label: string }[] | undefined
  const config = useQuery(api.agentLabConfig.status, {}) as { configured: boolean; piConfigured: boolean } | undefined
  const execute = useAction(api.agentLab.run)
  const [modelChoice, setModelChoice] = useState('')
  const model = modelChoice || models?.[0]?.id || ''
  const [message, setMessage] = useState(examples[0].question)
  const [selected, setSelected] = useState<Harness[]>(['sgym', 'vercel', 'openai'])
  const [budget, setBudget] = useState<700 | 2400 | 4000>(2400)
  const [allowSessionEdits, setAllowSessionEdits] = useState(false)
  const [blind, setBlind] = useState(false)
  const [run, setRun] = useState<Run | null>(null)
  const liveProgress = useQuery(api.agentLabProgress.byRun, run ? { streamId: run.id } : 'skip') as { harness: Harness; content: string; activity?: string; status: string }[] | undefined
  const [notice, setNotice] = useState('')
  const [copied, setCopied] = useState<Harness | null>(null)
  const activeRun = useRef('')
  const running = Boolean(run?.pending.length)
  const piUnavailable = selected.includes('pi') && !config?.piConfigured
  const canRun = !piUnavailable && !isGuest && config?.configured && model && message.trim() && selected.length >= 2 && !running

  async function runLane(harness: Harness, input: RunInput, id: string) {
    let result: Result
    try { result = await execute({ ...input, harness, streamId: id }) as Result }
    catch (error) {
      result = { harness, status: 'error', content: '', error: error instanceof Error ? error.message : 'This run failed.', model: input.model, ms: 0, steps: 0, usage: { input: 0, output: 0 }, traces: [], maxOutputTokens: input.maxOutputTokens }
    }
    if (activeRun.current !== id) return
    setRun((current) => current?.id === id ? { ...current, results: { ...current.results, [harness]: result }, pending: current.pending.filter((lane) => lane !== harness) } : current)
  }

  async function compare(event: FormEvent) {
    event.preventDefault()
    if (!canRun) return
    const id = crypto.randomUUID()
    activeRun.current = id
    const input: RunInput = { message: message.trim(), model, maxOutputTokens: budget, timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC', allowSessionEdits }
    // Shuffle labels so the blind view does not always reveal the same framework.
    const order = [...selected]
    for (let index = order.length - 1; index > 0; index--) {
      const random = crypto.getRandomValues(new Uint32Array(1))[0] % (index + 1)
      ;[order[index], order[random]] = [order[random], order[index]]
    }
    setNotice('')
    setCopied(null)
    setRun({ id, input, harnesses: order, results: {}, streaming: {}, pending: order, winner: null })
    await Promise.allSettled(order.map((harness) => runLane(harness, input, id)))
  }

  async function copyResult(result: Result) {
    try {
      await navigator.clipboard.writeText(result.content)
      setCopied(result.harness)
    } catch { setNotice('Copy was unavailable. You can select the answer text or export the comparison.') }
  }

  function exportRun() {
    if (!run || running) return
    const data = { ...run, exportedAt: new Date().toISOString(), notes: run.input.allowSessionEdits ? 'Expanded SDK lanes shared training-history reads and confirmed completed-session property edits; each selected expanded agent ran independently. The current-coach control remained read-only.' : 'All agents had read-only access during this comparison.' }
    const url = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }))
    const link = document.createElement('a')
    link.href = url
    link.download = `sgym-agent-comparison-${new Date().toLocaleDateString('en-CA', { timeZone: run.input.timeZone })}.json`
    link.click()
    URL.revokeObjectURL(url)
  }

  const displayed = run?.harnesses ?? selected
  return <div className="agent-lab">
    <header className="lab-nav"><a href={appHref("/")} className="lab-back"><ArrowLeft size={18} /> Coach</a><a href={appHref("/labs/coach-review")}>Coach review <ArrowUpRight size={14} /></a><span className="lab-badge"><FlaskConical size={13} /> Experiment</span></header>
    <main className="lab-main">
      <div className="lab-intro"><p className="lab-eyebrow">A better coach starts with evidence</p><h1>Same question.<br /><span>Different agents.</span></h1><p>Compare how different agent loops use your training history. Read their answers, inspect the evidence, and pick the one that helps you most.</p></div>
      <Card className="lab-composer"><CardContent>
        <form onSubmit={compare}>
          <div className="lab-question-label"><label htmlFor="lab-question">What would you like to know?</label><span>{allowSessionEdits ? 'Session-edit access confirmed' : 'Read only until you confirm session edits'}</span></div>
          <Textarea id="lab-question" value={message} onChange={(event) => setMessage(event.target.value)} maxLength={4000} disabled={running} rows={4} placeholder="Ask a question about your training…" />
          <div className="lab-examples">{examples.map((example) => <Button key={example.label} type="button" variant="outline" size="sm" disabled={running} onClick={() => setMessage(example.question)}>{example.label}<ArrowUpRight size={13} /></Button>)}</div>
          <div className="lab-settings">
            <label>Same model for every agent<select value={model} disabled={running || !models?.length} onChange={(event) => setModelChoice(event.target.value)}>{models?.length ? models.map((item) => <option key={item.id} value={item.id}>{item.label}</option>) : <option value="">Loading models…</option>}</select></label>
            <label>Answer budget per model call<select value={budget} disabled={running} onChange={(event) => setBudget(Number(event.target.value) as typeof budget)}><option value={700}>700 tokens · Short</option><option value={2400}>2,400 tokens · Detailed</option><option value={4000}>4,000 tokens · Extended</option></select></label>
          </div>
          <fieldset className="lab-harnesses" disabled={running}><legend>Choose at least two agents</legend>{harnesses.map((harness) => <label key={harness.id} className={`lab-harness-choice ${selected.includes(harness.id) ? 'is-selected' : ''}`}><input type="checkbox" disabled={harness.id === 'pi' && !config?.piConfigured} checked={selected.includes(harness.id)} onChange={(event) => setSelected((current) => event.target.checked ? [...current, harness.id] : current.filter((id) => id !== harness.id))} /><span><strong>{harness.label}</strong><small>{harness.id === 'pi' && !config?.piConfigured ? 'Cloudflare setup required' : harness.short}</small></span></label>)}</fieldset>
          <label className="lab-edit-confirm"><input type="checkbox" checked={allowSessionEdits} disabled={running} onChange={(event) => setAllowSessionEdits(event.target.checked)} /><span><strong>Confirm session-edit access for this comparison</strong><small>When checked, expanded agents may change a completed session’s title, notes, start/end time, or duration if your prompt asks. Each selected expanded agent runs independently and may apply that edit. Exercise and set changes stay unavailable; Current coach settings stays read-only.</small></span></label>
          <div className="lab-submit-row"><p>Each selected agent makes a separate AI run.<br />Usage counts toward your existing weekly allowance.</p><Button size="lg" type="submit" disabled={!canRun} className="lab-run-button">{running ? <LoaderCircle className="lab-spinner" /> : <Play fill="currentColor" />} {running ? 'Comparing…' : `Compare ${selected.length} agents`}</Button></div>
          {isGuest && <p className="lab-notice">Sign in to compare agents with your own workout history. <a href={appHref("/labs/agents?signin=1")}>Sign in <ArrowUpRight size={13} /></a></p>}
          {!isGuest && config && !config.configured && <p className="lab-notice">Comparisons need the AI connection enabled on this environment. Set OPENROUTER_API_KEY in the Convex server settings.</p>}
          {!isGuest && config === undefined && <p className="lab-loading" role="status">Checking the comparison service…</p>}
        </form>
      </CardContent></Card>

      <section className="lab-results" aria-label="Agent comparison results">
        <div className="lab-results-header"><div><p className="lab-eyebrow">{run ? 'Your comparison' : 'Independent ways to reason'}</p><h2>{run ? running ? 'The agents are working' : 'Which answer is most useful?' : 'Same evidence. Independent loops.'}</h2></div><div className="lab-result-controls"><label className="lab-blind"><input type="checkbox" checked={blind} onChange={(event) => setBlind(event.target.checked)} /> Hide agent names</label><Button variant="outline" disabled={!run || running} onClick={exportRun}><Download /> Export</Button></div></div>
        {run && <p className="lab-run-context">{run.input.message}<span>{run.input.model} · {run.input.timeZone} · Fresh conversation for each agent</span></p>}
        <p className="lab-live-status" role="status">{run ? running ? `${run.harnesses.length - run.pending.length} of ${run.harnesses.length} runs finished. Answers appear as each run completes.` : `${run.harnesses.length} runs finished.${run.winner ? ' Your preferred answer is marked below.' : ''}` : 'Expanded agents share instructions, training-history tools, and a seven-call limit. Session editing requires confirmation for each comparison.'}</p>
        <div className="lab-result-grid">{displayed.map((id, index) => {
          const harness = harnesses.find((item) => item.id === id)!
          const result = run?.results[id]
          const progress = liveProgress?.find((item) => item.harness === id)
          const liveContent = progress?.content ?? run?.streaming[id]
          const pending = Boolean(run?.pending.includes(id))
          const winner = run?.winner === id
          const hideName = blind && Boolean(run)
          return <Card key={id} className={`lab-result-card ${winner ? 'is-winner' : ''}`}>
            <CardHeader><div className="lab-card-top"><span className={`lab-agent-mark ${hideName ? 'blind' : harness.className}`}>{hideName ? String.fromCharCode(65 + index) : id === 'vercel' ? '▲' : id === 'sgym' ? 'S' : id === 'openai' ? 'O' : id === 'pi' ? 'π' : 'C'}</span><span className={`lab-run-state ${pending ? 'is-pending' : result?.status === 'error' ? 'is-error' : ''}`}>{pending ? <><LoaderCircle className="lab-spinner" size={12} /> Working</> : result ? result.status === 'error' ? 'Failed' : 'Complete' : 'Ready'}</span></div><CardTitle>{hideName ? `Agent ${String.fromCharCode(65 + index)}` : harness.label}</CardTitle><CardDescription>{hideName ? 'Identity hidden while you compare answers.' : harness.short}</CardDescription></CardHeader>
            <CardContent className="lab-answer-container">
              {pending ? liveContent ? <div className="lab-answer"><McpUiRenderer content={liveContent} streaming /></div> : <div className="lab-pending"><LoaderCircle className="lab-spinner" size={22} /><p>{progress?.activity ?? <>Reading your history<br />and working through the question…</>}</p><small>This run has a two-minute limit.</small></div> : result?.status === 'error' ? <div className="lab-error">{liveContent && <div className="lab-answer"><McpUiRenderer content={liveContent} /></div>}<p>{result.error}</p><Button variant="outline" disabled={running} onClick={() => { if (!run) return; setRun({ ...run, results: { ...run.results, [id]: undefined }, streaming: { ...run.streaming, [id]: '' }, pending: [id], winner: run.winner === id ? null : run.winner }); void runLane(id, run.input, run.id) }}><RotateCcw /> Retry this agent</Button></div> : result ? <div className="lab-answer"><McpUiRenderer content={result.content} /></div> : <div className="lab-empty-answer"><p>{harness.description}</p><span>{id === 'shipped' ? 'Read only · Selected budget · Production prompt' : run?.input.allowSessionEdits ? 'Session-edit access confirmed' : 'Read-only run'}</span></div>}
              {result && <>
                {result.warning && <p className="lab-notice">{result.warning}</p>}
                <dl className="lab-metrics"><div><dt>Time</dt><dd>{result.ms ? `${(result.ms / 1000).toFixed(1)}s` : '—'}</dd></div><div><dt>Tokens</dt><dd>{result.status === 'complete' || result.usage.input + result.usage.output ? (result.usage.input + result.usage.output).toLocaleString() : '—'}</dd></div><div><dt>Tools</dt><dd>{result.traces.length}</dd></div><div><dt>Model calls</dt><dd>{result.steps || '—'}</dd></div></dl>
                {!hideName && <p className="lab-model-note">{result.model} · {result.maxOutputTokens.toLocaleString()} output tokens per call</p>}
                <details className="lab-traces"><summary>Inspect tool evidence <span>{result.traces.length}</span><ChevronDown size={14} /></summary>{result.traces.length ? result.traces.map((trace, traceIndex) => <details key={traceIndex} className="lab-trace"><summary>{trace.tool.replace('sgym_', '').replaceAll('_', ' ')} <small>{trace.ms} ms</small></summary><h4>Arguments</h4><pre>{trace.query}</pre><h4>Returned evidence</h4><pre>{trace.returned}</pre></details>) : <p>No SGym tools were called.</p>}</details>
                {result.status === 'complete' && <div className="lab-answer-actions"><Button variant={winner ? 'default' : 'outline'} size="sm" disabled={running} onClick={() => setRun((current) => current ? { ...current, winner: current.winner === id ? null : id } : current)}>{winner ? <Trophy /> : <Check />}{winner ? 'Preferred answer' : 'Prefer this answer'}</Button><Button variant="ghost" size="sm" aria-label="Copy answer" onClick={() => void copyResult(result)}>{copied === id ? <Check /> : <Copy />}</Button></div>}
              </>}
            </CardContent>
          </Card>
        })}</div>
        {notice && <p className="lab-notice" role="status">{notice}</p>}
        <p className="lab-method-note">Each selected agent gets a fresh conversation. Confirmed session edits may be applied by each selected expanded agent. Exercise and set changes remain unavailable. Answers stay in this page until you leave; export a comparison to keep its evidence and your preference.</p>
      </section>

      <details className="lab-research"><summary><span>What might make the coach better?<small>Findings and larger runtime options</small></span><ChevronDown size={18} /></summary><div className="lab-research-body"><p>The production Coach now shares MCP tool definitions, validates arguments, retains conversation references, and preserves exercise history for chart analysis. Compare these loops with equal tools and budgets before choosing another runtime.</p><div className="lab-future-grid">{futureOptions.map((option) => <article key={option.name}><span className="lab-future-label">Researched · Requires runtime setup</span><h3>{option.name}</h3><p>{option.detail}</p><a href={appHref(option.url)} target="_blank" rel="noreferrer">Official documentation <ArrowUpRight size={14} /></a></article>)}</div><p className="lab-research-note">The SGym Pi Durable lane runs Pi in a Cloudflare Durable Object. The live Vercel lane uses AI SDK, and the OpenAI lane uses Agents SDK. They do not execute eve or Codex. Cloudflare One is a security platform; Think is its agent-harness option. All lanes use the same authenticated Convex tools behind MCP. Pi’s model requests and tool calls pass through a private bridge so Convex enforces the same identity, permissions, and usage limits.</p></div></details>
    </main><footer className="lab-footer">SGym Labs · Find the coach that earns your trust.</footer>
  </div>
}
