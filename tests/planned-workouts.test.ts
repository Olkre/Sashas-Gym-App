import { convexTest } from 'convex-test'
import { expect, test } from 'vitest'
import { api } from '../convex/_generated/api'
import schema from '../convex/schema'
import { revisePlanExercises } from '../convex/planRevision'

const modules = import.meta.glob('../convex/**/*.ts')

async function fixture() {
  const t = convexTest(schema, modules)
  const ids = await t.run(async ctx => {
    const owner = await ctx.db.insert('users', { name: 'Owner' })
    const other = await ctx.db.insert('users', { name: 'Other' })
    const exercise = (name: string, isArchived = false) =>
      ctx.db.insert('exercises', { name, exerciseType: 'barbell', isArchived, createdAt: 1, updatedAt: 1 })
    const bench = await exercise('Bench Press (Barbell)')
    const row = await exercise('Row (Barbell)')
    await exercise('Row (Cable)')
    const archived = await exercise('Press (Smith)', true)
    await exercise('Press (Smith)')
    const chest = await ctx.db.insert('muscleGroups', { name: 'Chest', createdAt: 1 })
    const delts = await ctx.db.insert('muscleGroups', { name: 'Delts', createdAt: 1 })
    const triceps = await ctx.db.insert('muscleGroups', { name: 'Triceps', createdAt: 1 })
    for (const [muscleGroupId, activationPercent] of [[chest, 40], [chest, 75], [delts, 49], [triceps, undefined]] as const) {
      await ctx.db.insert('exerciseMuscleActivations', { exerciseId: bench, muscleGroupId, activationPercent, createdAt: 1 })
    }
    const plan = await ctx.db.insert('plannedWorkouts', {
      userId: owner, title: 'Legacy workout', createdAt: 1,
      exercises: [
        { exerciseName: 'bench press', sets: [{ reps: 8, weightLb: 135 }, { reps: 8, weightLb: 135 }] },
        { exerciseName: 'Row', sets: [{ reps: 10 }] },
        { exerciseName: 'Run', sets: [{ durationMinutes: 12.5, distanceMiles: 1.1 }] },
      ],
    })
    return { owner, other, bench, row, archived, chest, triceps, plan }
  })
  return {
    t, ...ids,
    caller: t.withIdentity({ subject: ids.owner + '|login' }),
    stranger: t.withIdentity({ subject: ids.other + '|login' }),
  }
}

test('describes a legacy workout privately and uses the same direct activation cutoff', async () => {
  const { t, caller, stranger, bench, chest, triceps, plan } = await fixture()
  const args = { plannedWorkoutId: plan }
  await expect(t.query(api.plannedWorkouts.getForLink, args)).resolves.toBeNull()
  await expect(stranger.query(api.plannedWorkouts.getForLink, args)).resolves.toBeNull()
  await expect(caller.query(api.plannedWorkouts.getForLink, args)).resolves.toMatchObject({ title: 'Legacy workout' })
  const detail = await caller.query(api.plannedWorkouts.getForLink, args)
  expect(detail).toMatchObject({
    tracks: [{ id: bench, name: 'Bench Press (Barbell)' }, null, null],
    prescribedSets: 3, workingSets: 0, timedTargets: 1, warmupSets: 0, directSetThresholdPercent: 50,
    coverage: [{ muscleId: chest, name: 'Chest', directSets: 2 }, { muscleId: triceps, name: 'Triceps', directSets: 2 }],
  })
  const listed = await caller.query(api.plannedWorkouts.listMine, { paginationOpts: { numItems: 10, cursor: null } })
  expect(listed.page[0]).toMatchObject({ id: plan, targetCount: 4 })
})

test('only the owner can delete or restore a plan, and older undo tokens cannot restore a newer deletion', async () => {
  const { t, owner, caller, stranger, plan } = await fixture()
  const detailArgs = { plannedWorkoutId: plan }
  const deletion = { ...detailArgs, deletionToken: '10000000-0000-4000-8000-000000000001' }
  const nextDeletion = { ...detailArgs, deletionToken: '10000000-0000-4000-8000-000000000002' }
  const dateArgs = { today: '2026-11-24' }
  const pageArgs = { paginationOpts: { numItems: 1, cursor: null } }
  const fallback = await t.run(ctx => ctx.db.insert('plannedWorkouts', {
    userId: owner, title: 'Next workout', createdInLibrary: true, createdAt: 0,
    exercises: [{ exerciseName: 'Row', sets: [{ reps: 10 }] }],
  }))
  const sessionId = await t.run(ctx => ctx.db.insert('gymSessions', {
    userId: owner, status: 'completed', startedAt: 1, endedAt: 2, createdAt: 1, updatedAt: 2,
    title: 'Completed workout from plan',
  }))
  const historyArgs = { sessionId }
  const history = await caller.query(api.sessions.getMineByIdWithSets, historyArgs)
  expect(history).toMatchObject({ _id: sessionId, status: 'completed' })
  const original = await caller.query(api.plannedWorkouts.getForLink, detailArgs)
  await expect(t.mutation(api.plannedWorkouts.deleteMine, deletion)).rejects.toThrow(/Sign in/)
  await expect(stranger.mutation(api.plannedWorkouts.deleteMine, deletion)).rejects.toThrow(/Plan not found/)
  await expect(caller.query(api.plannedWorkouts.suggestedForSession, dateArgs)).resolves.toMatchObject({ id: plan })

  await caller.mutation(api.plannedWorkouts.deleteMine, deletion)
  await expect(caller.mutation(api.plannedWorkouts.deleteMine, deletion)).resolves.toBeNull()
  await expect(caller.query(api.plannedWorkouts.getForLink, detailArgs)).resolves.toBeNull()
  await expect(caller.query(api.plannedWorkouts.latestForChat, {})).resolves.toBeNull()
  await expect(caller.query(api.plannedWorkouts.upcomingForHome, dateArgs)).resolves.toMatchObject([{ id: fallback }])
  await expect(caller.query(api.plannedWorkouts.suggestedForSession, dateArgs)).resolves.toMatchObject({ id: fallback })
  await expect(caller.query(api.plannedWorkouts.listMine, pageArgs)).resolves.toMatchObject({ page: [{ id: fallback }] })
  await expect(caller.query(api.sessions.getMineByIdWithSets, historyArgs)).resolves.toEqual(history)
  await expect(caller.mutation(api.plannedWorkouts.updateMine, { ...detailArgs, exercises: [] })).rejects.toThrow(/Plan not found/)
  await expect(t.mutation(api.plannedWorkouts.restoreMine, deletion)).rejects.toThrow(/Sign in/)
  await expect(stranger.mutation(api.plannedWorkouts.restoreMine, deletion)).rejects.toThrow(/Plan not found/)

  await caller.mutation(api.plannedWorkouts.restoreMine, deletion)
  await expect(caller.query(api.plannedWorkouts.getForLink, detailArgs)).resolves.toEqual(original)
  await expect(caller.query(api.plannedWorkouts.upcomingForHome, dateArgs)).resolves.toMatchObject([{ id: plan }, { id: fallback }])
  await expect(caller.query(api.plannedWorkouts.suggestedForSession, dateArgs)).resolves.toMatchObject({ id: plan })
  await caller.mutation(api.plannedWorkouts.deleteMine, nextDeletion)
  await expect(caller.mutation(api.plannedWorkouts.restoreMine, deletion)).rejects.toThrow(/no longer be undone/)
  await expect(caller.query(api.plannedWorkouts.getForLink, detailArgs)).resolves.toBeNull()
})

test('archiving only dismisses suggestions and deleting then restoring retains that archive state', async () => {
  const { caller, plan } = await fixture()
  const deletion = { plannedWorkoutId: plan, deletionToken: '10000000-0000-4000-8000-000000000001' }
  const pageArgs = { paginationOpts: { numItems: 1, cursor: null } }
  await caller.mutation(api.plannedWorkouts.archiveMine, { plannedWorkoutId: plan })
  await expect(caller.query(api.plannedWorkouts.listMine, pageArgs)).resolves.toMatchObject({ page: [{ id: plan }] })
  await caller.mutation(api.plannedWorkouts.deleteMine, deletion)
  await expect(caller.query(api.plannedWorkouts.listMine, pageArgs)).resolves.toMatchObject({ page: [] })
  await caller.mutation(api.plannedWorkouts.restoreMine, deletion)
  await expect(caller.query(api.plannedWorkouts.listMine, pageArgs)).resolves.toMatchObject({ page: [{ id: plan }] })
  await expect(caller.query(api.plannedWorkouts.upcomingForHome, {})).resolves.toEqual([])
  await expect(caller.query(api.plannedWorkouts.suggestedForSession, {})).resolves.toBeNull()
})

test('edits and reorders saved targets, preserving identity across catalog renames and legacy edits', async () => {
  const { t, caller, stranger, bench, row, plan } = await fixture()
  const plannedWorkoutId = plan
  const original = (await caller.query(api.plannedWorkouts.getForLink, { plannedWorkoutId }))!
  const [firstExercise, secondExercise] = original.exercises
  const [first, second] = firstExercise.sets
  const args = {
    plannedWorkoutId, expectedVersion: 0, title: 'Strength day', comments: 'Leave two reps in reserve.',
    exercises: [
      { ...secondExercise, exerciseId: row },
      { ...firstExercise, sets: [{ ...second, role: 'warmup' as const }, { ...first, repsMax: 10, role: 'working' as const }] },
    ],
  }
  await expect(stranger.mutation(api.plannedWorkouts.saveFromLibrary, args)).rejects.toThrow(/Plan not found/)
  await expect(t.mutation(api.plannedWorkouts.saveFromLibrary, args)).rejects.toThrow(/Sign in/)
  await expect(caller.mutation(api.plannedWorkouts.saveFromLibrary, args)).resolves.toBe(plan)
  await expect(caller.mutation(api.plannedWorkouts.saveFromLibrary, args)).rejects.toThrow(/workout changed/)
  await t.run(ctx => ctx.db.patch(bench, { name: 'Flat Bench Press' }))
  const edited = (await caller.query(api.plannedWorkouts.getForLink, { plannedWorkoutId }))!
  expect(edited.editVersion).toBe(1)
  expect(edited.tracks[1]).toMatchObject({ id: bench, name: 'Flat Bench Press' })
  expect(edited.exercises.map(exercise => exercise.planExerciseId)).toEqual([secondExercise.planExerciseId, firstExercise.planExerciseId])
  expect(edited.exercises[1].sets.map(set => set.targetId)).toEqual([second.targetId, first.targetId])
  expect(edited.coverage.map(muscle => muscle.directSets)).toEqual([1, 1])
  await caller.mutation(api.plannedWorkouts.updateMine, {
    plannedWorkoutId,
    exercises: [{ exerciseName: 'Bench Press (Barbell)', sets: [{ reps: 8, weightLb: 135 }, { reps: 8, weightLb: 135 }] }],
  })
  const opened = (await caller.query(api.plannedWorkouts.getForLink, { plannedWorkoutId }))!
  expect(opened.exercises[0]).toMatchObject({ exerciseId: bench, planExerciseId: firstExercise.planExerciseId,
    sets: [{ targetId: second.targetId, role: 'warmup' }, { targetId: first.targetId, repsMax: 10, role: 'working' }] })
  expect(opened.editVersion).toBe(2)
})

test('accepts new standalone workouts and flags stale IDs even if an identical name exists', async () => {
  const { caller, archived, plan } = await fixture()
  const fields = { title: 'Saved workout', comments: '', exercises: [
    { exerciseName: 'Press (Smith)', exerciseId: archived, sets: [{ reps: 6, repsMax: 8, weightLb: 135 }] },
  ] }
  const plannedWorkoutId = await caller.mutation(api.plannedWorkouts.saveFromLibrary, fields)
  await expect(caller.query(api.plannedWorkouts.latestForChat, {})).resolves.toMatchObject({ id: plan })
  const opened = (await caller.query(api.plannedWorkouts.getForLink, { plannedWorkoutId }))!
  expect(opened.tracks).toEqual([null])
  expect(opened.exercises[0].sets[0].targetId).toBeTruthy()
  await expect(caller.mutation(api.plannedWorkouts.saveFromLibrary, {
    ...fields, exercises: [{ ...fields.exercises[0], sets: [{ reps: 6, repsMax: 5 }] }],
  })).rejects.toThrow(/top of the rep range/)
  await expect(caller.mutation(api.plannedWorkouts.saveFromLibrary, {
    ...fields, exercises: [{ ...fields.exercises[0], sets: [{ reps: 6, targetId: 'duplicate' }, { reps: 8, targetId: 'duplicate' }] }],
  })).rejects.toThrow(/duplicate target/)
})

test('Coach revisions retain IDs for unchanged targets and clear catalog and target IDs on a swap', async () => {
  const { bench } = await fixture()
  const before = [{ exerciseName: 'Bench Press', exerciseId: bench, planExerciseId: 'bench', sets: [{ reps: 6, repsMax: 8, weightLb: 135, targetId: 'target' }] }]
  expect(revisePlanExercises(before, [{ exerciseName: 'Bench Press', notes: 'Slow descent' }])[0]).toMatchObject({
    exerciseId: bench, planExerciseId: 'bench', sets: [{ targetId: 'target', repsMax: 8 }],
  })
  expect(revisePlanExercises(before, [{ exerciseName: 'Bench Press', replaceWith: 'Incline Press' }])[0]).toEqual({
    exerciseName: 'Incline Press', planExerciseId: 'bench', sets: [{ reps: 6, repsMax: 8 }],
  })
})
