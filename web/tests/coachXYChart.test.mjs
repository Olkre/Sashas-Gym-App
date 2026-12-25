import { test } from 'node:test'
import assert from 'node:assert/strict'
import { parseCoachXYChart } from '../src/components/coachXYChartParse.ts'

test('parses aliases, ticks, and multiple series', () => {
  const chart = parseCoachXYChart(`barChart
    title "Weight"
    x-axis [Sep 12, Sep 15]
    y-axis "lb" --> 155 | 160 | 170
    bar [158.5, 161.5]
    line [158, 162]`)
  assert.deepEqual(chart.range, [155, 170])
  assert.equal(chart.series.length, 2)
  assert.deepEqual(parseCoachXYChart('xychart-beta\nx-axis [A]\ny-axis "lb" 155 --> 170\nline [160]').range, [155, 170])
})
test('rejects malformed or mismatched data', () => {
  assert.equal(parseCoachXYChart('xychart-beta\nx-axis [A, B]\nbar [1]'), null)
  assert.equal(parseCoachXYChart('lineChart\nx-axis [A]\nline [oops]'), null)
})
