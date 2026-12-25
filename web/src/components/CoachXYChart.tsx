import type { XYChart } from './coachXYChartParse'
export function CoachXYChart({ chart }: { chart: XYChart }) {
  const values = chart.series.flatMap(s => s.values)
  const lo = chart.range?.[0] ?? Math.min(0, ...values), hi = chart.range?.[1] ?? Math.max(1, ...values)
  const x = (i: number) => 45 + (i + .5) * 330 / chart.labels.length
  const y = (v: number) => 190 - (v - lo) / (hi - lo || 1) * 150
  const description = [chart.title, chart.yLabel, ...chart.series.map(s => `${s.kind}: ${s.values.map((v, i) => `${chart.labels[i]}: ${v}`).join(', ')}`)].filter(Boolean).join('. ')
  return <div className="my-2 rounded-2xl border border-border bg-card p-3 text-foreground" role="img" aria-label={description}>
    {chart.title && <div className="font-semibold">{chart.title}</div>}{chart.yLabel && <div className="text-xs text-muted-foreground">{chart.yLabel}</div>}
    <svg viewBox="0 0 400 230" className="w-full" aria-hidden="true">
      <path d="M45 40V190H375" fill="none" stroke="currentColor" opacity=".4" />
      <text x="40" y="43" textAnchor="end" fill="currentColor" fontSize="10">{hi}</text><text x="40" y="193" textAnchor="end" fill="currentColor" fontSize="10">{lo}</text>
      {chart.series.map((s, j) => s.kind === 'bar' ? s.values.map((v, i) => <rect key={`${j}-${i}`} x={x(i)-8+j*4} y={Math.min(y(v), y(lo))} width="12" height={Math.abs(y(lo)-y(v))} fill={['var(--primary)', 'var(--foreground)', 'var(--muted-foreground)'][j % 3]} opacity={.8} />) : <polyline key={j} points={s.values.map((v, i) => `${x(i)},${y(v)}`).join(' ')} fill="none" stroke={['var(--primary)', 'var(--foreground)', 'var(--muted-foreground)'][j % 3]} strokeWidth="3" />)}
      {chart.labels.map((label, i) => <text key={i} x={x(i)} y="208" textAnchor="middle" fill="currentColor" fontSize="9">{label}</text>)}
    </svg>
  </div>
}
