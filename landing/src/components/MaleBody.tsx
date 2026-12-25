import React, {
  useCallback,
  useEffect,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import { useReducedMotion } from "motion/react";
import BodySvg, { type BodyView } from "./bodymap";
import {
  createMusclePhysicsController,
  type MusclePhysicsController,
} from "./musclePhysics";
import {
  DEFAULT_MUSCLE_PHYSICS_CONFIG,
  type MusclePhysicsConfig,
} from "./musclePhysicsConfig";
export type MuscleWorkLevel = 0 | 1 | 2 | 3 | 4;

const MUSCLE_WORK_COLORS = {
  none: "#d8ddda",
  noneSelected: "#6f7571",
  low: "#f3d85f",
  moderate: "#b9e66e",
  high: "#54c45f",
  max: "#15803d",
} as const;

const getWorkLevelColor = (level: MuscleWorkLevel) =>
  level === 0
    ? MUSCLE_WORK_COLORS.none
    : level === 1
      ? MUSCLE_WORK_COLORS.low
      : level === 2
        ? MUSCLE_WORK_COLORS.moderate
        : level === 3
          ? MUSCLE_WORK_COLORS.high
          : MUSCLE_WORK_COLORS.max;

/** Flash color when an exercise wave hits a muscle — deeper than max at level 4. */
const MUSCLE_WAVE_PEAK_COLOR_MAX = "#052e16";

const getExerciseWavePeakColor = (workLevel: MuscleWorkLevel) => {
  if (workLevel >= 4) return MUSCLE_WAVE_PEAK_COLOR_MAX;
  if (workLevel >= 3) return MUSCLE_WORK_COLORS.max;
  if (workLevel >= 2) return MUSCLE_WORK_COLORS.high;
  return MUSCLE_WORK_COLORS.moderate;
};

export const SHOCKWAVE_PALETTES = {
  // electric: ["#22c55e", "#84cc16", "#facc15", "#fb923c", "#ef4444"],
  // thermal: ["#38bdf8", "#22d3ee", "#facc15", "#fb923c", "#ef4444"],
  // violet: ["#a78bfa", "#d946ef", "#f472b6", "#fb7185", "#f97316"],
  // ocean: ["#67e8f9", "#38bdf8", "#0ea5e9", "#2563eb", "#1e40af"],
  ocean: ["#acf9ff", "#acf9ff", "#38bdf8", "#2563eb"],
  // sunset: ["#fef08a", "#facc15", "#fb923c", "#f97316", "#e11d48"],
  // neon: ["#39ff14", "#00f5ff", "#ff00ff", "#ffe600", "#ff0055"],
  // candy: ["#ff5ecd", "#ff9ff5", "#ffe066", "#66fff8", "#b6ff42"],
  // aurora: ["#7dffaf", "#56f0ff", "#8b9cff", "#d07cff", "#ff79e1"],
  // gray: ["#f8fafc", "#e5e7eb", "#cbd5e1", "#94a3b8", "#64748b"],
  // neutral0: ["#ebf1ee", "#e1e7e4", "#ebf1ee"],
  Neutral: ["#C3C9C6", "#e1e7e4"],
  // Neutral: ["#C3C9C6", "#e1e7e4", "#C3C9C6"],
  Lime: ["#ADE859"],
  // Greens: ["#dee66e", "#b9e66e", "#83d466", "#54c45f", "#15803d", "#00621f"],
  Greens: ["#dee66e", "#b9e66e", "#83d466", "#54c45f"],
} satisfies Record<string, readonly string[]>;

export type ClickShockwavePalette = keyof typeof SHOCKWAVE_PALETTES;
export type ExerciseWaveColorMode = "neutral" | "workout";

export const CLICK_SHOCKWAVE_PALETTE_OPTIONS = Object.keys(
  SHOCKWAVE_PALETTES,
) as ClickShockwavePalette[];

const getPaletteColor = (
  progress: number,
  palette: ClickShockwavePalette,
  customColor?: string,
) => {
  if (customColor) return customColor;
  const colors = SHOCKWAVE_PALETTES[palette] ?? SHOCKWAVE_PALETTES.ocean;
  return colors[
    Math.min(colors.length - 1, Math.floor((1 - progress) * colors.length))
  ];
};

const clamp01 = (value: number) => Math.min(1, Math.max(0, value));

const lerp = (from: number, to: number, progress: number) =>
  from + (to - from) * progress;

type ShockwaveBezier = {
  x1: number;
  y1: number;
  x2: number;
  y2: number;
};

export const CLICK_SHOCKWAVE_EASINGS = {
  // spring: {
  //   curve: "cubic-bezier(0.22, 1.25, 0.36, 1)",
  //   bezier: { x1: 0.22, y1: 1.25, x2: 0.36, y2: 1 },
  //   label: "Spring",
  // },
  snappy: {
    curve: "cubic-bezier(0.2, 0, 0, 1)",
    bezier: { x1: 0.2, y1: 0, x2: 0, y2: 1 },
    label: "Snappy",
  },
  easeOut: {
    curve: "cubic-bezier(0, 0, 0.2, 1)",
    bezier: { x1: 0, y1: 0, x2: 0.2, y2: 1 },
    label: "EaseOut",
  },
  // easeInOut: {
  //   curve: "cubic-bezier(0.4, 0, 0.2, 1)",
  //   bezier: { x1: 0.4, y1: 0, x2: 0.2, y2: 1 },
  //   label: "EaseInOut",
  // },
  smooth: {
    curve: "cubic-bezier(0.4, 0, 0.2, 1)",
    bezier: { x1: 0.4, y1: 0, x2: 0.2, y2: 1 },
    label: "Smooth",
  },
  elastic: {
    curve: "cubic-bezier(0.18, 1.7, 0.35, 1)",
    bezier: { x1: 0.18, y1: 1.7, x2: 0.35, y2: 1 },
    label: "Elastic",
  },
  // backOut: {
  //   curve: "cubic-bezier(0.34, 1.56, 0.64, 1)",
  //   bezier: { x1: 0.34, y1: 1.56, x2: 0.64, y2: 1 },
  //   label: "BackOut",
  // },
  linear: {
    curve: "linear",
    bezier: { x1: 0, y1: 0, x2: 1, y2: 1 },
    label: "Linear",
  },
  // custom: {
  //   curve: "custom",
  //   bezier: { x1: 0.22, y1: 1.25, x2: 0.36, y2: 1 },
  //   label: "Custom",
  // },
} as const satisfies Record<
  string,
  { curve: string; bezier: ShockwaveBezier; label: string }
>;

export type ClickShockwaveEase = keyof typeof CLICK_SHOCKWAVE_EASINGS;

export const CLICK_SHOCKWAVE_EASING_OPTIONS = (
  Object.keys(CLICK_SHOCKWAVE_EASINGS) as ClickShockwaveEase[]
).map((key) => ({
  key,
  label: CLICK_SHOCKWAVE_EASINGS[key].label,
}));

export const getShockwaveDisplayBezier = (
  config: ClickShockwaveConfig,
  easing: ClickShockwaveEase = config.easing,
): ShockwaveBezier => {
  if (easing === "custom") {
    return {
      x1: config.customEase[0],
      y1: config.customEase[1],
      x2: config.customEase[2],
      y2: config.customEase[3],
    };
  }

  return (
    CLICK_SHOCKWAVE_EASINGS[easing]?.bezier ??
    CLICK_SHOCKWAVE_EASINGS.snappy.bezier
  );
};

// Solve cubic bezier value y given x using Newton's method
export const solveCubicBezier = (x1: number, y1: number, x2: number, y2: number) => {
  return (x: number): number => {
    if (x <= 0) return 0;
    if (x >= 1) return 1;

    let t = x;
    for (let i = 0; i < 8; i++) {
      const t2 = t * t;
      const mt = 1 - t;
      const mt2 = mt * mt;
      const currentX = 3 * mt2 * t * x1 + 3 * mt * t2 * x2 + t2 * t;
      const dx = 3 * mt2 * x1 + 6 * mt * t * (x2 - x1) + 3 * t2 * (1 - x2);

      if (Math.abs(dx) < 1e-6) break;
      t = t - (currentX - x) / dx;
    }

    const mt = 1 - t;
    return 3 * mt * mt * t * y1 + 3 * mt * t * t * y2 + t * t * t;
  };
};

export type ClickShockwaveSpreadReach = "local" | "all";

export type ClickShockwaveConfig = {
  pressScale: number;
  peakScale: number;
  spread: number;
  /** When "all", the wave reaches every muscle path regardless of origin position. */
  spreadReach: ClickShockwaveSpreadReach;
  maxDelay: number;
  endDelay: number;
  duration: number;
  easing: ClickShockwaveEase;
  customEase: [number, number, number, number];
  palette: ClickShockwavePalette;
  color?: string;
};

export const DEFAULT_CLICK_SHOCKWAVE_CONFIG: ClickShockwaveConfig = {
  pressScale: 0.9,
  peakScale: 1.18,
  spread: 430,
  spreadReach: "local",
  maxDelay: 230,
  endDelay: 900,
  duration: 500,
  easing: "snappy",
  customEase: [0.22, 1.25, 0.36, 1],
  palette: "ocean",
  color: undefined,
};

/** Screen-space center so shockwaves span front/back SVGs in dual view. */
const getPathCenterForShockwave = (path: SVGPathElement) => {
  const rect = path.getBoundingClientRect();
  if (rect.width === 0 && rect.height === 0) return null;

  return {
    x: rect.left + rect.width / 2,
    y: rect.top + rect.height / 2,
  };
};

const getCenterDistance = (
  a: { x: number; y: number },
  b: { x: number; y: number },
) => Math.hypot(a.x - b.x, a.y - b.y);

const getPathCenterDistance = (
  path: SVGPathElement,
  originCenter: { x: number; y: number },
) => {
  const center = getPathCenterForShockwave(path);
  if (!center) return null;

  return getCenterDistance(center, originCenter);
};

const getMuscleOriginCenters = (
  root: HTMLElement,
  muscleIds: number[],
): { x: number; y: number }[] =>
  muscleIds.flatMap((muscleId) =>
    Array.from(
      root.querySelectorAll<SVGPathElement>(
        `path[data-muscle-id="${muscleId}"]`,
      ),
    )
      .map(getPathCenterForShockwave)
      .filter((center): center is { x: number; y: number } => center !== null),
  );

const DEFAULT_SHOCKWAVE_ORIGIN_MUSCLE_ID = 10;

type ShockwaveOrigin = {
  muscleIds: number[];
  centers: { x: number; y: number }[];
  /** Manual taps — peak scale only on these exact paths. */
  pathKeys?: ReadonlySet<string>;
};

const resolveShockwaveOriginMuscleIds = (
  originMuscleId: number | null,
  fallbackMuscleId: number | null,
) => {
  if (originMuscleId !== null) return [originMuscleId];
  if (fallbackMuscleId !== null) return [fallbackMuscleId];
  return [];
};

const resolveShockwaveOrigins = (
  root: HTMLElement,
  originMuscleIds: number[],
): ShockwaveOrigin | null => {
  const resolvedMuscleIds =
    originMuscleIds.length > 0
      ? originMuscleIds
      : (() => {
          const fallbackId =
            Number(
              root.querySelector<SVGPathElement>(
                `path[data-muscle-id="${DEFAULT_SHOCKWAVE_ORIGIN_MUSCLE_ID}"]`,
              )?.dataset.muscleId,
            ) ??
            Number(
              root.querySelector<SVGPathElement>("path[data-muscle-id]")
                ?.dataset.muscleId,
            );
          return Number.isNaN(fallbackId) ? [] : [fallbackId];
        })();

  if (resolvedMuscleIds.length === 0) return null;

  const centers = getMuscleOriginCenters(root, resolvedMuscleIds);
  if (centers.length === 0) return null;

  return { muscleIds: resolvedMuscleIds, centers };
};

const resolvePathShockwaveOrigin = (
  path: SVGPathElement,
): ShockwaveOrigin | null => {
  const center = getPathCenterForShockwave(path);
  const muscleId = Number(path.dataset.muscleId);
  const pathKey = path.dataset.pathKey;
  if (!center || Number.isNaN(muscleId) || !pathKey) return null;

  return {
    muscleIds: [muscleId],
    centers: [center],
    pathKeys: new Set([pathKey]),
  };
};

const resolveReplayShockwaveOrigin = (
  root: HTMLElement,
  replayOriginMuscleId: number | null,
  replayHighlightMuscleIds: number[],
  fallbackMuscleId: number | null,
  fallbackPathKey: string | null,
  preferReplayOriginOverHighlights: boolean,
): ShockwaveOrigin | null => {
  if (preferReplayOriginOverHighlights && replayOriginMuscleId !== null) {
    return resolveShockwaveOrigins(root, [replayOriginMuscleId]);
  }

  if (replayHighlightMuscleIds.length > 0) {
    return resolveShockwaveOrigins(root, [
      ...new Set(replayHighlightMuscleIds),
    ]);
  }

  if (fallbackPathKey) {
    const path = root.querySelector<SVGPathElement>(
      `path[data-path-key="${fallbackPathKey}"]`,
    );
    if (path) return resolvePathShockwaveOrigin(path);
  }

  return resolveShockwaveOrigins(
    root,
    resolveShockwaveOriginMuscleIds(replayOriginMuscleId, fallbackMuscleId),
  );
};

const getMinPathDistance = (
  path: SVGPathElement,
  originCenters: { x: number; y: number }[],
) => {
  const distances = originCenters
    .map((center) => getPathCenterDistance(path, center))
    .filter((distance): distance is number => distance !== null);

  return distances.length > 0 ? Math.min(...distances) : null;
};

const getBodyCenterSpan = (paths: SVGPathElement[]) => {
  const centers = paths
    .map(getPathCenterForShockwave)
    .filter((center): center is { x: number; y: number } => center !== null);

  if (centers.length < 2) return 0;

  const xs = centers.map((center) => center.x);
  const ys = centers.map((center) => center.y);
  return Math.hypot(
    Math.max(...xs) - Math.min(...xs),
    Math.max(...ys) - Math.min(...ys),
  );
};

const getShockwaveSpreadMetrics = (
  paths: SVGPathElement[],
  originCenters: { x: number; y: number }[],
  config: ClickShockwaveConfig,
) => {
  const reachAll = config.spreadReach === "all";
  const pathDistances = paths.map((path) =>
    getMinPathDistance(path, originCenters),
  );
  const validDistances = pathDistances.filter(
    (distance): distance is number => distance !== null,
  );
  const maxDistance =
    validDistances.length > 0 ? Math.max(...validDistances) : config.spread;
  const bodySpan = getBodyCenterSpan(paths);
  const localReach = Math.max(config.spread, bodySpan * 1.15, 1);
  const effectiveSpread = reachAll
    ? Math.max(maxDistance, bodySpan, 1)
    : localReach;

  const getWaveDistance = (path: SVGPathElement, index: number) => {
    const distance = pathDistances[index];
    if (distance !== null) return distance;
    return reachAll ? effectiveSpread : null;
  };

  return {
    effectiveSpread,
    isPathInRange: (distance: number | null) =>
      reachAll || (distance !== null && distance <= localReach),
    getWaveDistance,
  };
};

const getShockwaveEase = (config: ClickShockwaveConfig) =>
  config.easing === "custom"
    ? `cubic-bezier(${config.customEase.join(", ")})`
    : (CLICK_SHOCKWAVE_EASINGS[config.easing]?.curve ??
      CLICK_SHOCKWAVE_EASINGS.snappy.curve);

const EXERCISE_WAVE_SECONDARY_COLOR_MIX = 10;

const parseHexColor = (color: string): [number, number, number] | null => {
  const normalized = color.trim().replace("#", "");
  if (normalized.length === 3) {
    return [
      Number.parseInt(normalized[0] + normalized[0], 16),
      Number.parseInt(normalized[1] + normalized[1], 16),
      Number.parseInt(normalized[2] + normalized[2], 16),
    ];
  }
  if (normalized.length === 6) {
    return [
      Number.parseInt(normalized.slice(0, 2), 16),
      Number.parseInt(normalized.slice(2, 4), 16),
      Number.parseInt(normalized.slice(4, 6), 16),
    ];
  }
  return null;
};

/** Layer wave color over the muscle's current fill (opaque compositing). */
const mixWaveOverBase = (
  baseColor: string,
  waveColor: string,
  waveOpacityPercent: number,
) => {
  const base = parseHexColor(baseColor);
  const wave = parseHexColor(waveColor);
  if (!base || !wave) return waveColor;

  const alpha = clamp01(waveOpacityPercent / 100);
  const r = Math.round(base[0] * (1 - alpha) + wave[0] * alpha);
  const g = Math.round(base[1] * (1 - alpha) + wave[1] * alpha);
  const b = Math.round(base[2] * (1 - alpha) + wave[2] * alpha);
  return `rgb(${r}, ${g}, ${b})`;
};

const getMuscleBaseFill = (
  muscleId: number,
  workLevels: Record<number, MuscleWorkLevel>,
  selectedMuscle: number | null,
) => {
  const workLevel = workLevels[muscleId] ?? 0;
  return workLevel > 0
    ? getWorkLevelColor(workLevel)
    : selectedMuscle === muscleId
      ? MUSCLE_WORK_COLORS.noneSelected
      : MUSCLE_WORK_COLORS.none;
};

const getShockwaveWaveOpacity = (
  muscleId: number,
  highlightMuscleIds: ReadonlySet<number>,
  secondaryColorMix: number = EXERCISE_WAVE_SECONDARY_COLOR_MIX,
) => {
  if (highlightMuscleIds.size === 0) return 100;
  return highlightMuscleIds.has(muscleId) ? 100 : secondaryColorMix;
};

const getShockwaveFillColor = (
  muscleId: number,
  progress: number,
  palette: ClickShockwavePalette,
  highlightMuscleIds: ReadonlySet<number>,
  workLevels: Record<number, MuscleWorkLevel>,
  selectedMuscle: number | null,
  secondaryColorMix: number = EXERCISE_WAVE_SECONDARY_COLOR_MIX,
  exerciseColorMode: ExerciseWaveColorMode = "workout",
  customColor?: string,
) => {
  if (highlightMuscleIds.size > 0 && highlightMuscleIds.has(muscleId)) {
    const targetLevel = workLevels[muscleId] ?? 0;
    return getExerciseWavePeakColor(targetLevel);
  }

  if (highlightMuscleIds.size > 0 && exerciseColorMode === "neutral") {
    return getPaletteColor(progress, "Neutral");
  }

  const waveColor = getPaletteColor(progress, palette, customColor);
  const baseColor = getMuscleBaseFill(muscleId, workLevels, selectedMuscle);
  const waveOpacity = getShockwaveWaveOpacity(
    muscleId,
    highlightMuscleIds,
    secondaryColorMix,
  );
  return mixWaveOverBase(baseColor, waveColor, waveOpacity);
};

const getDisplayWorkLevel = (
  muscleId: number,
  workLevels: Record<number, MuscleWorkLevel>,
  preWaveWorkLevels: Record<number, MuscleWorkLevel>,
  highlightMuscleIds: readonly number[],
  waveActivatedMuscleIds: ReadonlySet<number>,
) => {
  const isAwaitingWave =
    highlightMuscleIds.length > 0 &&
    highlightMuscleIds.includes(muscleId) &&
    !waveActivatedMuscleIds.has(muscleId) &&
    Object.keys(preWaveWorkLevels).length > 0;

  return isAwaitingWave
    ? (preWaveWorkLevels[muscleId] ?? 0)
    : (workLevels[muscleId] ?? 0);
};

const BODY_VIEW_CROSSFADE_MS = 220;

const BODY_VIEW_OPTIONS: { value: BodyView; label: string }[] = [
  { value: "front", label: "Front" },
  { value: "back", label: "Back" },
  { value: "both", label: "Both" },
];

function BodyViewSegmentedControl({
  value,
  onChange,
}: {
  value: BodyView;
  onChange: (value: BodyView) => void;
}) {
  const selectedIndex = Math.max(
    0,
    BODY_VIEW_OPTIONS.findIndex((option) => option.value === value),
  );

  return (
    <div
      role="group"
      aria-label="Body view"
      className="relative flex h-11 w-[228px] max-w-full shrink-0 rounded-full bg-[#E4E4E4] p-0.5 select-none"
    >
      <div
        className="pointer-events-none absolute top-0.5 bottom-0.5 left-0.5 rounded-[20px] bg-white shadow-sm transition-transform duration-200 ease-[cubic-bezier(0.23,1,0.32,1)]"
        style={{
          width: "calc((100% - 4px) / 3)",
          transform: `translateX(${selectedIndex * 100}%)`,
        }}
      />
      {BODY_VIEW_OPTIONS.map((option) => {
        const isSelected = value === option.value;

        return (
          <button
            key={option.value}
            type="button"
            aria-pressed={isSelected}
            onClick={() => onChange(option.value)}
            className={`font-sans relative z-10 flex min-w-0 flex-1 items-center justify-center rounded-[20px] px-1 text-sm transition-[color,transform] duration-150 ease-out active:scale-[0.97] ${
              isSelected
                ? "font-semibold text-[#111]"
                : "font-medium text-[rgba(60,60,67,0.6)]"
            }`}
          >
            {option.label}
          </button>
        );
      })}
    </div>
  );
}

export type MaleBodyProps = {
  workLevels?: Record<number, MuscleWorkLevel>;
  muscleColors?: Record<number, string>;
  selectedMuscle?: number | null;
  hoveredMuscle?: number | null;
  onMuscleClick?: (muscleId: number) => void;
  onMuscleHover?: (muscleId: number | null) => void;
  enablePhysics?: boolean;
  physicsConfig?: MusclePhysicsConfig;
  clickShockwaveConfig?: ClickShockwaveConfig;
  exerciseWaveSecondaryColorMix?: number;
  exerciseWaveColorMode?: ExerciseWaveColorMode;
  grayOnly?: boolean;
  previewProgress?: number;
  replayNonce?: number;
  replayOriginMuscleId?: number | null;
  replayHighlightMuscleIds?: number[];
  preferReplayOriginOverHighlights?: boolean;
  preserveActiveShockwavePaths?: boolean;
  preWaveWorkLevels?: Record<number, MuscleWorkLevel>;
  waveActivationNonce?: number;
  enableShockwaveReplay?: boolean;
  initialBodyView?: BodyView;
  showBodyViewControl?: boolean;
  className?: string;
  /** Match body stage height to the controls column, minus the view toggle. */
  stageMaxHeight?: number;
};

export default function MaleBody({
  workLevels = {},
  muscleColors = {},
  selectedMuscle = null,
  hoveredMuscle = null,
  onMuscleClick,
  onMuscleHover,
  enablePhysics = true,
  physicsConfig = DEFAULT_MUSCLE_PHYSICS_CONFIG,
  clickShockwaveConfig = DEFAULT_CLICK_SHOCKWAVE_CONFIG,
  exerciseWaveSecondaryColorMix = EXERCISE_WAVE_SECONDARY_COLOR_MIX,
  exerciseWaveColorMode = "workout",
  grayOnly = false,
  previewProgress = 0,
  replayNonce = 0,
  replayOriginMuscleId = null,
  replayHighlightMuscleIds = [],
  preferReplayOriginOverHighlights = false,
  preserveActiveShockwavePaths = false,
  preWaveWorkLevels = {},
  waveActivationNonce = 0,
  enableShockwaveReplay = false,
  initialBodyView = "front",
  showBodyViewControl = true,
  className = "",
  stageMaxHeight,
}: MaleBodyProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const physicsRef = useRef<MusclePhysicsController | null>(null);
  const lastOriginMuscleIdRef = useRef<number | null>(replayOriginMuscleId);
  const lastOriginPathKeyRef = useRef<string | null>(null);
  const ignoreNextReplayRef = useRef(false);
  const pathWaveTimersRef = useRef<Set<number>>(new Set());
  const pathWaveQueuesRef = useRef<
    WeakMap<SVGPathElement, Array<() => void>>
  >(new WeakMap());

  useEffect(() => {
    return () => {
      pathWaveTimersRef.current.forEach(window.clearTimeout);
      pathWaveTimersRef.current.clear();
      pathWaveQueuesRef.current = new WeakMap();
    };
  }, []);
  const [waveActivatedMuscleIds, setWaveActivatedMuscleIds] = useState<
    Set<number>
  >(() => new Set());
  const [bodyView, setBodyView] = useState<BodyView>(initialBodyView);
  const [exitingView, setExitingView] = useState<BodyView | null>(null);
  const shouldReduceMotion = useReducedMotion();
  const bodyViewExitTimeoutRef = useRef<number | null>(null);
  const shockwaveEnabled = enableShockwaveReplay || Boolean(onMuscleClick);

  const handleBodyViewChange = useCallback(
    (to: BodyView) => {
      if (to === bodyView) return;

      if (bodyViewExitTimeoutRef.current !== null) {
        window.clearTimeout(bodyViewExitTimeoutRef.current);
      }

      if (shouldReduceMotion) {
        setExitingView(null);
        setBodyView(to);
        return;
      }

      setExitingView(bodyView);
      setBodyView(to);
      bodyViewExitTimeoutRef.current = window.setTimeout(() => {
        setExitingView(null);
        bodyViewExitTimeoutRef.current = null;
      }, BODY_VIEW_CROSSFADE_MS);
    },
    [bodyView, shouldReduceMotion],
  );

  useEffect(
    () => () => {
      if (bodyViewExitTimeoutRef.current !== null) {
        window.clearTimeout(bodyViewExitTimeoutRef.current);
      }
    },
    [],
  );

  useEffect(() => {
    setWaveActivatedMuscleIds(new Set());
  }, [waveActivationNonce]);

  useEffect(() => {
    if (replayOriginMuscleId !== null) {
      lastOriginMuscleIdRef.current = replayOriginMuscleId;
    }
  }, [replayOriginMuscleId]);

  useEffect(() => {
    if (replayHighlightMuscleIds.length > 0) {
      lastOriginPathKeyRef.current = null;
    }
  }, [replayHighlightMuscleIds]);

  useLayoutEffect(() => {
    if (enablePhysics) {
      physicsRef.current ??= createMusclePhysicsController(
        DEFAULT_MUSCLE_PHYSICS_CONFIG,
      );
      physicsRef.current.bindRoot(rootRef.current);
      physicsRef.current.resync();
    } else {
      physicsRef.current?.bindRoot(null);
    }
  }, [enablePhysics]);

  useEffect(() => {
    if (!enablePhysics) return;
    physicsRef.current?.setConfig(physicsConfig);
  }, [enablePhysics, physicsConfig]);

  useEffect(() => {
    if (!enablePhysics) return;
    physicsRef.current?.setOnTap(
      onMuscleClick
        ? (muscleId) => {
            onMuscleClick(muscleId);
          }
        : null,
    );
  }, [enablePhysics, onMuscleClick]);

  useEffect(() => {
    const root = rootRef.current;
    if (enablePhysics || !shockwaveEnabled || !root) return;
    let pressedPath: SVGPathElement | null = null;

    const schedulePathWaveTimer = (callback: () => void, delay: number) => {
      const timerId = window.setTimeout(() => {
        pathWaveTimersRef.current.delete(timerId);
        callback();
      }, delay);
      pathWaveTimersRef.current.add(timerId);
    };

    const clearPressedPath = () => {
      if (!pressedPath) return;
      pressedPath.classList.remove("is-click-pressed");
      pressedPath.style.removeProperty("--shock-press-scale");
      pressedPath = null;
    };

    const triggerClickShockwave = (
      origin: ShockwaveOrigin,
      highlightMuscleIds: number[] = [],
    ) => {
      if (shouldReduceMotion) {
        if (highlightMuscleIds.length > 0) {
          setWaveActivatedMuscleIds(new Set(highlightMuscleIds));
        }
        return;
      }

      const { muscleIds, centers: originCenters, pathKeys } = origin;
      if (muscleIds.length === 1) {
        lastOriginMuscleIdRef.current = muscleIds[0];
      }
      const originMuscleIdSet = new Set(muscleIds);
      const highlightMuscleIdSet = new Set(highlightMuscleIds);
      const paths = Array.from(
        root.querySelectorAll<SVGPathElement>("path[data-muscle-id]"),
      );
      const { effectiveSpread, isPathInRange, getWaveDistance } =
        getShockwaveSpreadMetrics(paths, originCenters, clickShockwaveConfig);

      const bezier = getShockwaveDisplayBezier(clickShockwaveConfig);
      const easeFn = solveCubicBezier(bezier.x1, bezier.y1, bezier.x2, bezier.y2);

      paths.forEach((path, index) => {
        const distance = getWaveDistance(path, index);
        if (distance === null || !isPathInRange(distance)) return;

        const muscleId = Number(path.dataset.muscleId);
        const pathKey = path.dataset.pathKey ?? "";
        const progress = distance / effectiveSpread;
        const isWaveOrigin = pathKeys
          ? pathKeys.has(pathKey)
          : !Number.isNaN(muscleId) && originMuscleIdSet.has(muscleId);
        const scale = isWaveOrigin
          ? clickShockwaveConfig.peakScale
          : 1.02 + (clickShockwaveConfig.peakScale - 1.04) * (1 - progress);
        const delay = Math.round(progress * clickShockwaveConfig.maxDelay);
        const duration = Math.round(
          clickShockwaveConfig.duration * (1 - progress * 0.15) +
            progress * clickShockwaveConfig.endDelay,
        );

        const runPathWave = (appliedDelay: number, onComplete?: () => void) => {
          path.classList.remove("is-click-shockwave");
          path.style.setProperty(
            "--shock-press-scale",
            String(clickShockwaveConfig.pressScale),
          );
          path.style.setProperty("--shock-scale", scale.toFixed(3));
          path.style.setProperty(
            "--shock-fill",
            getShockwaveFillColor(
              muscleId,
              progress,
              clickShockwaveConfig.palette,
              highlightMuscleIdSet,
              workLevels,
              selectedMuscle,
              exerciseWaveSecondaryColorMix,
              exerciseWaveColorMode,
              clickShockwaveConfig.color,
            ),
          );
          path.style.setProperty("--shock-delay", `${appliedDelay}ms`);
          path.style.setProperty("--shock-duration", `${duration}ms`);
          path.style.setProperty(
            "--shock-ease",
            getShockwaveEase(clickShockwaveConfig),
          );
          path.getBoundingClientRect();
          path.classList.add("is-click-shockwave");

          if (highlightMuscleIdSet.has(muscleId)) {
            schedulePathWaveTimer(() => {
              setWaveActivatedMuscleIds((current) => {
                if (current.has(muscleId)) return current;
                const next = new Set(current);
                next.add(muscleId);
                return next;
              });
            }, appliedDelay + Math.round(duration * 0.42));
          }

          schedulePathWaveTimer(() => {
            path.classList.remove("is-click-shockwave");
            path.style.removeProperty("--shock-press-scale");
            path.style.removeProperty("--shock-scale");
            path.style.removeProperty("--shock-fill");
            path.style.removeProperty("--shock-delay");
            path.style.removeProperty("--shock-duration");
            path.style.removeProperty("--shock-ease");
            onComplete?.();
          }, appliedDelay + duration + 80);
        };

        if (!preserveActiveShockwavePaths) {
          runPathWave(delay);
          return;
        }

        const runQueuedPathWave = () => {
          runPathWave(0, () => {
            const queue = pathWaveQueuesRef.current.get(path);
            const nextWave = queue?.shift();
            if (nextWave) {
              nextWave();
            } else {
              pathWaveQueuesRef.current.delete(path);
            }
          });
        };

        schedulePathWaveTimer(() => {
          if (path.classList.contains("is-click-shockwave")) {
            const queue = pathWaveQueuesRef.current.get(path) ?? [];
            queue.push(runQueuedPathWave);
            pathWaveQueuesRef.current.set(path, queue);
          } else {
            runQueuedPathWave();
          }
        }, delay);
      });
    };

    const handlePointerDown = (event: PointerEvent) => {
      const path = (event.target as Element | null)?.closest<SVGPathElement>(
        "path[data-muscle-id][data-path-key]",
      );
      if (!path || !root.contains(path)) return;

      clearPressedPath();
      pressedPath = path;
      path.style.setProperty(
        "--shock-press-scale",
        String(clickShockwaveConfig.pressScale),
      );
      path.classList.add("is-click-pressed");
    };

    const handleClick = (event: MouseEvent) => {
      if (!onMuscleClick) return;
      const path = (event.target as Element | null)?.closest<SVGPathElement>(
        "path[data-muscle-id][data-path-key]",
      );
      if (!path || !root.contains(path)) return;

      const muscleId = Number(path.dataset.muscleId);
      if (Number.isNaN(muscleId)) return;

      clearPressedPath();
      const origin = resolvePathShockwaveOrigin(path);
      if (!origin) return;

      lastOriginPathKeyRef.current = path.dataset.pathKey ?? null;
      lastOriginMuscleIdRef.current = muscleId;
      ignoreNextReplayRef.current = true;
      triggerClickShockwave(origin, []);
      onMuscleClick(muscleId);
    };

    if (onMuscleClick) {
      root.addEventListener("pointerdown", handlePointerDown);
      root.addEventListener("click", handleClick);
      window.addEventListener("pointerup", clearPressedPath);
      window.addEventListener("pointercancel", clearPressedPath);
    }

    let replayFrame = 0;
    if (replayNonce > 0 && previewProgress <= 0) {
      if (ignoreNextReplayRef.current) {
        ignoreNextReplayRef.current = false;
      } else {
        replayFrame = window.requestAnimationFrame(() => {
          const origin = resolveReplayShockwaveOrigin(
            root,
            replayOriginMuscleId ?? lastOriginMuscleIdRef.current,
            replayHighlightMuscleIds,
            lastOriginMuscleIdRef.current,
            lastOriginPathKeyRef.current,
            preferReplayOriginOverHighlights,
          );
          if (origin) {
            triggerClickShockwave(origin, replayHighlightMuscleIds);
          }
        });
      }
    }

    return () => {
      if (replayFrame) window.cancelAnimationFrame(replayFrame);
      clearPressedPath();
      root.removeEventListener("pointerdown", handlePointerDown);
      root.removeEventListener("click", handleClick);
      window.removeEventListener("pointerup", clearPressedPath);
      window.removeEventListener("pointercancel", clearPressedPath);
    };
  }, [
    clickShockwaveConfig,
    enablePhysics,
    shockwaveEnabled,
    grayOnly,
    onMuscleClick,
    replayNonce,
    replayOriginMuscleId,
    replayHighlightMuscleIds,
    preferReplayOriginOverHighlights,
    preserveActiveShockwavePaths,
    selectedMuscle,
    shouldReduceMotion,
    previewProgress,
    workLevels,
    exerciseWaveSecondaryColorMix,
    exerciseWaveColorMode,
  ]);

  useEffect(() => {
    const root = rootRef.current;
    if (enablePhysics || !root) return;

    const clearPreview = () => {
      root
        .querySelectorAll<SVGPathElement>("path[data-muscle-id]")
        .forEach((path) => {
          path.classList.remove("is-click-previewing");
          path.style.removeProperty("--preview-fill");
          path.style.removeProperty("--preview-scale");
        });
    };

    if (previewProgress <= 0) {
      clearPreview();
      return;
    }

    root
      .querySelectorAll<SVGPathElement>("path[data-muscle-id]")
      .forEach((path) => {
        path.classList.remove("is-click-shockwave", "is-click-pressed");
        path.style.removeProperty("--shock-press-scale");
        path.style.removeProperty("--shock-scale");
        path.style.removeProperty("--shock-color");
        path.style.removeProperty("--shock-delay");
        path.style.removeProperty("--shock-duration");
        path.style.removeProperty("--shock-ease");
      });

    const origin = resolveReplayShockwaveOrigin(
      root,
      replayOriginMuscleId,
      replayHighlightMuscleIds,
      lastOriginMuscleIdRef.current,
      lastOriginPathKeyRef.current,
      preferReplayOriginOverHighlights,
    );
    if (!origin) return;

    const { muscleIds, centers: originCenters, pathKeys } = origin;
    const originMuscleIdSet = new Set(muscleIds);
    const highlightMuscleIdSet = new Set(replayHighlightMuscleIds);
    const totalDuration =
      clickShockwaveConfig.maxDelay +
      clickShockwaveConfig.duration +
      clickShockwaveConfig.endDelay;
    const paths = Array.from(
      root.querySelectorAll<SVGPathElement>("path[data-muscle-id]"),
    );
    const { effectiveSpread, isPathInRange, getWaveDistance } =
      getShockwaveSpreadMetrics(paths, originCenters, clickShockwaveConfig);

    paths.forEach((path, index) => {
      const distance = getWaveDistance(path, index);
      if (distance === null || !isPathInRange(distance)) {
        path.classList.remove("is-click-previewing");
        path.style.removeProperty("--preview-fill");
        path.style.removeProperty("--preview-scale");
        return;
      }

      const distanceProgress = distance / effectiveSpread;
      const delay = distanceProgress * clickShockwaveConfig.maxDelay;
      const duration =
        clickShockwaveConfig.duration * (1 - distanceProgress * 0.15) +
        distanceProgress * clickShockwaveConfig.endDelay;
      const currentTime = previewProgress * totalDuration;
      const localProgress = clamp01((currentTime - delay) / duration);

      if (localProgress <= 0 || localProgress >= 1) {
        path.classList.remove("is-click-previewing");
        path.style.removeProperty("--preview-fill");
        path.style.removeProperty("--preview-scale");
        return;
      }

      const muscleId = Number(path.dataset.muscleId);
      const pathKey = path.dataset.pathKey ?? "";
      const isWaveOrigin = pathKeys
        ? pathKeys.has(pathKey)
        : !Number.isNaN(muscleId) && originMuscleIdSet.has(muscleId);
      const peakScale = isWaveOrigin
        ? clickShockwaveConfig.peakScale
        : 1.02 +
          (clickShockwaveConfig.peakScale - 1.04) * (1 - distanceProgress);
      const previewScale =
        localProgress < 0.16
          ? lerp(1, clickShockwaveConfig.pressScale, localProgress / 0.16)
          : localProgress < 0.42
            ? lerp(
                clickShockwaveConfig.pressScale,
                peakScale,
                (localProgress - 0.16) / 0.26,
              )
            : lerp(peakScale, 1, (localProgress - 0.42) / 0.58);

      path.style.setProperty("--preview-scale", previewScale.toFixed(3));
      if (localProgress >= 0.16 && localProgress <= 0.72) {
        path.style.setProperty(
          "--preview-fill",
          getShockwaveFillColor(
            muscleId,
            distanceProgress,
            grayOnly ? "gray" : clickShockwaveConfig.palette,
            highlightMuscleIdSet,
            workLevels,
            selectedMuscle,
            exerciseWaveSecondaryColorMix,
            exerciseWaveColorMode,
            grayOnly ? undefined : clickShockwaveConfig.color,
          ),
        );
      } else {
        path.style.removeProperty("--preview-fill");
      }
      path.classList.add("is-click-previewing");
    });

    return clearPreview;
  }, [
    clickShockwaveConfig,
    enablePhysics,
    grayOnly,
    previewProgress,
    replayOriginMuscleId,
    replayHighlightMuscleIds,
    preferReplayOriginOverHighlights,
    preWaveWorkLevels,
    selectedMuscle,
    workLevels,
    exerciseWaveSecondaryColorMix,
    exerciseWaveColorMode,
  ]);

  const getMuscleProps = useCallback(
    (muscleId: number) => {
      const isHead = muscleId === 0;
      const isHovered = hoveredMuscle === muscleId;
      const isSelected = selectedMuscle === muscleId;
      const workLevel = getDisplayWorkLevel(
        muscleId,
        workLevels,
        preWaveWorkLevels,
        replayHighlightMuscleIds,
        waveActivatedMuscleIds,
      );
      const muscleFill =
        workLevel > 0
          ? (muscleColors[muscleId] ?? getWorkLevelColor(workLevel))
          : isSelected
            ? MUSCLE_WORK_COLORS.noneSelected
            : MUSCLE_WORK_COLORS.none;
      const isDimmed = selectedMuscle !== null && selectedMuscle !== muscleId;
      const shouldShimmer = isSelected && isHovered;
      const canInteract = onMuscleClick || onMuscleHover || enablePhysics;
      const canDrag = enablePhysics;
      const interactClassName =
        canInteract || canDrag
          ? canDrag
            ? " cursor-grab active:cursor-grabbing touch-none"
            : " cursor-pointer"
          : "";

      return {
        fill: shouldShimmer
          ? "url(#bodymap-muscle-shimmer-gradient)"
          : muscleFill,
        stroke: "transparent",
        strokeWidth: 0,
        className:
          isHead && !canDrag
            ? ""
            : `transition-[opacity,fill] duration-300 ease-out${interactClassName}`,
        "data-muscle-id": muscleId,
        style: {
          opacity: isDimmed ? 0.22 : isSelected ? 1 : isHovered ? 0.84 : 1,
          pointerEvents: "all" as const,
          transformBox: "fill-box" as const,
          transformOrigin: "center" as const,
        },
        ...(onMuscleHover && {
          onMouseEnter: () => {
            if (enablePhysics && physicsRef.current?.isDragging()) return;
            onMuscleHover(muscleId);
          },
          onMouseLeave: () => {
            if (enablePhysics && physicsRef.current?.isDragging()) return;
            onMuscleHover(null);
          },
        }),
        ...(enablePhysics && {
          onPointerDown: (event: React.PointerEvent<SVGPathElement>) =>
            physicsRef.current?.handlePointerDown(event),
        }),
      };
    },
    [
      enablePhysics,
      hoveredMuscle,
      muscleColors,
      onMuscleClick,
      onMuscleHover,
      preWaveWorkLevels,
      replayHighlightMuscleIds,
      selectedMuscle,
      waveActivatedMuscleIds,
      workLevels,
    ],
  );

  const rootClassName = useMemo(
    () =>
      [
        className,
        "male-body-root",
        stageMaxHeight != null
          ? "flex min-h-0 flex-1 flex-col overflow-hidden"
          : "overflow-visible",
        enablePhysics
          ? "male-body-physics [&.is-muscle-dragging_path]:!transition-none"
          : shockwaveEnabled
            ? "male-body-click-pulse"
            : "",
      ]
        .filter(Boolean)
        .join(" "),
    [className, enablePhysics, shockwaveEnabled, stageMaxHeight],
  );

  const compactStage = stageMaxHeight != null;

  return (
    <div
      className={[
        "flex w-full min-w-0 shrink-0 flex-col items-center gap-4",
        compactStage ? "h-full min-h-0 overflow-hidden" : "",
        className,
      ]
        .filter(Boolean)
        .join(" ")}
    >
      {showBodyViewControl ? (
        <BodyViewSegmentedControl
          value={bodyView}
          onChange={handleBodyViewChange}
        />
      ) : null}
      <div ref={rootRef} className={`w-full flex-1 min-h-0 ${rootClassName}`}>
        <style>{`
          .male-body-root .bodymap-view-layer--enter {
            animation: bodymap-view-enter 220ms cubic-bezier(0.23, 1, 0.32, 1) both;
          }

          .male-body-root .bodymap-view-layer--exit {
            pointer-events: none;
            animation: bodymap-view-exit 150ms cubic-bezier(0.23, 1, 0.32, 1) forwards;
          }

          @keyframes bodymap-view-enter {
            from {
              opacity: 0;
              transform: scale(0.96);
              filter: blur(2px);
            }

            to {
              opacity: 1;
              transform: scale(1);
              filter: blur(0);
            }
          }

          @keyframes bodymap-view-exit {
            from {
              opacity: 1;
              transform: scale(1);
              filter: blur(0);
            }

            to {
              opacity: 0;
              transform: scale(0.98);
              filter: blur(2px);
            }
          }

          @media (prefers-reduced-motion: reduce) {
            .male-body-root .bodymap-view-layer--enter {
              animation: bodymap-view-enter-reduced 120ms ease both;
            }

            .male-body-root .bodymap-view-layer--exit {
              animation: bodymap-view-exit-reduced 120ms ease forwards;
            }

            @keyframes bodymap-view-enter-reduced {
              from {
                opacity: 0;
              }

              to {
                opacity: 1;
              }
            }

            @keyframes bodymap-view-exit-reduced {
              from {
                opacity: 1;
              }

              to {
                opacity: 0;
              }
            }
          }
        `}</style>
        {!enablePhysics && shockwaveEnabled && (
          <style>{`
          .male-body-click-pulse path.is-click-pressed {
            transform: scale(var(--shock-press-scale));
            transition: transform 90ms cubic-bezier(0.2, 0, 0, 1);
          }

          .male-body-click-pulse path.is-click-previewing {
            fill: var(--preview-fill);
            transform: scale(var(--preview-scale));
          }

          .male-body-click-pulse path.is-click-shockwave {
            animation: male-body-click-shockwave var(--shock-duration) var(--shock-ease) var(--shock-delay);
          }

          @keyframes male-body-click-shockwave {
            0% {
              transform: scale(1);
            }

            16% {
              transform: scale(var(--shock-press-scale));
            }

            42% {
              fill: var(--shock-fill);
              transform: scale(var(--shock-scale));
            }

            100% {
              transform: scale(1);
            }
          }
        `}</style>
        )}
        <BodySvg
          bodyView={bodyView}
          exitingView={exitingView}
          reduceMotion={!!shouldReduceMotion}
          progress={0}
          width={380}
          height={380}
          defaultColor="#111111"
          getMuscleProps={getMuscleProps}
          compactStage={compactStage}
        />
      </div>
    </div>
  );
}
