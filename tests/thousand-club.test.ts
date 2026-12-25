import { convexTest } from 'convex-test'
import { expect, test, vi } from 'vitest'
import { api, internal } from '../convex/_generated/api'
import schema from '../convex/schema'

const modules = import.meta.glob('../convex/**/*.ts')
const dates = { createdAt: 1, updatedAt: 1 }

test('the backfill crosses user pages and refreshes each eligible account idempotently', async () => {
  vi.useFakeTimers()
  try {
    const t = convexTest(schema, modules)
    const { first, last } = await t.run(async ({ db }) => {
      const exercises = await Promise.all(['Barbell Squat', 'Barbell Bench Press', 'Barbell Deadlift'].map(name =>
        db.insert('exercises', { name, exerciseType: 'barbell', isArchived: false, ...dates })))
      const athlete = async (name: string, lifts: number, startedAt = 1) => {
        const userId = await db.insert('users', { name })
        const sessionId = await db.insert('gymSessions', { userId, startedAt, status: 'completed', ...dates })
        for (const [order, exerciseId] of exercises.slice(0, lifts).entries()) {
          const sessionExerciseId = await db.insert('sessionExercises', { sessionId, exerciseId, order, ...dates })
          await db.insert('exerciseSets', { sessionId, sessionExerciseId, order: 0, ...dates,
            metrics: { kind: 'strength', reps: 3, weightLb: 100 * (order + 1) } })
          await db.insert('exerciseSets', { sessionId, sessionExerciseId, order: 1, ...dates,
            metrics: { kind: 'strength', reps: 2, weightLb: Number.MAX_VALUE } })
        }
        return userId
      }

      const first = await athlete('First page', 3)
      const privateAthlete = await athlete('Private', 3)
      await db.insert('profiles', {
        userId: privateAthlete, role: 'user', isPrivate: true,
        canManageUsers: false, canViewAnalytics: false, canManageContent: false, ...dates,
      })
      await athlete('Missing deadlift', 2)
      for (let index = 0; index < 25; index++) await db.insert('users', {})
      const last = await athlete('Second page', 3, Number.MAX_VALUE)
      return { first, last }
    })

    const viewer = t.withIdentity({ subject: `${first}|session` })
    const backfill = async () => {
      await t.mutation(internal.thousandClub.refreshRankings, {})
      await t.finishAllScheduledFunctions(vi.runAllTimers)
    }

    expect(await viewer.query(api.thousandClub.leaderboard, { estimated: false })).toEqual([])
    expect((await viewer.query(api.thousandClub.getMine, {})).historyPoints).toHaveLength(1)
    const lastAthlete = t.withIdentity({ subject: `${last}|session` })
    expect((await lastAthlete.query(api.thousandClub.getMine, {})).historyPoints).toEqual([])
    await backfill()
    expect(await viewer.query(api.thousandClub.leaderboard, { estimated: true })).toEqual(expect.arrayContaining([
      { userId: first, name: 'First page', totalLb: 660, isSelf: true },
      { userId: last, name: 'Second page', totalLb: 660, isSelf: false },
    ]))
    expect(await t.run(({ db }) => db.query('thousandClubRankings').collect())).toHaveLength(2)

    await t.run(async ({ db }) => {
      await db.insert('profiles', {
        userId: last, role: 'user', isPrivate: true,
        canManageUsers: false, canViewAnalytics: false, canManageContent: false, ...dates,
      })
      await db.insert('thousandClubRankings', { userId: first, recordedLb: 650, estimatedLb: 700, updatedAt: 1 })
    })
    expect(await lastAthlete.query(api.thousandClub.leaderboard, { estimated: true })).toEqual([
      { userId: first, name: 'First page', totalLb: 700, isSelf: false },
    ])
    await backfill()
    await backfill()
    expect(await t.run(async ({ db }) => (await db.query('thousandClubRankings').collect()).map(row => row.recordedLb)))
      .toEqual([600])
  } finally {
    vi.useRealTimers()
  }
})

test('leaderboard skips stale and malformed rows, deduplicates, and respects blocks both ways', async () => {
  const t = convexTest(schema, modules)
  const { viewer, other } = await t.run(async ({ db }) => {
    const rank = (userId: typeof viewer, recordedLb: number, estimatedLb: number) =>
      db.insert('thousandClubRankings', { userId, recordedLb, estimatedLb, updatedAt: 1 })
    const viewer = await db.insert('users', { name: '  Viewer  ' })
    const other = await db.insert('users', {})
    const blocked = await db.insert('users', { name: 'Blocked' })
    const blocker = await db.insert('users', { name: 'Blocker' })
    await db.insert('userBlocks', { userId: viewer, blockedUserId: blocked, createdAt: 1 })
    await db.insert('userBlocks', { userId: blocker, blockedUserId: viewer, createdAt: 1 })
    await rank(blocked, 3000, 3000)
    await rank(blocker, 2000, 2000)
    await rank(viewer, 900, 1000)
    await rank(viewer, 850, 950)
    await rank(other, 800, 1100)

    const deleted = await db.insert('users', {})
    await rank(deleted, 5000, 5000)
    await db.delete(deleted)
    const malformed = await db.insert('users', {})
    await rank(malformed, 4000, NaN)
    await rank(malformed, Infinity, Infinity)
    await rank(malformed, 0, 4000)
    await rank(malformed, 4000, 3000)
    await rank(malformed, Number.MAX_VALUE, Number.MAX_VALUE)
    return { viewer, other }
  })

  const caller = t.withIdentity({ subject: `${viewer}|session` })
  expect(await t.query(api.thousandClub.leaderboard, { estimated: false })).toEqual([])
  expect(await caller.query(api.thousandClub.leaderboard, { estimated: false })).toEqual([
    { userId: viewer, name: 'Viewer', totalLb: 900, isSelf: true },
    { userId: other, name: 'Member', totalLb: 800, isSelf: false },
  ])
  expect(await caller.query(api.thousandClub.leaderboard, { estimated: true })).toEqual([
    { userId: other, name: 'Member', totalLb: 1100, isSelf: false },
    { userId: viewer, name: 'Viewer', totalLb: 1000, isSelf: true },
  ])
})
