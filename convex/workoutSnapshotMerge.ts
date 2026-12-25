/** Three-way merge for snapshot clients sharing their owned workout with another device. */
export type SnapshotSet = {
  clientSetId: string;
  setId?: string;
  metrics: Record<string, unknown>;
  notes?: string;
};
export type SnapshotExercise = { exerciseId: string; sessionExerciseId?: string; sets: SnapshotSet[] };

function findSet(rows: SnapshotSet[], set: SnapshotSet) {
  return rows.find(row => (set.setId && row.setId === set.setId) || row.clientSetId === set.clientSetId);
}
function sameSet(a: SnapshotSet, b: SnapshotSet) {
  const fields = new Set([...Object.keys(a.metrics), ...Object.keys(b.metrics)]);
  return a.notes === b.notes && [...fields].every(key => a.metrics[key] === b.metrics[key]);
}
function sameExercise(a: SnapshotExercise, b: SnapshotExercise) {
  return a.sets.length === b.sets.length && a.sets.every(set => {
    const original = findSet(b.sets, set);
    return original !== undefined && sameSet(set, original);
  });
}

/** Only fields changed since base replace current server fields. Remote deletions win. */
export function mergeWorkoutSnapshot(
  desired: SnapshotExercise[], base: SnapshotExercise[], current: SnapshotExercise[],
): SnapshotExercise[] {
  const byBase = new Map(base.map(row => [row.exerciseId, row]));
  const byDesired = new Map(desired.map(row => [row.exerciseId, row]));
  const byCurrent = new Map(current.map(row => [row.exerciseId, row]));
  const result: SnapshotExercise[] = [];
  for (const id of new Set([...byDesired.keys(), ...byCurrent.keys()])) {
    const local = byDesired.get(id), original = byBase.get(id), remote = byCurrent.get(id);
    if (!local) {
      if (!original && remote) result.push(remote);
      continue;
    }
    if (!remote) {
      if (!original || !sameExercise(local, original)) result.push(local);
      continue;
    }
    const sets: SnapshotSet[] = [];
    for (const set of local.sets) {
      const prior = findSet(original?.sets ?? [], set);
      const live = findSet(remote.sets, set);
      if (!live) {
        if (!prior) sets.push(set);
        continue;
      }
      // Preserve an explicit mismatched reference so the handler's ownership checks reject it.
      if (set.setId && set.setId !== live.setId) { sets.push(set); continue; }
      const metrics = { ...live.metrics };
      for (const key of new Set([...Object.keys(set.metrics), ...Object.keys(prior?.metrics ?? {})])) {
        if (!prior || set.metrics[key] !== prior.metrics[key]) {
          if (set.metrics[key] === undefined) delete metrics[key];
          else metrics[key] = set.metrics[key];
        }
      }
      const notes = prior && set.notes === prior.notes ? live.notes : set.notes;
      sets.push({ ...set, setId: live.setId, metrics, ...(notes === undefined ? { notes: undefined } : { notes }) });
    }
    // Rows absent from the baseline arrived from the partner and aren't deletions.
    for (const live of remote.sets) {
      if (!findSet(local.sets, live) && !findSet(original?.sets ?? [], live)) sets.push(live);
    }
    result.push({ ...local, sessionExerciseId: local.sessionExerciseId ?? remote.sessionExerciseId, sets });
  }
  return result;
}
