import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { convexTest } from 'convex-test'
import schema from '../../convex/schema'
import { api } from '../../convex/_generated/api'

const modules = import.meta.glob('../../convex/**/*.ts')
const now = Date.UTC(2026, 10, 18, 12)
const hour = 60 * 60 * 1000

beforeEach(() => { vi.useFakeTimers(); vi.setSystemTime(now) })
afterEach(() => { vi.clearAllTimers(); vi.useRealTimers() })

async function fixture(status: 'active' | 'completed' | 'cancelled' = 'active', startedAt = now - hour) {
  const t = convexTest(schema, modules)
  const ids = await t.run(async ctx => {
    const owner = await ctx.db.insert('users', { name: 'Owner' })
    const friend = await ctx.db.insert('users', { name: 'Friend' })
    await ctx.db.insert('userFriends', { userId: owner, friendUserId: friend, createdAt: now })
    const exercise = await ctx.db.insert('exercises', { name: 'Dips', exerciseType: 'calisthenics', isArchived: false, createdAt: now, updatedAt: now })
    const ownSession = await ctx.db.insert('gymSessions', { userId: owner, status: 'active', startedAt: now, createdAt: now, updatedAt: now })
    const friendSession = await ctx.db.insert('gymSessions', { userId: friend, status, startedAt, createdAt: now, updatedAt: now })
    await ctx.db.insert('sessionExercises', { sessionId: friendSession, exerciseId: exercise, order: 1, createdAt: now, updatedAt: now })
    await ctx.db.insert('exercisePopularityCache', { key: 'global-30d', ranking: [{ exerciseId: exercise, uniqueUsers: 42 }], updatedAt: now })
    return { owner, friend, exercise, ownSession, friendSession }
  })
  return { t, ...ids, caller: t.withIdentity({ subject: `${ids.owner}|login` }) }
}

test('both active workouts permit a live suggestion; completion removes it', async () => {
  const { t, caller, ownSession, friendSession, exercise } = await fixture()
  const first = await caller.query(api.sessionCoach.nextExercise, { sessionId: ownSession })
  expect(first.items.map(item => [item.exerciseId, item.source, item.personName])).toEqual([[exercise, 'others', 'Friend']])
  expect(first.items[0].isLive).toBe(true)
  await t.run(ctx => ctx.db.patch(friendSession, { status: 'completed', endedAt: now }))
  expect((await caller.query(api.sessionCoach.nextExercise, { sessionId: ownSession })).items).toEqual([])
})

test('Home gets neither friend suggestions nor popularity filler', async () => {
  const { caller } = await fixture()
  expect((await caller.query(api.sessionCoach.nextExercise, {})).items).toEqual([])
})

test('a completed personal workout or someone else’s ID cannot enable social suggestions', async () => {
  const { t, caller, ownSession, friendSession } = await fixture()
  expect((await caller.query(api.sessionCoach.nextExercise, { sessionId: friendSession })).items).toEqual([])
  await t.run(ctx => ctx.db.patch(ownSession, { status: 'completed', endedAt: now }))
  expect((await caller.query(api.sessionCoach.nextExercise, { sessionId: ownSession })).items).toEqual([])
})

test.each(['completed', 'cancelled'] as const)('a friend’s %s workout does not qualify', async status => {
  const { caller, ownSession } = await fixture(status)
  expect((await caller.query(api.sessionCoach.nextExercise, { sessionId: ownSession })).items).toEqual([])
})

test.each([now - 13 * hour, now + hour])('stale or future-dated active workouts do not qualify (%s)', async startedAt => {
  const { caller, ownSession } = await fixture('active', startedAt)
  expect((await caller.query(api.sessionCoach.nextExercise, { sessionId: ownSession })).items).toEqual([])
})

test.each(['private', 'blocked', 'blockedBy'] as const)('live training respects %s visibility', async boundary => {
  const { t, caller, ownSession, owner, friend } = await fixture()
  await t.run(async ctx => {
    if (boundary === 'private') {
      await ctx.db.insert('profiles', { userId: friend, role: 'user', isPrivate: true,
        canManageUsers: false, canViewAnalytics: false, canManageContent: false, createdAt: now, updatedAt: now })
    } else {
      await ctx.db.insert('userBlocks', { userId: boundary === 'blocked' ? owner : friend,
        blockedUserId: boundary === 'blocked' ? friend : owner, createdAt: now })
    }
  })
  expect((await caller.query(api.sessionCoach.nextExercise, { sessionId: ownSession })).items).toEqual([])
})
