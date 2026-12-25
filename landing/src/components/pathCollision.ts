export type PathCollider = {
  localCenterX: number;
  localCenterY: number;
  radius: number;
};

export type PathCollisionEntry = {
  pathKey: string;
};

export type PathCollisionState = {
  x: number;
  y: number;
  vx?: number;
  vy?: number;
};

type ResolvePathCollisionsOptions = {
  entries: PathCollisionEntry[];
  colliders: Map<string, PathCollider>;
  states: Map<string, PathCollisionState>;
  draggingPathKey: string | null;
  padding: number;
  iterations: number;
  draggedPushBias: number;
};

export const buildPathCollider = (
  path: SVGPathElement,
  radiusScale: number,
  minRadius: number,
): PathCollider | null => {
  const bbox = path.getBBox();
  if (!Number.isFinite(bbox.width) || !Number.isFinite(bbox.height)) {
    return null;
  }

  const width = Math.max(bbox.width, minRadius);
  const height = Math.max(bbox.height, minRadius);
  const radius =
    Math.max(width, height) * 0.5 * radiusScale + Math.min(width, height) * 0.08;

  return {
    localCenterX: bbox.x + bbox.width / 2,
    localCenterY: bbox.y + bbox.height / 2,
    radius: Math.max(radius, minRadius),
  };
};

const getWorldCenter = (
  collider: PathCollider,
  state: PathCollisionState,
) => ({
  x: collider.localCenterX + state.x,
  y: collider.localCenterY + state.y,
});

export const resolvePathCollisions = ({
  entries,
  colliders,
  states,
  draggingPathKey,
  padding,
  iterations,
  draggedPushBias,
}: ResolvePathCollisionsOptions) => {
  let hadOverlap = false;

  for (let iteration = 0; iteration < iterations; iteration += 1) {
    for (let i = 0; i < entries.length; i += 1) {
      for (let j = i + 1; j < entries.length; j += 1) {
        const entryA = entries[i];
        const entryB = entries[j];
        const colliderA = colliders.get(entryA.pathKey);
        const colliderB = colliders.get(entryB.pathKey);
        const stateA = states.get(entryA.pathKey);
        const stateB = states.get(entryB.pathKey);

        if (!colliderA || !colliderB || !stateA || !stateB) continue;

        const centerA = getWorldCenter(colliderA, stateA);
        const centerB = getWorldCenter(colliderB, stateB);

        const maxDistance =
          colliderA.radius + colliderB.radius + padding + 2;
        const dx = centerB.x - centerA.x;
        const dy = centerB.y - centerA.y;
        const distanceSq = dx * dx + dy * dy;

        if (distanceSq > maxDistance * maxDistance) continue;

        const distance = Math.sqrt(distanceSq) || 0.001;
        const minDistance = colliderA.radius + colliderB.radius + padding;
        const overlap = minDistance - distance;

        if (overlap <= 0) continue;

        hadOverlap = true;

        const normalX = dx / distance;
        const normalY = dy / distance;

        let moveA = overlap * 0.5;
        let moveB = overlap * 0.5;

        if (entryA.pathKey === draggingPathKey) {
          moveA = overlap * (1 - draggedPushBias);
          moveB = overlap * draggedPushBias;
        } else if (entryB.pathKey === draggingPathKey) {
          moveA = overlap * draggedPushBias;
          moveB = overlap * (1 - draggedPushBias);
        }

        const separationDamping = 0.35;

        if (entryA.pathKey !== draggingPathKey) {
          stateA.x -= normalX * moveA;
          stateA.y -= normalY * moveA;
          if (stateA.vx !== undefined) stateA.vx *= 1 - separationDamping;
          if (stateA.vy !== undefined) stateA.vy *= 1 - separationDamping;
        }

        if (entryB.pathKey !== draggingPathKey) {
          stateB.x += normalX * moveB;
          stateB.y += normalY * moveB;
          if (stateB.vx !== undefined) stateB.vx *= 1 - separationDamping;
          if (stateB.vy !== undefined) stateB.vy *= 1 - separationDamping;
        }
      }
    }
  }

  return hadOverlap;
};
