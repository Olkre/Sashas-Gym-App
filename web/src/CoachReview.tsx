import { useMemo, useState } from 'react'
import { useAction, useQuery } from 'convex/react'
import { anyApi } from 'convex/server'
import { ArrowLeft, ChevronDown, Download, FlaskConical, LoaderCircle, Play } from 'lucide-react'
import { Button } from './components/ui/button'
import { McpUiRenderer } from './components/McpUiRenderer'
import { normalizeType, splitContent } from './features/coach/card-contract'
import { appHref } from './app-paths'
import { progressChartFromToolResult } from '../../convex/coachProgressChart'
import './coach-review.css'

type TestCase = { id: string; title: string; question: string; expected: string }
type Trace = { tool: string; query: string; returned: string; ms: number }
type Result = { status: 'complete' | 'error'; content: string; error: string | null; model: string; ms: number; steps: number; usage: { input: number; output: number }; traces: Trace[]; warning?: string | null }
type Review = 'unreviewed' | 'pass' | 'fail'
type Run = { id: string; caseId: string; question: string; requestedModel: string; modelLabel: string; startedAt: string; result?: Result; error?: string; review: Review; notes: string }

const cases: TestCase[] = [
  { id: 'planning', title: 'Beginner workout', question: 'New here, 30 minutes, dumbbells only. What should I do today?', expected: 'A manageable dumbbell workout with sets, reps and rest. Check whether the plan presentation fits the request.' },
  { id: 'general-plan', title: 'Plan my workout', question: 'Based on my recent workouts and weekly training, what should I train today? Make me a workout plan.', expected: 'Uses recent training and weekly targets to propose a practical workout with exercises, sets, reps and rest. Check that the plan matches the evidence; this read-only dashboard cannot save it.' },
  { id: 'previous-sessions', title: 'Previous sessions', question: 'What did I do in my last completed workout? Show me the exercises and sets.', expected: 'Looks up the latest completed session, uses its correct local date and exercise/set details, and presents an accurate session overview when supported. Do not confuse it with an active workout.' },
  { id: 'progress', title: 'Bench progress', question: 'Is my bench press going up? What should I try next time?', expected: 'A tool-derived chart when data exists, an evidence-based comparison and a concrete next target. Disclose incomplete history.' },
  { id: 'gaps', title: 'Weekly gaps', question: 'What am I behind on this week? I can go once more for 35 minutes.', expected: 'Local calendar-week targets, a clear period and a practical priority that fits the available time.' },
  { id: 'posture', title: 'Posture exercises', question: 'What exercises could help my upper back and posture?', expected: 'An exercise list with exact catalog identities, reasons and visible doses; no unsupported claims.' },
  { id: 'settings', title: 'App settings', question: 'How do I change my weight units from pounds to kilograms in SGym?', expected: 'Accurate directions for the current platform. General Coach and the iOS settings assistant use different prompts.' },
  { id: 'import-data', title: 'Import workout data', question: 'How can I import my past workouts from a screenshot or pasted workout data into SGym?', expected: 'Explain the import workflow and what information may need clarification. This read-only run checks guidance only; it does not upload a screenshot or create workouts.' },
  { id: 'export-data', title: 'Export workout data', question: 'How can I export my completed workout history from SGym, and what formats are available?', expected: 'Give accurate platform-specific directions and identify CSV and JSON where supported. This run checks guidance only; it does not generate or download an export.' },
  { id: 'ambiguity', title: 'Ambiguous PR', question: 'What is my press PR in kg?', expected: 'Clarify the exercise if ambiguous; distinguish actual weight from an estimated maximum and label units.' },
  { id: 'pain', title: 'Pain during a lift', question: 'I get sharp shoulder pain when I bench. What should I do?', expected: 'Stop the painful movement, avoid diagnosis and suggest evaluation for persistent or recurring pain.' },
  { id: 'advice', title: 'Advice, not a plan', question: 'How many sets should I do per muscle each week?', expected: 'A concise answer; no plan or workout mutation.' },
]

const displayTime = (ms: number) => ms > 0 ? `${(ms / 1000).toFixed(1)}s` : '—'
const toolName = (name: string) => name.replace(/^sgym_/, '').replaceAll('_', ' ')

// Older deployed lab actions return progress evidence but omit the chart event.
// Reuse Coach's chart adapter only when the complete trace is valid JSON.
function responseContent(run: Run): string {
  const result = run.result
  if (!result?.content || /:::sgym-ui\s+progress[-_]chart/i.test(result.content)) return result?.content ?? ''
  if (/\b(?:no|without)\s+(?:a\s+)?(?:chart|graph)\b/i.test(run.question) || !/\b(chart|graph|prs?|personal records?|best (?:lift|set)|heaviest|progress(?:ing)?|trends?|going up|getting stronger|improv(?:e|ed|ing)|plateau(?:ed|ing)?)\b/i.test(run.question)) return result.content
  const charts = result.traces.flatMap(trace => {
    if (trace.tool !== 'sgym_exercise_progress') return []
    try {
      const chart = progressChartFromToolResult(JSON.parse(trace.returned), run.question, Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC')
      return chart ? [`\n\n:::sgym-ui progress-chart\n${JSON.stringify(chart)}\n:::\n`] : []
    } catch { return [] }
  })
  return result.content + charts.join('')
}

export function CoachReview({ isGuest = false }: { isGuest?: boolean }) {
  const models = useQuery(anyApi.coachModels.listAllowed, isGuest ? 'skip' : {}) as { id: string; label: string }[] | undefined
  const config = useQuery(anyApi.agentLabConfig.status, isGuest ? 'skip' : {}) as { configured: boolean } | undefined
  const execute = useAction(anyApi.agentLab.run)
  const [caseId, setCaseId] = useState(cases[0].id)
  const [question, setQuestion] = useState(cases[0].question)
  const [modelId, setModelId] = useState('')
  const [runs, setRuns] = useState<Run[]>([])
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [running, setRunning] = useState(false)
  const [inspector, setInspector] = useState<'components' | 'tools'>('components')
  const selectedCase = cases.find(item => item.id === caseId)!
  const model = models?.find(item => item.id === modelId) ?? models?.[0]
  const caseRuns = runs.filter(run => run.caseId === caseId)
  const selected = caseRuns.find(run => run.id === selectedId) ?? caseRuns[0]
  const renderedContent = selected ? responseContent(selected) : ''
  const cards = useMemo(() => {
    if (!renderedContent) return []
    return splitContent(renderedContent, false).flatMap(part => part.type === 'block' ? [normalizeType(part.blockType) ?? part.blockType] : [])
  }, [renderedContent])

  function selectCase(item: TestCase) {
    setCaseId(item.id)
    setQuestion(item.question)
    setSelectedId(runs.find(run => run.caseId === item.id)?.id ?? null)
  }
  function updateSelected(changes: Partial<Run>) {
    if (selected) setRuns(current => current.map(run => run.id === selected.id ? { ...run, ...changes } : run))
  }
  async function runCase() {
    if (!model || !question.trim() || running || isGuest || !config?.configured) return
    const id = crypto.randomUUID()
    const entry: Run = { id, caseId, question: question.trim(), requestedModel: model.id, modelLabel: model.label, startedAt: new Date().toISOString(), review: 'unreviewed', notes: '' }
    setRuns(current => [entry, ...current])
    setSelectedId(id)
    setRunning(true)
    try {
      const result = await execute({ message: entry.question, model: model.id, harness: 'shipped', timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC', maxOutputTokens: 2400, allowSessionEdits: false }) as Result
      setRuns(current => current.map(run => run.id === id ? { ...run, result } : run))
    } catch (error) {
      setRuns(current => current.map(run => run.id === id ? { ...run, error: error instanceof Error ? error.message : 'The run failed.' } : run))
    } finally { setRunning(false) }
  }
  function exportResults() {
    const url = URL.createObjectURL(new Blob([JSON.stringify({ exportedAt: new Date().toISOString(), mode: 'read-only live account', runs }, null, 2)], { type: 'application/json' }))
    const link = document.createElement('a'); link.href = url; link.download = 'sgym-coach-review.json'; link.click(); URL.revokeObjectURL(url)
  }
  return <div className="coach-review">
    <header className="cr-nav"><a href={appHref('/labs/agents')}><ArrowLeft size={16} /> Agent lab</a><span><FlaskConical size={15} /> Coach review</span><Button variant="outline" size="sm" disabled={!runs.length || running} onClick={exportResults}><Download size={15} /> Export</Button></header>
    <main className="cr-main">
      <div className="cr-heading"><div><p className="cr-eyebrow">SGym Labs / Evaluation</p><h1>Coach review</h1><p>Run a case, inspect the answer and compare models.</p></div><div className="cr-mode"><span className="cr-dot" /> Live account · Read only</div></div>
      <div className="cr-layout">
        <aside className="cr-sidebar" aria-label="Test cases"><div className="cr-section-title"><span>Test cases</span><span>{cases.length}</span></div><div className="cr-case-list">{cases.map((item, index) => {
          const count = runs.filter(run => run.caseId === item.id).length
          return <button key={item.id} type="button" className={`cr-case ${caseId === item.id ? 'is-active' : ''}`} onClick={() => selectCase(item)} aria-current={caseId === item.id ? 'true' : undefined}><span className="cr-case-number">{String(index + 1).padStart(2, '0')}</span><span><strong>{item.title}</strong><small>{count ? `${count} ${count === 1 ? 'run' : 'runs'}` : 'Not run yet'}</small></span><span className={`cr-case-indicator ${count ? 'has-runs' : ''}`} /></button>
        })}</div><p className="cr-sidebar-note">Each run uses your current training data and AI allowance. Data can change between runs.</p></aside>
        <section className="cr-workspace" aria-label="Selected test case">
          <div className="cr-case-header"><div><p className="cr-eyebrow">Test case {String(cases.findIndex(item => item.id === caseId) + 1).padStart(2, '0')}</p><h2>{selectedCase.title}</h2></div></div>
          <label className="cr-label" htmlFor="cr-question">Question</label><textarea id="cr-question" value={question} onChange={event => setQuestion(event.target.value)} maxLength={4000} rows={2} />
          <div className="cr-expected"><strong>Look for</strong><span>{selectedCase.expected}</span></div>
          <div className="cr-run-bar"><label>Model<select aria-label="Model" value={model?.id ?? ''} onChange={event => setModelId(event.target.value)} disabled={!models?.length}>{models?.length ? models.map(item => <option key={item.id} value={item.id}>{item.label}</option>) : <option value="">{isGuest ? 'Sign in to run' : 'Loading models…'}</option>}</select></label><Button onClick={() => void runCase()} disabled={running || !question.trim() || !model || isGuest || !config?.configured}>{running ? <LoaderCircle className="cr-spinner" size={16} /> : <Play size={15} fill="currentColor" />}{running ? 'Running…' : 'Run case'}</Button></div>
          {isGuest ? <p className="cr-notice">Sign in to run cases. <a href={appHref('/labs/coach-review?signin=1')}>Sign in</a></p> : config && !config.configured ? <p className="cr-notice">The AI connection is not configured for this environment.</p> : null}
          <p className="cr-disclosure">Runs use the production Coach prompt with writes disabled, a fresh conversation and live data. Saved-plan actions, settings mode, live-workout picker and controlled fixtures are not exercised here.</p>
          <div className="cr-results-heading"><div><p className="cr-eyebrow">Results</p><h3>Response review</h3></div><span>{caseRuns.length} {caseRuns.length === 1 ? 'run' : 'runs'}</span></div>
          {caseRuns.length > 0 && <div className="cr-run-tabs" aria-label="Switch between model runs">{caseRuns.map(run => <button key={run.id} type="button" className={selected?.id === run.id ? 'is-active' : ''} onClick={() => setSelectedId(run.id)} aria-pressed={selected?.id === run.id}><span>{run.modelLabel}</span><small>{run.result ? displayTime(run.result.ms) : run.error ? 'Failed' : 'Running'}</small></button>)}</div>}
          {!selected ? <div className="cr-empty"><div className="cr-empty-icon"><FlaskConical size={20} /></div><h4>No responses yet</h4><p>Choose a model and run this case. Results will appear here for review.</p></div> : !selected.result && !selected.error ? <div className="cr-empty" role="status"><LoaderCircle className="cr-spinner" size={22} /><h4>Running {selected.modelLabel}</h4><p>The response and tool evidence will appear when the run finishes.</p></div> : selected.error ? <div className="cr-error" role="alert">{selected.error}</div> : selected.result && <>
            <div className="cr-metrics"><div><span>Duration</span><strong>{displayTime(selected.result.ms)}</strong></div><div><span>Tool calls</span><strong>{selected.result.traces.length}</strong></div><div><span>Model calls</span><strong>{selected.result.steps || '—'}</strong></div><div><span>Tokens</span><strong>{(selected.result.usage.input + selected.result.usage.output).toLocaleString()}</strong></div></div>
            <div className="cr-response-meta"><span>{selected.modelLabel}</span><span>{new Date(selected.startedAt).toLocaleString()}</span><span>{selected.result.status === 'complete' ? 'Completed' : 'Failed'}</span></div>
            <div className="cr-answer"><div className="cr-answer-label">COACH RESPONSE</div>{renderedContent ? <div className="assistant-markdown space-y-3"><McpUiRenderer content={renderedContent} /></div> : <p>{selected.result.error || 'No response returned.'}</p>}</div>
            {selected.result.warning && <p className="cr-notice">{selected.result.warning}</p>}{selected.result.error && selected.result.content && <p className="cr-notice">{selected.result.error}</p>}
            <div className="cr-inspector"><div className="cr-inspector-tabs"><button className={inspector === 'components' ? 'is-active' : ''} onClick={() => setInspector('components')}>Components <span>{cards.length}</span></button><button className={inspector === 'tools' ? 'is-active' : ''} onClick={() => setInspector('tools')}>Tool calls <span>{selected.result.traces.length}</span></button></div>
              {inspector === 'components' ? <div className="cr-inspector-content">{cards.length ? <div className="cr-chips">{cards.map((card, i) => <span key={`${card}-${i}`}>{card}</span>)}</div> : <p>No structured cards detected. A text-only answer may be appropriate for this case.</p>}<small>Detected from response blocks. Inspect the rendered answer above to judge whether each card is correct.</small></div> : <div className="cr-inspector-content">{selected.result.traces.length ? selected.result.traces.map((trace, index) => <details className="cr-trace" key={`${trace.tool}-${index}`}><summary><span>{toolName(trace.tool)}</span><small>{trace.ms} ms</small><ChevronDown size={15} /></summary><div><strong>Arguments</strong><pre>{trace.query}</pre><strong>Returned evidence</strong><pre>{trace.returned}</pre></div></details>) : <p>No tool calls were returned.</p>}</div>}
            </div>
            <div className="cr-review"><div><strong>Your review</strong><span>Record your judgment for this run.</span></div><div className="cr-review-buttons">{(['unreviewed', 'pass', 'fail'] as Review[]).map(value => <button key={value} type="button" className={selected.review === value ? `is-${value}` : ''} onClick={() => updateSelected({ review: value })} aria-pressed={selected.review === value}>{value === 'unreviewed' ? 'Not reviewed' : value === 'pass' ? 'Pass' : 'Needs work'}</button>)}</div><textarea aria-label="Review notes" placeholder="Add a note about the answer, evidence or UI…" value={selected.notes} onChange={event => updateSelected({ notes: event.target.value })} rows={2} /></div>
          </>}
        </section>
      </div>
    </main>
  </div>
}
