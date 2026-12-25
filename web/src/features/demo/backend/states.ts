// Puts the demo account in each of the switcher's states (../demo-states.ts),
// and plays what other people or the clock do next. `sync` reads the state back
// from the data, so using the app itself moves the switcher too.
import { isDemoStateId, type DemoStateId } from '../demo-states'
import type { MemoryStore } from './runtime'
import { DEMO_USER_ID, LIVE_WORKOUT, WORKOUTS, type DemoAccount } from './seed'

const MINUTE = 60_000
const FRIENDS = [
  { id: 'demofriendmax', name: 'Max Turner', scale: -10 },
  { id: 'demofriendsam', name: 'Sam Rivera', scale: -40 },
  { id: 'demofriendpriya', name: 'Priya Shah', scale: -70 },
]
const [MAX, SAM, PRIYA] = FRIENDS
const SHARED: DemoStateId[] = ['shared', 'joined', 'group', 'partner-done']

const localDay = (offset: number) => {
  const day = new Date()
  day.setDate(day.getDate() + offset)
  return `${day.getFullYear()}-${String(day.getMonth() + 1).padStart(2, '0')}-${String(day.getDate()).padStart(2, '0')}`
}

export class DemoMachine {
  current: DemoStateId
  private sessionId: string | null

  constructor(private readonly store: MemoryStore, private readonly account: DemoAccount, state: string) {
    this.sessionId = account.liveSessionId
    this.current = isDemoStateId(state) ? state : 'active'
    for (const friend of FRIENDS) this.addFriend(friend)
    this.enter(this.current)
    this.sync()
  }

  // ---- Entering a state ----

  private enter(state: DemoStateId) {
    if (state === 'new') { this.clearHistory(); return }
    if (state !== 'no-plans') this.makePlans()
    if (state === 'rest' || state === 'plans' || state === 'no-plans') this.removeSession(this.sessionId)
    if (state === 'finished') this.finish(this.sessionId)
    if (state === 'empty') {
      this.removeSession(this.sessionId)
      this.sessionId = this.account.addSession(Date.now() - 20_000, '', [], 1)
    }
    if (state === 'break') this.send('rest-timer')
    if (state === 'overtime') this.send('timer-out')
    if (state === 'joined') this.link([MAX], MAX.id)
    else if (SHARED.includes(state)) this.link(state === 'group' ? FRIENDS : [MAX])
    if (state === 'partner-done') this.send('max-finishes')
  }

  send(event: string) {
    const session = this.liveSession()
    switch (event) {
      case 'rest-timer': return this.setTimer(Date.now())
      case 'timer-out': return this.setTimer(Date.now() - 200_000)
      case 'timer-reset': return this.setTimer(undefined)
      case 'max-joins': return this.link([MAX])
      case 'others-join': return this.link([SAM, PRIYA])
      case 'others-leave': return this.leave([SAM, PRIYA])
      case 'all-leave': return this.leave(FRIENDS)
      case 'max-logs': return this.logSet(MAX.id)
      case 'max-finishes': return this.finish(this.activeSessionOf(MAX.id))
      case 'clear-plans': return this.rows('plannedWorkouts').forEach(plan => this.store.delete(plan._id))
      case 'make-plans': return this.makePlans()
      default: throw new Error(`The demo has no "${event}" event${session ? '' : ' without a workout'}.`)
    }
  }

  // ---- Reading the state back ----

  /** True when the data has moved to another state since the last look. */
  sync() {
    const next = this.read()
    const changed = next !== this.current
    this.current = next
    return changed
  }

  private read(): DemoStateId {
    const session = this.liveSession()
    const plans = this.rows('plannedWorkouts').some(plan => plan.archivedAt === undefined && plan.deletionToken === undefined)
    if (!session) {
      const mine = this.rows('gymSessions').filter(row => row.userId === DEMO_USER_ID)
      if (!mine.length) return 'new'
      if (this.current === 'plans' || this.current === 'no-plans') return plans ? 'plans' : 'no-plans'
      const today = new Date().toDateString()
      return mine.some(row => new Date(Number(row.endedAt)).toDateString() === today) ? 'finished' : 'rest'
    }
    const invite = this.invite()
    if (invite) {
      if (this.rows('sessionInviteMembers').some(row => row.inviteId === invite._id)) return 'group'
      const partner = this.store.get(String(invite.hostUserId === DEMO_USER_ID ? invite.friendSessionId : invite.hostSessionId))
      if (partner?.status !== 'active') return 'partner-done'
      return invite.hostUserId === DEMO_USER_ID ? 'shared' : 'joined'
    }
    if (typeof session.activeTimerStartedAt === 'number') {
      const length = Number(session.activeTimerDurationSeconds ?? 180) * 1000
      return Date.now() - session.activeTimerStartedAt > length ? 'overtime' : 'break'
    }
    if (!this.rows('sessionExercises').some(row => row.sessionId === session._id)) return 'empty'
    return this.current === 'invite' || SHARED.includes(this.current) ? 'invite' : 'active'
  }

  private rows(table: string) { return [...this.store.table(table).values()] }
  private activeSessionOf(userId: string) {
    return this.rows('gymSessions').find(row => row.userId === userId && row.status === 'active')?._id ?? null
  }
  private liveSession() {
    const id = this.activeSessionOf(DEMO_USER_ID)
    return id ? this.store.get(id) : null
  }
  private invite() { return this.rows('sessionInvites')[0] ?? null }

  // ---- Changing the data ----

  private addFriend({ id, name }: { id: string; name: string }) {
    const createdAt = Date.now()
    this.store.insert('users', { name }, id)
    this.store.insert('userFriends', { userId: DEMO_USER_ID, friendUserId: id, createdAt })
    this.store.insert('userFriends', { userId: id, friendUserId: DEMO_USER_ID, createdAt })
  }

  private removeSession(sessionId: string | null) {
    if (!sessionId) return
    for (const table of ['exerciseSets', 'sessionExercises']) {
      for (const row of this.rows(table)) if (row.sessionId === sessionId) this.store.delete(row._id)
    }
    this.store.delete(sessionId)
  }

  private clearHistory() {
    for (const session of this.rows('gymSessions')) this.removeSession(session._id)
    for (const table of ['userWeightEntries', 'plannedWorkouts', 'userFriends']) {
      for (const row of this.rows(table)) this.store.delete(row._id)
    }
  }

  private finish(sessionId: string | null) {
    const session = sessionId ? this.store.get(sessionId) : null
    if (!session) return
    const endedAt = Date.now()
    const sets = this.rows('exerciseSets').filter(row => row.sessionId === sessionId).map(row => row.metrics as { reps?: number; weightLb?: number })
    this.store.patch(session._id, {
      status: 'completed', endedAt, updatedAt: endedAt, totalSets: sets.length,
      totalVolumeLb: sets.reduce((sum, set) => sum + (set.reps ?? 0) * (set.weightLb ?? 0), 0),
      totalDurationMinutes: Math.round((endedAt - Number(session.startedAt)) / MINUTE),
    })
  }

  private setTimer(startedAt: number | undefined) {
    const session = this.liveSession()
    if (session) this.store.patch(session._id, { activeTimerStartedAt: startedAt, activeTimerDurationSeconds: startedAt ? 180 : undefined })
  }

  /** Friends start (or bring) their own workout and share it with the demo account's. */
  private link(friends: typeof FRIENDS, hostUserId = DEMO_USER_ID) {
    const session = this.liveSession()
    if (!session) return
    for (const { id, scale } of friends) {
      if (this.activeSessionOf(id)) continue
      const exercises = LIVE_WORKOUT.slice(0, 2).map(({ names, sets }) => ({
        names, sets: sets.slice(0, 2).map(([reps, weight]): [number, number] => [reps, Math.max(20, weight + scale)]),
      }))
      // Max also does something the demo account has not added.
      if (id === MAX.id) exercises.push({ names: ['Triceps Pushdown', 'Tricep Pushdown', 'Cable Triceps Pushdown'], sets: [[12, 45]] })
      const sessionId = this.account.addSession(Date.now() - 30 * MINUTE, 'Push day', exercises, 1, undefined, id)
      const invite = this.invite()
      if (invite) this.store.insert('sessionInviteMembers', { inviteId: invite._id, userId: id, sessionId, joinedAt: Date.now() })
      else {
        const hosting = hostUserId === DEMO_USER_ID
        this.store.insert('sessionInvites', {
          hostUserId, hostSessionId: hosting ? session._id : sessionId,
          friendUserId: hosting ? id : DEMO_USER_ID, friendSessionId: hosting ? sessionId : session._id,
          status: 'accepted', createdAt: Date.now(),
        })
      }
    }
  }

  private leave(friends: typeof FRIENDS) {
    for (const { id } of friends) {
      for (const row of this.rows('sessionInviteMembers')) if (row.userId === id) this.store.delete(row._id)
      for (const row of this.rows('gymSessions')) if (row.userId === id) this.removeSession(row._id)
    }
    const invite = this.invite()
    if (invite && friends.some(({ id }) => id === invite.friendUserId || id === invite.hostUserId)) this.store.delete(invite._id)
  }

  private logSet(userId: string) {
    const sessionId = this.activeSessionOf(userId)
    const exercise = this.rows('sessionExercises').find(row => row.sessionId === sessionId)
    if (!sessionId || !exercise) return
    const sets = this.rows('exerciseSets').filter(row => row.sessionExerciseId === exercise._id)
    const last = sets[sets.length - 1]?.metrics as { reps: number; weightLb: number } | undefined
    const now = Date.now()
    this.store.insert('exerciseSets', {
      sessionId, sessionExerciseId: exercise._id, order: sets.length, createdAt: now, updatedAt: now,
      metrics: { kind: 'strength', reps: Math.max(1, (last?.reps ?? 6) - 1), weightLb: (last?.weightLb ?? 125) + 10 },
    })
  }

  private makePlans() {
    const titles = ['40-minute pull', 'Leg strength', 'Push, lighter']
    const order = [1, 2, 0]
    order.forEach((index, position) => {
      this.store.insert('plannedWorkouts', {
        userId: DEMO_USER_ID, title: titles[position], plannedBy: 'SGym Coach', userQuestion: 'Plan my week',
        scheduledFor: localDay(position * 2),
        comments: 'Rest about 90 seconds between sets, and leave two good reps in reserve.',
        createdAt: Date.now() - position * MINUTE,
        exercises: WORKOUTS[index].exercises.slice(0, 4).flatMap(({ names, sets }) => {
          const exercise = this.account.find(names)
          return exercise ? [{ exerciseId: exercise.id, exerciseName: exercise.name, sets: sets.map(([reps, weightLb]) => ({ reps, weightLb, role: 'working' })) }] : []
        }),
      })
    })
  }
}
