import { convexTest } from 'convex-test'
import { makeFunctionReference } from 'convex/server'
import { expect, test } from 'vitest'
import schema from '../convex/schema'
import { canonicalMuscleIds } from '../convex/bodymapModel'
import { bodymapSvgPaths } from '../convex/bodymapPaths'

const modules = import.meta.glob('../convex/**/*.ts')
const addNeck = makeFunctionReference<'mutation'>('neckMuscleMigration:addNeck')

test('adds one Neck muscle to Back without changing existing catalog records', async () => {
  const t = convexTest(schema, modules)
  const { back, traps } = await t.run(async ctx => {
    const back = await ctx.db.insert('muscleGroupCategories', { name: 'Back', order: 1, goalSetsPerWeek: 8, createdAt: 1 })
    const traps = await ctx.db.insert('muscleGroups', { name: 'Traps', categoryId: back, createdAt: 1 })
    return { back, traps }
  })
  const neck = await t.mutation(addNeck, {})
  expect(await t.mutation(addNeck, {})).toBe(neck)
  const muscles = await t.run(ctx => ctx.db.query('muscleGroups').collect())
  expect(muscles).toHaveLength(2)
  expect(muscles.find(m => m._id === neck)).toMatchObject({ name: 'Neck', categoryId: back })
  expect(muscles.find(m => m._id === traps)).toMatchObject({ name: 'Traps', categoryId: back, createdAt: 1 })
})

test('neck resolves to its own front and back regions for each anatomy', () => {
  expect(canonicalMuscleIds('Neck')).toEqual(['neck'])
  expect(bodymapSvgPaths.male.paths['18']).toHaveLength(2)
  expect(bodymapSvgPaths.female.paths['18']).toHaveLength(2)
})
