import {
  areMusclesConnected,
  getMuscleHopDistance,
} from "./muscleConnections";
import {
  buildPathCollider,
  resolvePathCollisions,
  type PathCollider,
} from "./pathCollision";
import { createMusclePulseController } from "./musclePulse";
import {
  DEFAULT_MUSCLE_PHYSICS_CONFIG,
  normalizeMusclePhysicsConfig,
  type MusclePhysicsConfig,
} from "./musclePhysicsConfig";
import type { MuscleTransform } from "./muscleTransforms";

type Vec2 = { x: number; y: number };

type PathState = MuscleTransform & {
  muscleId: number;
  vx: number;
  vy: number;
  vr: number;
};

type PathEntry = {
  pathKey: string;
  muscleId: number;
};

const HEAD_MUSCLE_ID = 0;
const DRAG_THRESHOLD = 4;
const SETTLE_DISPLACEMENT = 0.4;
const SETTLE_VELOCITY = 0.045;
const SETTLE_ROTATION = 0.35;
const MAX_RELEASE_FRAMES = 240;
const RELEASE_ANCHOR_BOOST = 1.3;
const ROTATE_FROM_OFFSET = 0.36;
const HEAD_DRAG_MAX_HOPS = 8;
const MAX_TRANSLATE_FORCE = 4.5;
const MAX_ROTATE_FORCE = 4;
const MAX_TRANSLATE_VELOCITY = 5;
const MAX_ROTATE_VELOCITY = 4;

const createVec = (): Vec2 => ({ x: 0, y: 0 });

const clampNumber = (value: number, min: number, max: number) =>
  Math.min(max, Math.max(min, value));

const clampVectorMagnitude = (vector: Vec2, maxMagnitude: number) => {
  const magnitude = Math.hypot(vector.x, vector.y);
  if (magnitude <= maxMagnitude || magnitude === 0) return;

  const scale = maxMagnitude / magnitude;
  vector.x *= scale;
  vector.y *= scale;
};

const createPathState = (muscleId: number): PathState => ({
  muscleId,
  x: 0,
  y: 0,
  rotate: 0,
  vx: 0,
  vy: 0,
  vr: 0,
});

const clientToSvg = (
  svg: SVGSVGElement,
  clientX: number,
  clientY: number,
): Vec2 => {
  const point = svg.createSVGPoint();
  point.x = clientX;
  point.y = clientY;
  const matrix = svg.getScreenCTM()?.inverse();
  const mapped = matrix ? point.matrixTransform(matrix) : point;
  return { x: mapped.x, y: mapped.y };
};

export type MuscleTapHandler = (muscleId: number, pathKey: string) => void;

export type MusclePhysicsController = {
  bindRoot: (node: HTMLDivElement | null) => void;
  resync: () => void;
  handlePointerDown: (event: React.PointerEvent<SVGPathElement>) => void;
  isDragging: () => boolean;
  setOnTap: (handler: MuscleTapHandler | null) => void;
  setConfig: (config: MusclePhysicsConfig) => void;
  getConfig: () => MusclePhysicsConfig;
};

export function createMusclePhysicsController(
  initialConfig: MusclePhysicsConfig = DEFAULT_MUSCLE_PHYSICS_CONFIG,
): MusclePhysicsController {
  let root: HTMLDivElement | null = null;
  let onTap: MuscleTapHandler | null = null;
  let config: MusclePhysicsConfig = normalizeMusclePhysicsConfig(initialConfig);
  let rafId = 0;
  let draggingPathKey: string | null = null;
  let draggingMuscleId: number | null = null;
  let isReleasing = false;
  let releaseFrameCount = 0;
  let activePointerId: number | null = null;
  let activePath: SVGPathElement | null = null;
  let didDrag = false;
  let dragFrameId = 0;
  let latestPointerEvent: PointerEvent | null = null;
  const pressOrigin = createVec();
  const dragTarget = createVec();
  const dragRotateTarget = { value: 0 };
  const grabOffset = createVec();

  const pulse = createMusclePulseController();
  const pathStates = new Map<string, PathState>();
  const pathColliders = new Map<string, PathCollider>();
  let pathRegistry: PathEntry[] = [];

  pulse.setPathTransformGetter((pathKey) => {
    const state = pathStates.get(pathKey);
    if (!state) return { x: 0, y: 0, rotate: 0 };
    return { x: state.x, y: state.y, rotate: state.rotate };
  });

  const refreshPathRegistry = () => {
    if (!root) return;

    pathRegistry = [];
    pathColliders.clear();

    root.querySelectorAll<SVGPathElement>("path[data-path-key]").forEach(
      (path) => {
        const pathKey = path.dataset.pathKey;
        const muscleId = Number(path.dataset.muscleId);
        if (!pathKey || Number.isNaN(muscleId)) return;

        pathRegistry.push({ pathKey, muscleId });
        if (!pathStates.has(pathKey)) {
          pathStates.set(pathKey, createPathState(muscleId));
        }

        const collider = buildPathCollider(
          path,
          config.collisionRadiusScale,
          3,
        );
        if (collider) {
          pathColliders.set(pathKey, collider);
        }
      },
    );
  };

  const resolveCollisions = () => {
    if (!config.collisionEnabled) return false;
    if (pathRegistry.length < 2 || pathColliders.size < 2) return false;

    return resolvePathCollisions({
      entries: pathRegistry,
      colliders: pathColliders,
      states: pathStates,
      draggingPathKey,
      padding: config.collisionPadding,
      iterations: Math.max(1, Math.round(config.collisionIterations)),
      draggedPushBias: 0.88,
    });
  };

  const getPathState = (pathKey: string, muscleId: number): PathState => {
    const existing = pathStates.get(pathKey);
    if (existing) return existing;

    const created = createPathState(muscleId);
    pathStates.set(pathKey, created);
    return created;
  };

  const getMaxStretchForMuscle = (muscleId: number) =>
    muscleId === HEAD_MUSCLE_ID ? config.headMaxStretch : config.maxStretch;

  const clampStretch = (state: PathState) => {
    const maxStretch = getMaxStretchForMuscle(state.muscleId);
    const magnitude = Math.hypot(state.x, state.y);
    if (magnitude <= maxStretch) return;

    const scale = maxStretch / magnitude;
    state.x *= scale;
    state.y *= scale;
  };

  const getDragPullStrength = (
    hop: number,
    originMuscleId: number,
  ): number => {
    if (originMuscleId === HEAD_MUSCLE_ID) {
      if (hop === 1) return config.headBodyPull;
      if (hop === 2) return config.headBodyPull * 0.78;
      if (hop === 3) return config.headBodyReach;
      if (hop === 4) return config.headBodyReach * 0.68;
      if (hop >= 5) return config.headBodyReach * 0.42;
      return 0;
    }

    if (hop === 1) return config.dragDirectPull;
    if (hop === 2) return config.dragReachPull;
    if (hop >= 3) return config.dragReachPull * 0.42;
    return 0;
  };

  const getDragHopDepth = (originMuscleId: number) =>
    originMuscleId === HEAD_MUSCLE_ID ? HEAD_DRAG_MAX_HOPS : 4;

  const getAnchorScaleWhileDragging = () => {
    if (draggingMuscleId === null) return 1;
    if (draggingMuscleId === HEAD_MUSCLE_ID) {
      return Math.min(1, Math.max(0.05, config.headAnchorLoosen));
    }
    return Math.min(1, Math.max(0.1, config.dragAnchorLoosen));
  };

  const getRotateFromOffset = (offset: Vec2) =>
    Math.max(
      -config.maxRotate,
      Math.min(config.maxRotate, offset.x * ROTATE_FROM_OFFSET + offset.y * 0.1),
    );

  const getSimulationMass = () =>
    Math.max(0.5, config.mass);

  const getDampingFactor = () =>
    isReleasing ? config.releaseDamping : config.damping;

  const isUnsettled = () => {
    for (const state of pathStates.values()) {
      if (
        Math.hypot(state.x, state.y) > SETTLE_DISPLACEMENT ||
        Math.abs(state.rotate) > SETTLE_ROTATION ||
        Math.abs(state.vx) > SETTLE_VELOCITY ||
        Math.abs(state.vy) > SETTLE_VELOCITY ||
        Math.abs(state.vr) > SETTLE_VELOCITY
      ) {
        return true;
      }
    }
    return false;
  };

  const snapAllToRest = () => {
    pathStates.forEach((state) => {
      state.x = 0;
      state.y = 0;
      state.rotate = 0;
      state.vx = 0;
      state.vy = 0;
      state.vr = 0;
    });
  };

  const getMaxBodyDisplacement = () => {
    let max = 0;
    for (const state of pathStates.values()) {
      max = Math.max(
        max,
        Math.hypot(state.x, state.y),
        Math.abs(state.rotate),
      );
    }
    return max;
  };

  const shouldRunCollisions = () =>
    config.collisionEnabled &&
    (draggingPathKey !== null || getMaxBodyDisplacement() > 6);

  const stopSimulationLoop = () => {
    if (rafId !== 0) {
      cancelAnimationFrame(rafId);
      rafId = 0;
    }
  };

  const stopDragFrame = () => {
    if (dragFrameId !== 0) {
      cancelAnimationFrame(dragFrameId);
      dragFrameId = 0;
    }
    latestPointerEvent = null;
  };

  const getSpringScale = (muscleA: number, muscleB: number) => {
    if (draggingMuscleId === null) return 1;

    const maxHops = getDragHopDepth(draggingMuscleId);
    const hopA = getMuscleHopDistance(muscleA, draggingMuscleId, maxHops);
    const hopB = getMuscleHopDistance(muscleB, draggingMuscleId, maxHops);
    const nearestHop = Math.min(hopA ?? 99, hopB ?? 99);

    if (draggingMuscleId === HEAD_MUSCLE_ID) {
      if (nearestHop === 1) return 3.2;
      if (nearestHop === 2) return 2.1;
      if (nearestHop === 3) return 1.55;
      if (nearestHop <= 5) return 1.25;
      return 1.08;
    }

    if (nearestHop === 1) return 2.6;
    if (nearestHop === 2) return 1.45;
    if (nearestHop === 3) return 1.15;
    return 1;
  };

  const applySpringPair = (
    pathKeyA: string,
    pathKeyB: string,
    muscleA: number,
    muscleB: number,
    stateA: PathState,
    stateB: PathState,
    forcesA: PathState,
    forcesB: PathState,
  ) => {
    const deltaX = stateA.x - stateB.x;
    const deltaY = stateA.y - stateB.y;
    const linkBoost =
      pathKeyA === draggingPathKey || pathKeyB === draggingPathKey ? 1.85 : 1;
    const springScale = getSpringScale(muscleA, muscleB) * linkBoost;
    const springX = config.springStiffness * springScale * deltaX;
    const springY = config.springStiffness * springScale * deltaY;

    if (pathKeyA === draggingPathKey) {
      forcesB.x += springX;
      forcesB.y += springY;
      return;
    }

    if (pathKeyB === draggingPathKey) {
      forcesA.x -= springX;
      forcesA.y -= springY;
      return;
    }

    forcesA.x -= springX;
    forcesA.y -= springY;
    forcesB.x += springX;
    forcesB.y += springY;
  };

  const getDragFollow = () => {
    const follow = config.dragFollow;
    if (!Number.isFinite(follow)) return 1;
    return Math.min(1, Math.max(0.55, follow));
  };

  const syncTransforms = () => {
    pinDraggedPath();
    pulse.refreshAll();
  };

  const pinDraggedPath = () => {
    if (draggingPathKey === null) return;

    const dragged = pathStates.get(draggingPathKey);
    if (!dragged) return;

    const follow = getDragFollow();
    dragged.x += (dragTarget.x - dragged.x) * follow;
    dragged.y += (dragTarget.y - dragged.y) * follow;
    dragged.rotate += (dragRotateTarget.value - dragged.rotate) * follow;
    dragged.vx = 0;
    dragged.vy = 0;
    dragged.vr = 0;
    clampStretch(dragged);
  };

  const simulate = () => {
    const forces = new Map<string, PathState>();

    for (const entry of pathRegistry) {
      forces.set(entry.pathKey, createPathState(entry.muscleId));
    }

    for (let i = 0; i < pathRegistry.length; i += 1) {
      for (let j = i + 1; j < pathRegistry.length; j += 1) {
        const pathA = pathRegistry[i];
        const pathB = pathRegistry[j];
        if (!areMusclesConnected(pathA.muscleId, pathB.muscleId)) continue;

        const stateA = pathStates.get(pathA.pathKey);
        const stateB = pathStates.get(pathB.pathKey);
        const forceA = forces.get(pathA.pathKey);
        const forceB = forces.get(pathB.pathKey);
        if (!stateA || !stateB || !forceA || !forceB) continue;

        applySpringPair(
          pathA.pathKey,
          pathB.pathKey,
          pathA.muscleId,
          pathB.muscleId,
          stateA,
          stateB,
          forceA,
          forceB,
        );
      }
    }

    if (draggingPathKey !== null && draggingMuscleId !== null) {
      const dragged = pathStates.get(draggingPathKey);
      if (dragged) {
        for (const entry of pathRegistry) {
          if (entry.pathKey === draggingPathKey) continue;

          const hop = getMuscleHopDistance(
            entry.muscleId,
            draggingMuscleId,
            getDragHopDepth(draggingMuscleId),
          );
          if (hop === null) continue;

          const pullStrength = getDragPullStrength(hop, draggingMuscleId);
          if (pullStrength <= 0) continue;

          const state = pathStates.get(entry.pathKey);
          const force = forces.get(entry.pathKey);
          if (!state || !force) continue;

          force.x += pullStrength * (dragged.x - state.x);
          force.y += pullStrength * (dragged.y - state.y);
          force.vr +=
            pullStrength * 0.28 * (dragged.rotate - state.rotate);
        }
      }
    }

    const anchorScale =
      draggingPathKey !== null ? getAnchorScaleWhileDragging() : 1;
    const anchorStiffness =
      config.anchorStiffness *
      anchorScale *
      (isReleasing ? RELEASE_ANCHOR_BOOST : 1);

    for (const entry of pathRegistry) {
      if (entry.pathKey === draggingPathKey) continue;

      const state = pathStates.get(entry.pathKey);
      const force = forces.get(entry.pathKey);
      if (!state || !force) continue;

      force.x -= anchorStiffness * state.x;
      force.y -= anchorStiffness * state.y;
      force.vr -= anchorStiffness * state.rotate;
    }

    let isMoving = draggingPathKey !== null;
    const mass = getSimulationMass();
    const dampingFactor = getDampingFactor();

    for (const entry of pathRegistry) {
      if (entry.pathKey === draggingPathKey) continue;

      const state = pathStates.get(entry.pathKey);
      const force = forces.get(entry.pathKey);
      if (!state || !force) continue;

      clampVectorMagnitude(force, MAX_TRANSLATE_FORCE);
      force.vr = clampNumber(
        force.vr,
        -MAX_ROTATE_FORCE,
        MAX_ROTATE_FORCE,
      );

      state.vx = (state.vx + force.x / mass) * dampingFactor;
      state.vy = (state.vy + force.y / mass) * dampingFactor;
      state.vr = (state.vr + force.vr / mass) * dampingFactor;

      const velocity = { x: state.vx, y: state.vy };
      clampVectorMagnitude(velocity, MAX_TRANSLATE_VELOCITY);
      state.vx = velocity.x;
      state.vy = velocity.y;
      state.vr = clampNumber(
        state.vr,
        -MAX_ROTATE_VELOCITY,
        MAX_ROTATE_VELOCITY,
      );

      state.x += state.vx;
      state.y += state.vy;
      state.rotate += state.vr;
      clampStretch(state);
    }

    if (isReleasing) {
      isMoving =
        isUnsettled() && releaseFrameCount < MAX_RELEASE_FRAMES;
    }

    return isMoving;
  };

  const tick = () => {
    if (isReleasing) {
      releaseFrameCount += 1;
    }

    pinDraggedPath();
    const isActive = simulate();

    if (shouldRunCollisions() && !isReleasing) {
      resolveCollisions();
    }

    for (const entry of pathRegistry) {
      const state = pathStates.get(entry.pathKey);
      if (state) clampStretch(state);
    }

    pinDraggedPath();
    pulse.refreshAll();

    if (isActive) {
      rafId = requestAnimationFrame(tick);
    } else {
      rafId = 0;
      if (isReleasing) {
        snapAllToRest();
      }
      isReleasing = false;
      releaseFrameCount = 0;
      pulse.refreshAll();
    }
  };

  const startLoop = () => {
    if (rafId === 0) {
      rafId = requestAnimationFrame(tick);
    }
  };

  const stopDragging = () => {
    const pathEl = activePath;
    const muscleId = pathEl ? Number(pathEl.dataset.muscleId) : NaN;
    const pathKey = pathEl?.dataset.pathKey;
    const wasTap = Boolean(pathEl && pathKey && !didDrag && !Number.isNaN(muscleId));
    const wasDrag = didDrag;

    if (
      pathEl &&
      activePointerId !== null &&
      pathEl.hasPointerCapture(activePointerId)
    ) {
      pathEl.releasePointerCapture(activePointerId);
    }

    draggingPathKey = null;
    draggingMuscleId = null;
    activePointerId = null;
    activePath = null;
    didDrag = false;
    stopDragFrame();

    window.removeEventListener("pointermove", handlePointerMove);
    window.removeEventListener("pointerup", stopDragging);
    window.removeEventListener("pointercancel", stopDragging);
    root?.classList.remove("is-muscle-dragging");

    if (wasTap && pathKey) {
      pulse.triggerPulse(muscleId, pathKey);
      onTap?.(muscleId, pathKey);
    } else if (wasDrag && pathKey && !Number.isNaN(muscleId)) {
      isReleasing = true;
      releaseFrameCount = 0;
      pulse.triggerSettleWave(muscleId, pathKey);
      startLoop();
    }
  };

  const updateDragTargetFromPointer = (event: PointerEvent) => {
    if (draggingPathKey === null || !activePath) return;

    const svg = activePath.ownerSVGElement;
    if (!svg) return;

    const pointer = clientToSvg(svg, event.clientX, event.clientY);
    if (
      Math.hypot(pointer.x - pressOrigin.x, pointer.y - pressOrigin.y) >
      DRAG_THRESHOLD
    ) {
      didDrag = true;
    }

    const offset = createVec();
    offset.x = pointer.x - grabOffset.x;
    offset.y = pointer.y - grabOffset.y;

    const maxStretch =
      draggingMuscleId === HEAD_MUSCLE_ID
        ? config.headMaxStretch
        : config.maxStretch;
    const magnitude = Math.hypot(offset.x, offset.y);
    if (magnitude > maxStretch) {
      const scale = maxStretch / magnitude;
      offset.x *= scale;
      offset.y *= scale;
    }

    dragTarget.x = offset.x;
    dragTarget.y = offset.y;
    dragRotateTarget.value = getRotateFromOffset(offset);
    syncTransforms();
    startLoop();
  };

  const handlePointerMove = (event: PointerEvent) => {
    latestPointerEvent = event;
    if (dragFrameId !== 0) return;

    dragFrameId = requestAnimationFrame(() => {
      dragFrameId = 0;
      const event = latestPointerEvent;
      latestPointerEvent = null;
      if (!event) return;

      updateDragTargetFromPointer(event);
    });
  };

  return {
    bindRoot(node) {
      root = node;
      pulse.bindRoot(node);
      refreshPathRegistry();
    },
    resync() {
      refreshPathRegistry();
    },
    setOnTap(handler) {
      onTap = handler;
    },
    setConfig(nextConfig) {
      config = normalizeMusclePhysicsConfig(nextConfig);
    },
    getConfig() {
      return { ...config };
    },
    isDragging() {
      return draggingPathKey !== null && didDrag;
    },
    handlePointerDown(event) {
      const pathKey = event.currentTarget.dataset.pathKey;
      const muscleId = Number(event.currentTarget.dataset.muscleId);

      if (!pathKey || !root || Number.isNaN(muscleId)) return;

      refreshPathRegistry();

      event.preventDefault();
      event.stopPropagation();

      const svg = event.currentTarget.ownerSVGElement;
      if (!svg) return;

      const state = getPathState(pathKey, muscleId);
      state.vx = 0;
      state.vy = 0;
      state.vr = 0;

      const pointer = clientToSvg(svg, event.clientX, event.clientY);
      pressOrigin.x = pointer.x;
      pressOrigin.y = pointer.y;
      didDrag = false;
      draggingPathKey = pathKey;
      draggingMuscleId = muscleId;
      pulse.stopAll();
      activePointerId = event.pointerId;
      activePath = event.currentTarget;

      grabOffset.x = pointer.x - state.x;
      grabOffset.y = pointer.y - state.y;
      dragTarget.x = state.x;
      dragTarget.y = state.y;
      dragRotateTarget.value = state.rotate;

      root.classList.add("is-muscle-dragging");
      event.currentTarget.setPointerCapture(event.pointerId);

      syncTransforms();

      window.addEventListener("pointermove", handlePointerMove);
      window.addEventListener("pointerup", stopDragging);
      window.addEventListener("pointercancel", stopDragging);
    },
  };
}
