// Web side of docs/coach-card-contract.md. iOS covers the same cases in
// ios/FastGymTests/SharedCoachHistoryTests.swift.
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import ts from '../../node_modules/typescript/lib/typescript.js'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
async function load(path) {
  const code = ts.transpileModule(await readFile(path, 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2023, module: ts.ModuleKind.ESNext } }).outputText
  return import(`data:text/javascript;base64,${Buffer.from(code).toString('base64')}`)
}
const { parseBlock, CARD_TITLE_DEFAULTS } = await load(resolve(root, 'web/src/features/coach/card-contract.ts'))
const { combinedAttachmentText, requestContent, splitAttachmentText, ATTACHMENT_MESSAGE_LIMIT } = await load(resolve(root, 'web/chat/src/lib/attachments.ts'))

// Missing or blank titles fall back to the same names as iOS.
assert.deepEqual(CARD_TITLE_DEFAULTS, {
  'session-overview': 'Workout', 'workout-plan': 'Workout plan', 'exercise-list': 'Exercises', 'progress-chart': 'Progress',
  'muscle-usage': 'Muscle usage', 'weekly-targets': 'Weekly targets', 'body-map': 'Muscle map',
})
assert.equal(parseBlock('exercise-list', '{"items":[{"name":"Squat"}]}')?.props.title, 'Exercises')
assert.equal(parseBlock('weekly-targets', '{"title":"  ","items":[]}')?.props.title, 'Weekly targets')
assert.equal(parseBlock('workout-plan', '{"exercises":[{"exerciseName":"Squat","sets":[{"reps":5}]}]}')?.props.title, 'Workout plan')
const chart = parseBlock('progress-chart', '{"points":[{"label":"Nov 1","value":100}]}')
assert.equal(chart?.props.title, 'Progress')
assert.equal(chart?.props.metric, 'Progress', 'A chart without a metric uses its title')
assert.equal(parseBlock('session', '{"exercises":[]}')?.type, 'session-overview', 'Session aliases map to one type')
assert.equal(parseBlock('setting', '{"setting":"weightUnit","value":"kg"}')?.type, 'app-setting', 'Setting alias matches iOS')
// Missing data still rejects the card on both platforms.
assert.equal(parseBlock('body-map', '{"title":"Legs"}'), null)
assert.equal(parseBlock('exercise-list', '{"title":"Next"}'), null)
assert.equal(parseBlock('training-load', '{"title":"Load"}'), null, 'Unknown types are not cards')

// Attachments: joined for Coach, split back into names for the bubble.
const files = [{ name: 'lifts.csv', text: 'date,lift\n1,bench\n' }, { name: 'notes.txt', text: '   ' }]
const combined = combinedAttachmentText(files, 'Check this')
assert.equal(combined.text, '--- lifts.csv ---\ndate,lift\n1,bench', 'Blank files are skipped')
assert.equal(combined.truncated, false)
const sent = requestContent('Check this', combined.text)
assert.deepEqual(splitAttachmentText(sent), { content: 'Check this', attachmentNames: ['lifts.csv'], attachedText: combined.text })
assert.deepEqual(splitAttachmentText('--- not an attachment ---'), { content: '--- not an attachment ---' })
assert.deepEqual(splitAttachmentText('Plan my leg day'), { content: 'Plan my leg day' })
// iOS labels screenshot text; the bubble shows the screenshot name.
assert.deepEqual(splitAttachmentText('Hi\n\n--- Screenshot 1 (text read from the screenshot) ---\nSquat 5x5').attachmentNames, ['Screenshot 1'])
// Long files are cut to fit one message.
const long = combinedAttachmentText([{ name: 'big.csv', text: 'x'.repeat(40_000) }], 'Hi')
assert.equal(long.truncated, true)
assert.ok(requestContent('Hi', long.text).length <= ATTACHMENT_MESSAGE_LIMIT)

console.log('Coach card contract regression passed')
