import { expect, test } from 'vitest'
import { convexTest } from 'convex-test'
import schema from '../../convex/schema'
import { api } from '../../convex/_generated/api'
const modules = import.meta.glob('../../convex/**/*.ts')

async function fixture() {
  const t = convexTest(schema, modules)
  const ids = await t.run(async ctx => {
    const owner = await ctx.db.insert('users', { name: 'Owner' })
    const other = await ctx.db.insert('users', { name: 'Other' })
    const session = await ctx.db.insert('gymSessions', { userId: owner, status: 'active', startedAt: 1000, createdAt: 1000, updatedAt: 1000, totalSets: 3 })
    const exercise = await ctx.db.insert('exercises', { name: 'Bench', exerciseType: 'barbell', isArchived: false, createdAt: 1000, updatedAt: 1000 })
    const row = await ctx.db.insert('sessionExercises', { sessionId: session, exerciseId: exercise, order: 1, createdAt: 1000, updatedAt: 1000 })
    const sets = []
    for (const [index, weight] of [135, 225, 315].entries()) {
      sets.push(await ctx.db.insert('exerciseSets', { sessionId: session, sessionExerciseId: row, order: index + 1,
        metrics: { kind: 'strength', reps: 5 - index, weightLb: weight }, notes: `set ${index}`, createdAt: 1000, updatedAt: 1000 }))
    }
    return { owner, other, session, row, sets }
  })
  return { t, ...ids, caller: t.withIdentity({ subject: `${ids.owner}|login` }), stranger: t.withIdentity({ subject: `${ids.other}|login` }) }
}

test('reorders identities and preserves every set’s metrics and notes across retries', async () => {
  const { t, caller, row, session, sets } = await fixture()
  const before = await t.run(ctx => Promise.all(sets.map(id => ctx.db.get(id))))
  const desired = [sets[2], sets[0], sets[1]]
  const args = { sessionExerciseId: row, sets: desired.map(setId => ({ setId })) }
  await caller.mutation(api.sessions.reorderSets, args)
  await caller.mutation(api.sessions.reorderSets, args)
  const after = await t.run(ctx => ctx.db.query('exerciseSets').withIndex('by_session_exercise_order', q => q.eq('sessionExerciseId', row)).collect())
  expect(after.map(set => set._id)).toEqual(desired)
  for (const set of after) {
    expect(set.metrics).toEqual(before.find(original => original?._id === set._id)?.metrics)
    expect(set.notes).toEqual(before.find(original => original?._id === set._id)?.notes)
  }
  expect((await t.run(ctx => ctx.db.get(session)))?.totalSets).toBe(3)
})

test('rejects unauthenticated callers, other owners, duplicates, and sets from another exercise', async () => {
  const { t, caller, stranger, row, sets, session } = await fixture()
  const args = { sessionExerciseId: row, sets: sets.map(setId => ({ setId })) }
  await expect(t.mutation(api.sessions.reorderSets, args)).rejects.toThrow(/Unauthorized/)
  await expect(stranger.mutation(api.sessions.reorderSets, args)).rejects.toThrow(/Session not found/)
  await expect(caller.mutation(api.sessions.reorderSets, { ...args, sets: [{ setId: sets[0] }, { setId: sets[0] }] })).rejects.toThrow(/do not match/)
  const alien = await t.run(async ctx => {
    const otherExercise = await ctx.db.insert('exercises', { name: 'Squat', exerciseType: 'barbell', isArchived: false, createdAt: 1000, updatedAt: 1000 })
    const otherRow = await ctx.db.insert('sessionExercises', { sessionId: session, exerciseId: otherExercise, order: 2, createdAt: 1000, updatedAt: 1000 })
    return ctx.db.insert('exerciseSets', { sessionId: session, sessionExerciseId: otherRow, order: 1, metrics: { kind: 'strength', reps: 5 }, createdAt: 1000, updatedAt: 1000 })
  })
  await expect(caller.mutation(api.sessions.reorderSets, { ...args, sets: [{ setId: alien }] })).rejects.toThrow(/do not match/)
})

test('keeps sets added by another device and rejects canceled workouts', async () => {
  const { t, caller, row, sets, session } = await fixture()
  await caller.mutation(api.sessions.reorderSets, { sessionExerciseId: row, sets: [{ setId: sets[1] }, { setId: sets[0] }] })
  expect((await t.run(ctx => ctx.db.query('exerciseSets').withIndex('by_session_exercise_order', q => q.eq('sessionExerciseId', row)).collect())).map(set => set._id))
    .toEqual([sets[1], sets[0], sets[2]])
  await t.run(ctx => ctx.db.patch(session, { status: 'cancelled' }))
  await expect(caller.mutation(api.sessions.reorderSets, { sessionExerciseId: row, sets: [] })).rejects.toThrow()
})
