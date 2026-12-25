/** Runs bounded batches of reads in parallel, preserving result order and write barriers. */
export async function runToolBatch<T, R>(
  calls: T[],
  isRead: (call: T) => boolean,
  run: (call: T) => Promise<R>
): Promise<R[]> {
  const results: R[] = []
  for (let i = 0; i < calls.length;) {
    if (!isRead(calls[i])) {
      results.push(await run(calls[i++]))
      continue
    }
    const batch: T[] = []
    while (i < calls.length && batch.length < 4 && isRead(calls[i]))
      batch.push(calls[i++])
    results.push(...(await Promise.all(batch.map(run))))
  }
  return results
}
