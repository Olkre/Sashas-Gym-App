export type XYChart = { title: string; yLabel: string; labels: string[]; series: { kind: 'bar' | 'line'; values: number[] }[]; range?: [number, number] }
export function parseCoachXYChart(source: string): XYChart | null {
  const lines = source.split(/\r?\n/).map(s => s.trim()).filter(Boolean)
  if (!['xychart-beta', 'barChart', 'lineChart'].includes(lines.shift() ?? '')) return null
  const chart: XYChart = { title: '', yLabel: '', labels: [], series: [] }
  const unquote = (s: string) => s.trim().replace(/^"|"$/g, '')
  for (const line of lines) {
    if (line.startsWith('title ')) chart.title = unquote(line.slice(6))
    else if (/^x-axis\s+.*\[.*\]$/.test(line)) chart.labels = line.slice(line.indexOf('[') + 1, -1).split(',').map(unquote)
    else if (line.startsWith('y-axis')) {
      let rest = line.slice(6).trim()
      const label = rest.match(/^"([^"]*)"/)
      if (label) { chart.yLabel = label[1]; rest = rest.slice(label[0].length).trim() }
      const parts = rest.replaceAll('-->', ' ').replaceAll('|', ' ').trim().split(/\s+/).filter(Boolean)
      const nums = parts.map(Number)
      if (nums.some(n => !Number.isFinite(n)) || (nums.length > 0 && (nums.length < 2 || Math.min(...nums) === Math.max(...nums)))) return null
      if (nums.length) chart.range = [Math.min(...nums), Math.max(...nums)]
    } else {
      const match = line.match(/^(bar|line)\s+\[([^\]]+)\]$/)
      if (!match) return null
      const parts = match[2].split(',').map(s => s.trim())
      const values = parts.map(Number)
      if (parts.some(s => !s) || values.some(n => !Number.isFinite(n))) return null
      chart.series.push({ kind: match[1] as 'bar' | 'line', values })
    }
  }
  if (chart.range && chart.series.length) {
    const values = chart.series.flatMap(s => s.values)
    chart.range = [Math.min(chart.range[0], ...values), Math.max(chart.range[1], ...values)]
  }
  return chart.labels.length && chart.labels.every(Boolean) && chart.series.length && chart.series.every(s => s.values.length === chart.labels.length) ? chart : null
}
