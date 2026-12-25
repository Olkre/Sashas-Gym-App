import { CoachXYChart } from './CoachXYChart'
import { parseCoachXYChart } from './coachXYChartParse'
import { useEffect, useRef, useState } from 'react'
import { mount, type Mounted } from 'pele'

export function MermaidDiagram({ source, streaming = false }: { source: string; streaming?: boolean }) {
  const chart = parseCoachXYChart(source)
  const hostRef = useRef<HTMLDivElement>(null)
  const mountedRef = useRef<Mounted | null>(null)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    if (parseCoachXYChart(source)) return
    const el = hostRef.current
    if (!el) return
    setFailed(false)

    if (mountedRef.current) {
      mountedRef.current.destroy()
      mountedRef.current = null
    }

    let hadError = false
    const instance = mount(el, source, {
      responsive: true,
      zoom: 'auto',
      onError: () => {
        hadError = true
        setFailed(true)
      },
    })
    mountedRef.current = instance
    if (hadError || instance.error) setFailed(true)

    return () => {
      instance.destroy()
      if (mountedRef.current === instance) mountedRef.current = null
    }
  }, [source])

  if (chart) return <CoachXYChart chart={chart} />

  if (failed) {
    if (streaming) {
      return (
        <div className="my-2 rounded-2xl border border-border bg-card/60 px-3.5 py-3 text-xs text-muted-foreground">
          Rendering diagram…
        </div>
      )
    }
    return (
      <pre className="my-2 overflow-x-auto rounded-2xl border border-border bg-muted/40 p-3 text-xs text-foreground">
        <code>{source}</code>
      </pre>
    )
  }

  return (
    <div
      className="pele sgym-pele-diagram my-2 overflow-x-auto rounded-2xl border border-border bg-card p-3 shadow-xs"
      style={
        {
          '--pele-bg': 'var(--card)',
          '--pele-fg': 'var(--foreground)',
          '--pele-muted': 'var(--muted-foreground)',
          '--pele-line': 'var(--foreground)',
          '--pele-surface': 'var(--muted)',
          '--pele-surface-alt': 'var(--secondary)',
          '--pele-border': 'var(--border)',
          '--pele-accent': 'var(--primary)',
          '--pele-font': 'var(--font-sans)',
          '--pele-radius': 'var(--radius)',
        } as React.CSSProperties
      }
    >
      <div ref={hostRef} className="min-h-12 w-full" />
    </div>
  )
}
