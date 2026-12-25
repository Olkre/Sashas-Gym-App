import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import { pathToFileURL } from 'node:url'
import { build } from 'esbuild'

const temp = await fs.mkdtemp(path.join(os.tmpdir(), 'sgym-workout-editor-'))
try {
  async function load(entry, name) {
    const outfile = path.join(temp, `${name}.mjs`)
    await build({ entryPoints: [entry], outfile, bundle: true, platform: 'node', format: 'esm', logLevel: 'silent' })
    return import(pathToFileURL(outfile))
  }
  const { displayWeight, poundsFromDisplay } = await load('web/src/features/workout/weight-unit.ts', 'weight')
  const { initialPlates, plateTotal, maxWeight, preferredBar, savePreferredBar } = await load('web/src/features/workout/plate-load.ts', 'plates')
  const { cleanMetrics, setSummary, snapshotExercises } = await load('web/src/features/sessions/workout-session.ts', 'session')
  assert.ok(Math.abs(displayWeight(100, 'kg') - 45.359237) < 1e-8)
  assert.ok(Math.abs(poundsFromDisplay(20, 'kg') * 0.45359237 - 20) < 1e-8)
  assert.equal(setSummary({ kind: 'strength', reps: 10, weightLb: 100 }, 'kg'), '10 @ 45.36 kg')
  assert.equal(setSummary({ kind: 'strength', reps: 10, weightLb: 100 }, 'lb'), '10 @ 100 lb')
  assert.equal(plateTotal(45, initialPlates(135, 'lb', 45)), 135)
  assert.equal(plateTotal(20, initialPlates(poundsFromDisplay(60, 'kg'), 'kg', 20)), 60)
  assert.ok(plateTotal(20, initialPlates(99999, 'kg', 20)) <= maxWeight('kg'))
  assert.equal(plateTotal(0, initialPlates(20, 'lb', 0)), 20, 'No-bar mode loads plate pairs')
  const storage = new Map()
  globalThis.localStorage = { getItem: key => storage.get(key) ?? null, setItem: (key, value) => storage.set(key, value) }
  savePreferredBar(20, 'kg', 'bench')
  assert.ok(Math.abs(preferredBar('lb', 'bench') - poundsFromDisplay(20, 'kg')) < 1e-8, 'Bar preference survives unit changes')
  assert.equal(preferredBar('lb', 'another-exercise', true), 15, 'Smith bars have their own default')
  const hold = { kind: 'holds', durationSeconds: 45, quality: 85, weightLb: 22.046226218 }
  assert.deepEqual(cleanMetrics(hold, 'holds'), hold, 'Weighted hold survives snapshot cleaning')
  assert.equal(setSummary(hold, 'kg'), '45s @ 85% · 10 kg')
  const saved = snapshotExercises([{ exerciseId: 'hang', key: 'hang', name: 'Hang', exerciseType: 'holds', icon: null, sets: [{ key: 'one', metrics: hold }] }], true)
  assert.deepEqual(saved[0].sets[0].metrics, hold, 'Weighted holds reach the workout snapshot')
  assert.equal(cleanMetrics({ kind: 'cardio', durationMinutes: 1.5, distanceMiles: 0.2 }, 'cardio').durationMinutes, 1.5)
  console.log('Web workout editor regression passed')
} finally { await fs.rm(temp, { recursive: true, force: true }) }
