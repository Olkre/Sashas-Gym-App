/** Anatomical adjacency for pulse propagation. */
export const MUSCLE_CONNECTIONS: Readonly<Record<number, readonly number[]>> = {
  0: [15, 4, 8, 2, 10],
  1: [2, 6, 10],
  2: [1, 4, 15],
  3: [5, 6, 7, 9],
  4: [2, 5, 6, 15],
  5: [4, 3, 8],
  6: [4, 1, 3, 9],
  7: [8, 3, 17, 14],
  8: [5, 7, 15],
  9: [6, 3],
  10: [1, 11, 13],
  11: [10, 14, 17],
  12: [14, 16, 17, 13],
  13: [10, 16, 12],
  14: [7, 11, 17, 12],
  15: [2, 4, 8, 7],
  16: [12, 13],
  17: [7, 11, 14, 12],
};

export type PulseLayer = 0 | 1 | 2;
export type SettleWaveLayer = 0 | 1 | 2 | 3 | 4;

export function getMuscleHopDistance(
  fromMuscleId: number,
  toMuscleId: number,
  maxDepth = 4,
): number | null {
  if (fromMuscleId === toMuscleId) return 0;

  const queue: Array<{ id: number; depth: number }> = [
    { id: fromMuscleId, depth: 0 },
  ];
  const visited = new Set<number>([fromMuscleId]);

  while (queue.length > 0) {
    const current = queue.shift();
    if (!current || current.depth >= maxDepth) continue;

    for (const neighborId of MUSCLE_CONNECTIONS[current.id] ?? []) {
      if (neighborId === toMuscleId) return current.depth + 1;
      if (visited.has(neighborId)) continue;

      visited.add(neighborId);
      queue.push({ id: neighborId, depth: current.depth + 1 });
    }
  }

  return null;
}

export const areMusclesConnected = (muscleA: number, muscleB: number) => {
  if (muscleA === muscleB) return false;
  return (
    MUSCLE_CONNECTIONS[muscleA]?.includes(muscleB) ||
    MUSCLE_CONNECTIONS[muscleB]?.includes(muscleA) ||
    false
  );
};

export function getPulseMuscleLayers(
  originMuscleId: number,
): Map<number, PulseLayer> {
  const layers = new Map<number, PulseLayer>([[originMuscleId, 0]]);
  const queue: Array<{ id: number; depth: number }> = [
    { id: originMuscleId, depth: 0 },
  ];
  const visited = new Set<number>([originMuscleId]);

  while (queue.length > 0) {
    const current = queue.shift();
    if (!current || current.depth >= 2) continue;

    for (const neighborId of MUSCLE_CONNECTIONS[current.id] ?? []) {
      if (visited.has(neighborId)) continue;

      visited.add(neighborId);
      const depth = (current.depth + 1) as PulseLayer;
      layers.set(neighborId, depth);
      queue.push({ id: neighborId, depth });
    }
  }

  return layers;
}

/** Radial layers for the post-drag settle shockwave (deeper than tap pulse). */
export function getSettleWaveMuscleLayers(
  originMuscleId: number,
  maxDepth = 4,
): Map<number, SettleWaveLayer> {
  const layers = new Map<number, SettleWaveLayer>([[originMuscleId, 0]]);
  const queue: Array<{ id: number; depth: number }> = [
    { id: originMuscleId, depth: 0 },
  ];
  const visited = new Set<number>([originMuscleId]);

  while (queue.length > 0) {
    const current = queue.shift();
    if (!current || current.depth >= maxDepth) continue;

    for (const neighborId of MUSCLE_CONNECTIONS[current.id] ?? []) {
      if (visited.has(neighborId)) continue;

      visited.add(neighborId);
      const depth = Math.min(current.depth + 1, maxDepth) as SettleWaveLayer;
      layers.set(neighborId, depth);
      queue.push({ id: neighborId, depth: current.depth + 1 });
    }
  }

  return layers;
}
