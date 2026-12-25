import { useEffect, useRef, useState } from "react";
import MaleBody, {
  CLICK_SHOCKWAVE_EASING_OPTIONS,
  CLICK_SHOCKWAVE_PALETTE_OPTIONS,
  DEFAULT_CLICK_SHOCKWAVE_CONFIG,
  getShockwaveDisplayBezier,
  SHOCKWAVE_PALETTES,
  type ClickShockwaveConfig,
  type ClickShockwaveEase,
  type ClickShockwavePalette,
  type ExerciseWaveColorMode,
  type MuscleWorkLevel,
} from "./MaleBody";
import MusclePhysicsControls from "./MusclePhysicsControls";
import {
  DEFAULT_MUSCLE_PHYSICS_CONFIG,
  loadMusclePhysicsConfigFromStorage,
  normalizeMusclePhysicsConfig,
  saveMusclePhysicsConfigToStorage,
} from "./musclePhysicsConfig";
import {
  ANIMATION_CONTROL_STYLES,
  EasingCurveSection,
  LiquidGlassButton,
  LiquidGlassSegmentedControl,
  LiquidSlider,
  PaletteSegmentedControl,
} from "./animation-control";
import {
  resetLiquidGlassPointerVars,
  setLiquidGlassPointerVars,
} from "./animation-control/liquidGlass";
import type { LiquidSliderProps } from "./animation-control";
import {
  FastSpeedIcon,
  HighBlurIcon,
  LargeCircleIcon,
  LowBlurIcon,
  SlowSpeedIcon,
  SmallCircleIcon,
} from "./animation-control/SliderIcons";

import {
  accumulateExerciseWork,
  DEMO_EXERCISES,
  MUSCLE_NAMES,
  type DemoExercise,
} from "./exerciseDemoData";
import paintbrushIcon from "../assets/noun-paintbrush-1082011.svg";

const SHOCKWAVE_STORAGE_KEY = "male-body-shockwave-config-v2";

type ShockwaveStoredPreferences = {
  config?: Partial<ClickShockwaveConfig>;
  grayOnly?: boolean;
  previewProgress?: number;
  exerciseWaveSecondaryColorMix?: number;
  exerciseWaveColorMode?: ExerciseWaveColorMode;
};

const CLICK_SHOCKWAVE_SLIDERS = [
  // { key: "pressScale", label: "Press scale", min: 0.2, max: 1.2, step: 0.01 },
  { key: "peakScale", label: "", min: 0.7, max: 3, step: 0.01 },
] as const;

const DELAY_SLIDERS = [
  { key: "maxDelay", label: "Start delay", min: 0, max: 2000, step: 10 },
  { key: "endDelay", label: "End delay", min: 0, max: 2000, step: 10 },
] as const;

const DURATION_SLIDER = {
  key: "duration",
  label: "",
  min: 50,
  max: 3000,
  step: 10,
} as const;

const MinMaxIcon = ({ label }: { label: string }) => (
  <span className="text-[11px] font-semibold tabular-nums">{label}</span>
);

const MUSCLE_SHORT_NAMES: Record<number, string> = {
  1: "Chest",
  2: "Chest",
  3: "Triceps",
  4: "Delts",
  5: "Delts",
  6: "Biceps",
  7: "Lats",
  8: "Delts",
  9: "Forearms",
  10: "Abs",
  11: "Obliques",
  12: "Hamstrings",
  13: "Quads",
  14: "Glutes",
  15: "Traps",
  16: "Calves",
  17: "Back",
};

const formatMuscleList = (muscleIds: string[]) => {
  const names = muscleIds
    .map((muscleId) => MUSCLE_SHORT_NAMES[Number(muscleId)] ?? "")
    .filter(Boolean);

  if (names.length <= 2) return names.join(" and ");

  return `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
};

function ExerciseAddButton({
  label,
  onClick,
}: {
  label: string;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      className="flex shrink-0 items-center justify-center rounded-full bg-white px-3 py-1.5 shadow-[0_1px_2px_rgba(17,17,17,0.04)] transition-[background-color,box-shadow,transform] duration-200 ease-out group-hover:shadow-[0_2px_6px_rgba(17,17,17,0.08)] hover:bg-[#fafafa] active:scale-95"
    >
      <svg
        viewBox="0 0 16 16"
        fill="none"
        aria-hidden="true"
        className="size-3.5 transition-transform duration-200 ease-out group-hover:scale-110"
      >
        <path
          d="M8 3.5v9M3.5 8h9"
          stroke="#7ca245"
          strokeWidth="1.75"
          strokeLinecap="round"
        />
      </svg>
    </button>
  );
}

function ExerciseSetBadge({
  count,
  exerciseName,
  onClick,
}: {
  count: number;
  exerciseName: string;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={`Remove ${exerciseName} records`}
      title={`Remove ${exerciseName} records`}
      className="flex h-[26px] min-w-[38px] shrink-0 items-center justify-center rounded-full border border-white bg-white px-2 text-xs font-semibold leading-none text-[#4d632d] shadow-[0_1px_2px_rgba(17,17,17,0.04)] transition-[background-color,box-shadow,transform] duration-200 ease-out group-hover:border-[#f0f0f0] group-hover:shadow-[0_2px_6px_rgba(17,17,17,0.08)] hover:bg-[#f5f5f5] active:scale-95"
    >
      {count}x
    </button>
  );
}

const getShockwaveSliderIcons = (
  key:
    | (typeof CLICK_SHOCKWAVE_SLIDERS)[number]["key"]
    | typeof DURATION_SLIDER.key,
) => {
  if (key === "peakScale") {
    return {
      leftIcon: <SmallCircleIcon />,
      rightIcon: <LargeCircleIcon />,
    };
  }

  if (key === "duration") {
    return {
      leftIcon: <FastSpeedIcon />,
      rightIcon: <SlowSpeedIcon />,
    };
  }

  return {
    leftIcon: <MinMaxIcon label="−" />,
    rightIcon: <MinMaxIcon label="+" />,
  };
};

function ControlSlider({
  title,
  hideIcons = false,
  ...sliderProps
}: { title: string; hideIcons?: boolean } & LiquidSliderProps) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      {title ? (
        <div className="text-sm font-medium leading-[18px] text-[#111]">
          {title}
        </div>
      ) : null}
      <LiquidSlider hideIcons={hideIcons} {...sliderProps} />
    </div>
  );
}

const CUSTOM_EASE_SLIDERS = [
  { index: 0, label: "x1", min: 0, max: 1, step: 0.01 },
  { index: 1, label: "y1", min: -2, max: 3, step: 0.01 },
  { index: 2, label: "x2", min: 0, max: 1, step: 0.01 },
  { index: 3, label: "y2", min: -2, max: 3, step: 0.01 },
] as const;

function BezierCurveEditor({
  value,
  onChange,
}: {
  value: [number, number, number, number];
  onChange: (value: [number, number, number, number]) => void;
}) {
  const svgRef = useRef<SVGSVGElement>(null);
  const width = 150;
  const height = 120;
  const padding = 16;
  const yMin = -2;
  const yMax = 3;
  const innerWidth = width - padding * 2;
  const innerHeight = height - padding * 2;

  const toPoint = (x: number, y: number) => ({
    x: padding + x * innerWidth,
    y: padding + (1 - (y - yMin) / (yMax - yMin)) * innerHeight,
  });
  const fromPoint = (clientX: number, clientY: number) => {
    const rect = svgRef.current?.getBoundingClientRect();
    if (!rect) return null;

    const x = Math.min(
      1,
      Math.max(0, (clientX - rect.left - padding) / innerWidth),
    );
    const y =
      yMax - ((clientY - rect.top - padding) / innerHeight) * (yMax - yMin);

    return {
      x,
      y: Math.min(yMax, Math.max(yMin, y)),
    };
  };

  const start = toPoint(0, 0);
  const end = toPoint(1, 1);
  const controlA = toPoint(value[0], value[1]);
  const controlB = toPoint(value[2], value[3]);
  const path = `M ${start.x} ${start.y} C ${controlA.x} ${controlA.y}, ${controlB.x} ${controlB.y}, ${end.x} ${end.y}`;

  const handlePointerDown =
    (handle: 0 | 1) => (event: React.PointerEvent<SVGCircleElement>) => {
      event.currentTarget.setPointerCapture(event.pointerId);

      const update = (clientX: number, clientY: number) => {
        const next = fromPoint(clientX, clientY);
        if (!next) return;

        const customEase = [...value] as [number, number, number, number];
        customEase[handle === 0 ? 0 : 2] = Number(next.x.toFixed(2));
        customEase[handle === 0 ? 1 : 3] = Number(next.y.toFixed(2));
        onChange(customEase);
      };

      update(event.clientX, event.clientY);

      const handlePointerMove = (moveEvent: PointerEvent) => {
        update(moveEvent.clientX, moveEvent.clientY);
      };
      const handlePointerUp = () => {
        window.removeEventListener("pointermove", handlePointerMove);
        window.removeEventListener("pointerup", handlePointerUp);
      };

      window.addEventListener("pointermove", handlePointerMove);
      window.addEventListener("pointerup", handlePointerUp);
    };

  return (
    <svg
      ref={svgRef}
      viewBox={`0 0 ${width} ${height}`}
      className="h-auto w-full rounded-xl border border-[#111]/10 bg-white"
      aria-label="Custom easing curve"
    >
      <line
        x1={padding}
        x2={padding}
        y1={padding}
        y2={height - padding}
        stroke="#111"
        strokeDasharray="4 4"
        strokeOpacity="0.12"
      />
      <line
        x1={width - padding}
        x2={width - padding}
        y1={padding}
        y2={height - padding}
        stroke="#111"
        strokeDasharray="4 4"
        strokeOpacity="0.12"
      />
      <line
        x1={start.x}
        x2={controlA.x}
        y1={start.y}
        y2={controlA.y}
        stroke="#111"
        strokeOpacity="0.22"
      />
      <line
        x1={end.x}
        x2={controlB.x}
        y1={end.y}
        y2={controlB.y}
        stroke="#111"
        strokeOpacity="0.22"
      />
      <path d={path} fill="none" stroke="#2563eb" strokeWidth="2" />
      <circle cx={start.x} cy={start.y} r="4" fill="#2563eb" />
      <circle cx={end.x} cy={end.y} r="4" fill="#2563eb" />
      <circle
        cx={controlA.x}
        cy={controlA.y}
        r="6"
        fill="#fff"
        stroke="#f97316"
        strokeWidth="2"
        className="cursor-grab active:cursor-grabbing"
        onPointerDown={handlePointerDown(0)}
      />
      <circle
        cx={controlB.x}
        cy={controlB.y}
        r="6"
        fill="#fff"
        stroke="#2563eb"
        strokeWidth="2"
        className="cursor-grab active:cursor-grabbing"
        onPointerDown={handlePointerDown(1)}
      />
    </svg>
  );
}

const normalizeClickShockwaveConfig = (
  config: Partial<ClickShockwaveConfig> = {},
): ClickShockwaveConfig => {
  const customEase = Array.isArray(config.customEase)
    ? (config.customEase.slice(0, 4).map(Number) as [
        number,
        number,
        number,
        number,
      ])
    : DEFAULT_CLICK_SHOCKWAVE_CONFIG.customEase;

  return {
    ...DEFAULT_CLICK_SHOCKWAVE_CONFIG,
    ...config,
    spreadReach:
      config.spreadReach === "all" || config.spreadReach === "local"
        ? config.spreadReach
        : DEFAULT_CLICK_SHOCKWAVE_CONFIG.spreadReach,
    palette:
      config.palette && config.palette in SHOCKWAVE_PALETTES
        ? config.palette
        : DEFAULT_CLICK_SHOCKWAVE_CONFIG.palette,
    customEase:
      customEase.length === 4
        ? customEase
        : DEFAULT_CLICK_SHOCKWAVE_CONFIG.customEase,
  };
};

const DEFAULT_EXERCISE_WAVE_SECONDARY_COLOR_MIX = 10;

const EXERCISE_WAVE_COLOR_MODE_OPTIONS: {
  value: ExerciseWaveColorMode;
  label: string;
}[] = [
  { value: "neutral", label: "Neutral" },
  { value: "workout", label: "Workout" },
];

const getDefaultShockwavePreferences =
  (): Required<ShockwaveStoredPreferences> => ({
    config: DEFAULT_CLICK_SHOCKWAVE_CONFIG,
    grayOnly: false,
    previewProgress: 0,
    exerciseWaveSecondaryColorMix: DEFAULT_EXERCISE_WAVE_SECONDARY_COLOR_MIX,
    exerciseWaveColorMode: "neutral",
  });

const loadShockwavePreferencesFromStorage =
  (): Required<ShockwaveStoredPreferences> => {
    const defaults = getDefaultShockwavePreferences();

    if (typeof window === "undefined") return defaults;

    try {
      const raw = window.localStorage.getItem(SHOCKWAVE_STORAGE_KEY);
      if (!raw) return defaults;

      const parsed: unknown = JSON.parse(raw);
      if (!parsed || typeof parsed !== "object") return defaults;

      const preferences = parsed as ShockwaveStoredPreferences;
      return {
        config: normalizeClickShockwaveConfig(preferences.config),
        grayOnly: Boolean(preferences.grayOnly),
        previewProgress:
          typeof preferences.previewProgress === "number"
            ? Math.min(1, Math.max(0, preferences.previewProgress))
            : 0,
        exerciseWaveSecondaryColorMix:
          typeof preferences.exerciseWaveSecondaryColorMix === "number"
            ? Math.min(
                100,
                Math.max(0, preferences.exerciseWaveSecondaryColorMix),
              )
            : DEFAULT_EXERCISE_WAVE_SECONDARY_COLOR_MIX,
        exerciseWaveColorMode:
          preferences.exerciseWaveColorMode === "neutral" ||
          preferences.exerciseWaveColorMode === "workout"
            ? preferences.exerciseWaveColorMode
            : "neutral",
      };
    } catch {
      return defaults;
    }
  };

const saveShockwavePreferencesToStorage = (
  preferences: Required<ShockwaveStoredPreferences>,
) => {
  if (typeof window === "undefined") return;

  try {
    window.localStorage.setItem(
      SHOCKWAVE_STORAGE_KEY,
      JSON.stringify(preferences),
    );
  } catch {
    // Ignore quota errors and private browsing restrictions.
  }
};

const WORK_LEVEL_COLORS: Record<MuscleWorkLevel, string> = {
  0: "#d8ddda",
  1: "#f3d85f",
  2: "#b9e66e",
  3: "#54c45f",
  4: "#15803d",
};

const CATEGORY_COLORS: Record<string, string> = {
  Push: "#fb923c",
  Pull: "#38bdf8",
  Legs: "#a78bfa",
  Arms: "#f472b6",
  Core: "#4ade80",
  "Full Body": "#facc15",
};

function ExercisePanel({
  setCounts,
  sessionWorkLevels,
  onAddExercise,
  onRemoveExercise,
  onClearSession,
  className = "",
  align = "center",
  variant = "popover",
}: {
  setCounts: Record<string, number>;
  sessionWorkLevels: Record<number, MuscleWorkLevel>;
  onAddExercise: (exercise: DemoExercise) => void;
  onRemoveExercise?: (exercise: DemoExercise) => void;
  onClearSession: () => void;
  className?: string;
  align?: "center" | "right";
  variant?: "popover" | "column";
}) {
  const [isExpanded, setIsExpanded] = useState(false);
  const rootRef = useRef<HTMLDivElement>(null);
  const totalSets = Object.values(setCounts).reduce(
    (sum, count) => sum + count,
    0,
  );

  useEffect(() => {
    if (!isExpanded) return;

    const handlePointerDown = (event: MouseEvent) => {
      if (rootRef.current && !rootRef.current.contains(event.target as Node)) {
        setIsExpanded(false);
      }
    };
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") setIsExpanded(false);
    };

    document.addEventListener("mousedown", handlePointerDown);
    document.addEventListener("keydown", handleKeyDown);

    return () => {
      document.removeEventListener("mousedown", handlePointerDown);
      document.removeEventListener("keydown", handleKeyDown);
    };
  }, [isExpanded]);

  if (variant === "column") {
    return (
      <div
        className={["flex h-full min-h-0 w-full flex-col gap-2", className]
          .filter(Boolean)
          .join(" ")}
      >
        <div className="flex shrink-0 items-center justify-between px-1.5 sm:px-[7px]">
          <h3 className="font-heading text-[19px] font-bold leading-[24px] text-black">
            Exercises
          </h3>
          <button
            type="button"
            onClick={onClearSession}
            disabled={totalSets === 0}
            aria-hidden={totalSets === 0}
            tabIndex={totalSets === 0 ? -1 : 0}
            className={[
              "flex h-8 shrink-0 items-center justify-center rounded-full bg-white px-3.5 text-xs font-semibold leading-4 text-[#111] transition-[background-color,transform,visibility] duration-150 hover:bg-[#f5f5f5] active:scale-[0.98] disabled:pointer-events-none",
              totalSets === 0 ? "invisible" : "",
            ].join(" ")}
          >
            Reset
          </button>
        </div>

        <div className="flex min-h-0 flex-1 overflow-hidden rounded-[21px] bg-white">
          <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain rounded-[21px] p-2 [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
            <ul className="flex flex-col gap-[5px]">
              {DEMO_EXERCISES.map((exercise) => {
                const setCount = setCounts[exercise.id] ?? 0;

                return (
                  <li key={exercise.id}>
                    <div className="group flex items-start gap-3 overflow-hidden rounded-xl bg-[#f5f5f5] px-3 py-2.5 transition-[background-color,box-shadow] duration-200 ease-out hover:bg-[#e8e8e8] hover:shadow-[0_4px_14px_rgba(17,17,17,0.08)]">
                      {setCount > 0 ? (
                        <ExerciseSetBadge
                          count={setCount}
                          exerciseName={exercise.name}
                          onClick={() => onRemoveExercise?.(exercise)}
                        />
                      ) : (
                        <ExerciseAddButton
                          label={`Add ${exercise.name}`}
                          onClick={() => onAddExercise(exercise)}
                        />
                      )}
                      <button
                        type="button"
                        onClick={() => onAddExercise(exercise)}
                        className="flex min-w-0 flex-1 flex-col gap-0.5 text-left transition-transform duration-150 active:scale-[0.99]"
                      >
                        <span className="text-sm font-semibold leading-[15.6px] tracking-[-0.14px] text-black">
                          {exercise.name}
                        </span>
                        <span className="text-[11px] font-medium leading-[16.5px] text-black/55">
                          {formatMuscleList(Object.keys(exercise.muscles))}
                        </span>
                      </button>
                    </div>
                  </li>
                );
              })}
            </ul>
          </div>
        </div>
      </div>
    );
  }

  return (
    <div
      ref={rootRef}
      className={[
        "relative z-[90] flex flex-col pt-3",
        align === "right" ? "w-auto items-end" : "w-full items-center",
        className,
      ]
        .filter(Boolean)
        .join(" ")}
    >
      <div
        className="w-fit rounded-full border border-white/70 bg-white/85 shadow-[0_10px_30px_rgba(17,17,17,0.1)] backdrop-blur-[22px] backdrop-saturate-175"
        onPointerEnter={(event) =>
          setLiquidGlassPointerVars(
            event.currentTarget,
            event.clientX,
            event.clientY,
          )
        }
        onPointerMove={(event) =>
          setLiquidGlassPointerVars(
            event.currentTarget,
            event.clientX,
            event.clientY,
          )
        }
        onPointerLeave={(event) =>
          resetLiquidGlassPointerVars(event.currentTarget)
        }
      >
        <button
          type="button"
          onClick={() => setIsExpanded((open) => !open)}
          aria-expanded={isExpanded}
          aria-haspopup="true"
          className="relative z-[2] flex min-h-11 items-center justify-center gap-2 px-4 py-2.5 transition-transform duration-150 active:scale-[0.99]"
        >
          <span className="text-[0.82rem] font-semibold leading-none text-black">
            Exercises
          </span>
          <svg
            viewBox="0 0 16 16"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.75"
            className={[
              "size-3.5 shrink-0 text-black/45 transition-transform duration-200 ease-out",
              isExpanded ? "rotate-90" : "",
            ].join(" ")}
            aria-hidden="true"
          >
            <path
              d="M6 4l4 4-4 4"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
          {totalSets > 0 && (
            <span className="shrink-0 rounded-full bg-[#111111]/5 px-2 py-1 text-[0.68rem] font-medium leading-none tabular-nums text-black/50">
              {totalSets} sets
            </span>
          )}
        </button>
      </div>

      <div
        className={[
          align === "right"
            ? "absolute right-0 top-full z-[95] mt-3 w-[min(calc(100vw-1.5rem),64rem)] transition-[opacity,transform] duration-200 ease-[cubic-bezier(0.23,1,0.32,1)]"
            : "absolute left-1/2 top-full z-[95] mt-3 w-[min(calc(100vw-1.5rem),64rem)] -translate-x-1/2 transition-[opacity,transform] duration-200 ease-[cubic-bezier(0.23,1,0.32,1)]",
          isExpanded
            ? "pointer-events-auto translate-y-0 scale-100 opacity-100"
            : "pointer-events-none -translate-y-1 scale-[0.98] opacity-0",
        ].join(" ")}
        aria-hidden={!isExpanded}
      >
        <div
          className="overflow-hidden rounded-[1.65rem] border border-white/70 bg-white/80 shadow-[0_22px_70px_rgba(17,17,17,0.2)] backdrop-blur-[30px] backdrop-saturate-200"
          onPointerEnter={(event) =>
            setLiquidGlassPointerVars(
              event.currentTarget,
              event.clientX,
              event.clientY,
            )
          }
          onPointerMove={(event) =>
            setLiquidGlassPointerVars(
              event.currentTarget,
              event.clientX,
              event.clientY,
            )
          }
          onPointerLeave={(event) =>
            resetLiquidGlassPointerVars(event.currentTarget)
          }
        >
          <div className="relative z-[2] flex items-center justify-between gap-4 border-b border-[#111111]/8 px-7 pb-5 pt-6">
            <h3 className="font-heading text-[27px] font-bold leading-none text-black">
              Exercises
            </h3>
            {totalSets > 0 && (
              <button
                type="button"
                onClick={onClearSession}
                className="shrink-0 rounded-full border border-[#111111]/8 bg-[#111111]/5 px-4 py-2 text-[0.92rem] font-medium leading-none text-black/60 transition-[background-color,color,transform] duration-150 hover:bg-[#111111]/10 hover:text-black active:scale-[0.98]"
              >
                Clear session
              </button>
            )}
          </div>
          <div className="relative z-[2] overflow-x-hidden overflow-y-visible px-0 py-5">
            <ul className="flex w-full gap-3 overflow-x-auto overflow-y-hidden overscroll-x-contain px-7 pb-0.5 [-ms-overflow-style:none] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
              {DEMO_EXERCISES.map((exercise) => {
                const setCount = setCounts[exercise.id] ?? 0;
                const categoryColor =
                  CATEGORY_COLORS[exercise.category] ?? "#94a3b8";

                return (
                  <li key={exercise.id} className="shrink-0">
                    <button
                      type="button"
                      onClick={() => onAddExercise(exercise)}
                      className="group flex min-h-44 w-[13.25rem] flex-col gap-3 overflow-hidden rounded-[1.05rem] bg-[#111111]/5 px-4 py-4 text-left shadow-[inset_0_1px_0_rgba(255,255,255,0.65),0_1px_2px_rgba(17,17,17,0.05)] transition-[background-color,box-shadow,transform] duration-150 hover:bg-[#111111]/[0.07] hover:shadow-[inset_0_1px_0_rgba(255,255,255,0.75),0_2px_6px_rgba(17,17,17,0.07)] active:scale-[0.99]"
                    >
                      <span className="flex items-start justify-between gap-2">
                        <span className="min-w-0">
                          <span className="block whitespace-normal font-heading text-[1.08rem] font-bold leading-tight text-black">
                            {exercise.name}
                          </span>
                          <span
                            className="mt-3 inline-flex rounded-full px-2.5 py-1.5 text-[0.78rem] font-semibold uppercase leading-none tracking-[0.04em]"
                            style={{
                              color: categoryColor,
                              backgroundColor: `${categoryColor}18`,
                            }}
                          >
                            {exercise.category}
                          </span>
                        </span>
                        {setCount > 0 && (
                          <span className="shrink-0 rounded-full bg-black px-2.5 py-1.5 text-[0.72rem] font-semibold leading-none tabular-nums text-white">
                            ×{setCount}
                          </span>
                        )}
                      </span>
                      <span className="flex flex-wrap gap-2">
                        {Object.keys(exercise.muscles).map((muscleId) => {
                          const id = Number(muscleId);
                          const currentLevel = sessionWorkLevels[id] ?? 0;

                          return (
                            <span
                              key={muscleId}
                              className="inline-flex items-center gap-1.5 rounded-full border border-[#111111]/8 bg-white px-3 py-1.5 text-[0.88rem] font-medium leading-none text-black/60 shadow-[0_1px_2px_rgba(17,17,17,0.04)]"
                              title={MUSCLE_NAMES[id]}
                            >
                              <span
                                className="size-2 shrink-0 rounded-full"
                                style={{
                                  backgroundColor:
                                    WORK_LEVEL_COLORS[
                                      currentLevel > 0 ? currentLevel : 1
                                    ],
                                  opacity: currentLevel > 0 ? 1 : 0.45,
                                }}
                                aria-hidden="true"
                              />
                              {MUSCLE_NAMES[id]?.split(" ").pop()}
                            </span>
                          );
                        })}
                      </span>
                    </button>
                  </li>
                );
              })}
            </ul>
          </div>
        </div>
      </div>
    </div>
  );
}

function ShockwaveControls({
  value,
  exerciseWaveColorMode,
  exerciseWaveSecondaryColorMix,
  onChange,
  onExerciseWaveColorModeChange,
  onExerciseWaveSecondaryColorMixChange,
  onPlay,
  onReset,
  compact = false,
}: {
  value: ClickShockwaveConfig;
  exerciseWaveColorMode: ExerciseWaveColorMode;
  exerciseWaveSecondaryColorMix: number;
  onChange: (value: ClickShockwaveConfig) => void;
  onExerciseWaveColorModeChange: (value: ExerciseWaveColorMode) => void;
  onExerciseWaveSecondaryColorMixChange: (value: number) => void;
  onPlay: () => void;
  onReset: () => void;
  compact?: boolean;
}) {
  const [previewedEasing, setPreviewedEasing] =
    useState<ClickShockwaveEase | null>(null);
  const displayEasing = previewedEasing ?? value.easing;
  const easingIndex = Math.max(
    0,
    CLICK_SHOCKWAVE_EASING_OPTIONS.findIndex(
      (option) => option.key === value.easing,
    ),
  );
  const displayBezier = getShockwaveDisplayBezier(value, displayEasing);

  return (
    <div
      className={[
        "flex w-full shrink-0 flex-col origin-top max-sm:mt-0 max-sm:scale-100",
        compact
          ? "max-w-[349px] gap-3 max-sm:max-w-[22rem]"
          : "max-w-[349px] gap-4",
      ].join(" ")}
    >
      <style>{ANIMATION_CONTROL_STYLES}</style>

      <h2
        className={[
          "font-heading font-black leading-none tracking-[-0.025em] text-[#111]",
          compact ? "text-[26px]" : "text-[32px]",
        ].join(" ")}
      >
        Shockwave/Ripple
      </h2>

      <LiquidGlassButton onClick={onPlay} className="w-full">
        <svg
          xmlns="http://www.w3.org/2000/svg"
          fill="none"
          viewBox="0 0 10 10"
          className={`${compact ? "size-4" : "size-5"} shrink-0`}
          aria-hidden="true"
        >
          <path
            fill="currentColor"
            d="M3.3 6.9V3q0-.5.5-.5h.4l3 1.8q.4.3.4.6t-.4.6l-3 1.7-.4.1q-.5 0-.5-.5"
          />
        </svg>
        Play
      </LiquidGlassButton>

      <div className="flex flex-col gap-1">
        <div className="text-sm hidden font-medium leading-[18px] text-[#111]">
          Exercise color
        </div>
        <LiquidGlassSegmentedControl
          options={EXERCISE_WAVE_COLOR_MODE_OPTIONS}
          value={exerciseWaveColorMode}
          onChange={onExerciseWaveColorModeChange}
          ariaLabel="Exercise wave color"
          className="w-full"
          size="compact"
        />
      </div>
      {/*
      <ControlSlider
        title="Secondary mix"
        min={0}
        max={100}
        step={1}
        value={exerciseWaveSecondaryColorMix}
        label={`${exerciseWaveSecondaryColorMix}%`}
        ariaLabel="Secondary color mix"
        onChange={onExerciseWaveSecondaryColorMixChange}
        leftIcon={<LowBlurIcon />}
        rightIcon={<HighBlurIcon />}

      />*/}

      <div className="flex flex-col gap-1">
        <div className="text-sm hidden font-medium leading-[18px] text-[#111]">
          Wave color
        </div>
        <PaletteSegmentedControl
          options={CLICK_SHOCKWAVE_PALETTE_OPTIONS}
          value={value.palette}
          onChange={(palette) =>
            onChange({
              ...value,
              palette,
            })
          }
          getPaletteColors={(palette) => SHOCKWAVE_PALETTES[palette]}
        />
      </div>

      <EasingCurveSection
        displayBezier={displayBezier}
        options={CLICK_SHOCKWAVE_EASING_OPTIONS}
        selectedIndex={easingIndex}
        previewedEasingType={displayEasing}
        scrollable
        onSelect={(ease) => {
          onChange({ ...value, easing: ease });
          setPreviewedEasing(null);
        }}
        onPreview={setPreviewedEasing}
        onPreviewEnd={() => setPreviewedEasing(null)}
      />

      {value.easing === "custom" && (
        <div
          className={`flex flex-col gap-3 rounded-[17px] border border-[#111]/8 bg-[#111]/[0.03] ${compact ? "p-2.5" : "p-3"}`}
        >
          <BezierCurveEditor
            value={value.customEase}
            onChange={(customEase) =>
              onChange({
                ...value,
                customEase,
              })
            }
          />
          {CUSTOM_EASE_SLIDERS.map((slider) => (
            <ControlSlider
              key={slider.label}
              title={`Custom ${slider.label}`}
              min={slider.min}
              max={slider.max}
              step={slider.step}
              value={value.customEase[slider.index]}
              label={value.customEase[slider.index].toFixed(2)}
              ariaLabel={`Custom ease ${slider.label}`}
              onChange={(next) => {
                const customEase = [...value.customEase] as [
                  number,
                  number,
                  number,
                  number,
                ];
                customEase[slider.index] = next;
                onChange({
                  ...value,
                  customEase,
                });
              }}
              leftIcon={<MinMaxIcon label={String(slider.min)} />}
              rightIcon={<MinMaxIcon label={String(slider.max)} />}
            />
          ))}
        </div>
      )}

      <div className="flex flex-col gap-1">
        {CLICK_SHOCKWAVE_SLIDERS.map((slider) => {
          const sliderIcons = getShockwaveSliderIcons(slider.key);

          return (
            <div key={slider.key} className="flex flex-col gap-2">
              <ControlSlider
                title={slider.label}
                min={slider.min}
                max={slider.max}
                step={slider.step}
                value={value[slider.key]}
                label={value[slider.key].toFixed(slider.step < 1 ? 2 : 0)}
                ariaLabel={slider.label || slider.key}
                onChange={(next) =>
                  onChange({
                    ...value,
                    [slider.key]: next,
                  })
                }
                leftIcon={sliderIcons.leftIcon}
                rightIcon={sliderIcons.rightIcon}
              />
            </div>
          );
        })}

        <div className="grid grid-cols-2 gap-2">
          {DELAY_SLIDERS.map((slider) => (
            <ControlSlider
              key={slider.key}
              hideIcons
              title={slider.label}
              min={slider.min}
              max={slider.max}
              step={slider.step}
              value={value[slider.key]}
              label={value[slider.key].toFixed(0)}
              ariaLabel={slider.label}
              onChange={(next) =>
                onChange({
                  ...value,
                  [slider.key]: next,
                })
              }
            />
          ))}
        </div>

        <ControlSlider
          title={DURATION_SLIDER.label}
          min={DURATION_SLIDER.min}
          max={DURATION_SLIDER.max}
          step={DURATION_SLIDER.step}
          value={value[DURATION_SLIDER.key]}
          label={value[DURATION_SLIDER.key].toFixed(0)}
          ariaLabel={DURATION_SLIDER.key}
          onChange={(next) =>
            onChange({
              ...value,
              [DURATION_SLIDER.key]: next,
            })
          }
          leftIcon={getShockwaveSliderIcons(DURATION_SLIDER.key).leftIcon}
          rightIcon={getShockwaveSliderIcons(DURATION_SLIDER.key).rightIcon}
        />
      </div>

      <LiquidGlassButton onClick={onReset} className="w-full">
        Reset defaults
      </LiquidGlassButton>
    </div>
  );
}

type MaleBodyBlockProps = {
  showControls?: boolean;
  enablePhysics?: boolean;
  className?: string;
  title?: string;
  titleId?: string;
};

export default function MaleBodyBlock({
  showControls = true,
  enablePhysics = true,
  className = "",
  title,
  titleId,
}: MaleBodyBlockProps) {
  const [showSettings, setShowSettings] = useState(false);
  const [hoveredMuscle, setHoveredMuscle] = useState<number | null>(null);
  const [physicsConfig, setPhysicsConfig] = useState(
    DEFAULT_MUSCLE_PHYSICS_CONFIG,
  );
  const [shockwavePreferences, setShockwavePreferences] = useState(
    getDefaultShockwavePreferences,
  );
  const preferencesHydratedRef = useRef(false);
  const controlsRef = useRef<HTMLDivElement>(null);
  const [controlsHeight, setControlsHeight] = useState<number | undefined>();
  const [replayNonce, setReplayNonce] = useState(0);
  const [replayOriginMuscleId, setReplayOriginMuscleId] = useState<
    number | null
  >(null);
  const [replayHighlightMuscleIds, setReplayHighlightMuscleIds] = useState<
    number[]
  >([]);
  const [preWaveWorkLevels, setPreWaveWorkLevels] = useState<
    Record<number, MuscleWorkLevel>
  >({});
  const [waveActivationNonce, setWaveActivationNonce] = useState(0);
  const [sessionWorkLevels, setSessionWorkLevels] = useState<
    Record<number, MuscleWorkLevel>
  >({});
  const [exerciseSetCounts, setExerciseSetCounts] = useState<
    Record<string, number>
  >({});
  const bodyStageHeight =
    controlsHeight != null ? Math.min(controlsHeight, 560) : undefined;
  const {
    config: clickShockwaveConfig,
    exerciseWaveColorMode,
    exerciseWaveSecondaryColorMix,
  } = shockwavePreferences;

  useEffect(() => {
    setPhysicsConfig(loadMusclePhysicsConfigFromStorage());
    setShockwavePreferences(loadShockwavePreferencesFromStorage());
    preferencesHydratedRef.current = true;
  }, []);

  useEffect(() => {
    if (!preferencesHydratedRef.current) return;
    saveMusclePhysicsConfigToStorage(physicsConfig);
  }, [physicsConfig]);

  useEffect(() => {
    if (!preferencesHydratedRef.current) return;
    saveShockwavePreferencesToStorage(shockwavePreferences);
  }, [shockwavePreferences]);

  useEffect(() => {
    if (!showControls || enablePhysics) {
      setControlsHeight(undefined);
      return;
    }

    const node = controlsRef.current;
    if (!node) return;

    const observer = new ResizeObserver((entries) => {
      const height = entries[0]?.contentRect.height;
      if (height > 0) {
        setControlsHeight(height);
      }
    });

    observer.observe(node);
    setControlsHeight(node.getBoundingClientRect().height);

    return () => observer.disconnect();
  }, [showControls, enablePhysics]);

  const handlePhysicsChange = (next: typeof physicsConfig) => {
    setPhysicsConfig(normalizeMusclePhysicsConfig(next));
  };

  const handlePhysicsReset = () => {
    setPhysicsConfig(DEFAULT_MUSCLE_PHYSICS_CONFIG);
  };

  const handleShockwaveConfigChange = (config: ClickShockwaveConfig) => {
    setShockwavePreferences((current) => ({
      ...current,
      config: normalizeClickShockwaveConfig(config),
    }));
    setReplayNonce((nonce) => nonce + 1);
  };

  const handleExerciseWaveSecondaryColorMixChange = (next: number) => {
    setShockwavePreferences((current) => ({
      ...current,
      exerciseWaveSecondaryColorMix: Math.min(100, Math.max(0, next)),
    }));
    setReplayNonce((nonce) => nonce + 1);
  };

  const handleExerciseWaveColorModeChange = (next: ExerciseWaveColorMode) => {
    setShockwavePreferences((current) => ({
      ...current,
      exerciseWaveColorMode: next,
    }));
    setReplayNonce((nonce) => nonce + 1);
  };

  const handleShockwavePlay = () => {
    setReplayNonce((nonce) => nonce + 1);
  };

  const handleShockwaveReset = () => {
    setShockwavePreferences({
      config: DEFAULT_CLICK_SHOCKWAVE_CONFIG,
      grayOnly: false,
      previewProgress: 0,
      exerciseWaveSecondaryColorMix: DEFAULT_EXERCISE_WAVE_SECONDARY_COLOR_MIX,
      exerciseWaveColorMode: "neutral",
    });
    setReplayNonce((nonce) => nonce + 1);
  };

  const handleAddExercise = (exercise: DemoExercise) => {
    setPreWaveWorkLevels(sessionWorkLevels);
    setSessionWorkLevels((current) =>
      accumulateExerciseWork(current, exercise),
    );
    setExerciseSetCounts((current) => ({
      ...current,
      [exercise.id]: (current[exercise.id] ?? 0) + 1,
    }));
    setReplayOriginMuscleId(exercise.originMuscleId);
    setReplayHighlightMuscleIds(
      Object.keys(exercise.muscles).map((muscleId) => Number(muscleId)),
    );
    setWaveActivationNonce((nonce) => nonce + 1);
    setReplayNonce((nonce) => nonce + 1);
  };

  const handleRemoveExercise = (exercise: DemoExercise) => {
    const setCount = exerciseSetCounts[exercise.id] ?? 0;
    if (setCount <= 0) return;

    setPreWaveWorkLevels(sessionWorkLevels);
    setSessionWorkLevels((current) => {
      const next = { ...current };

      for (const [muscleId, decrement] of Object.entries(exercise.muscles)) {
        const id = Number(muscleId);
        const currentLevel = next[id] ?? 0;
        const nextLevel = Math.max(0, currentLevel - decrement * setCount);

        if (nextLevel === 0) {
          delete next[id];
        } else {
          next[id] = nextLevel as MuscleWorkLevel;
        }
      }

      return next;
    });
    setExerciseSetCounts((current) => {
      const next = { ...current };
      delete next[exercise.id];
      return next;
    });
    setReplayOriginMuscleId(null);
    setReplayHighlightMuscleIds(
      Object.keys(exercise.muscles).map((muscleId) => Number(muscleId)),
    );
    setWaveActivationNonce((nonce) => nonce + 1);
  };

  const handleClearSession = () => {
    setSessionWorkLevels({});
    setExerciseSetCounts({});
    setReplayOriginMuscleId(null);
    setReplayHighlightMuscleIds([]);
    setPreWaveWorkLevels({});
  };

  return (
    <div className={className}>
      {title ? (
        <div className="relative mb-7 flex min-h-9 items-center justify-center gap-3">
          <h2
            id={titleId}
            className="font-heading text-center text-[clamp(1.45rem,3vw,2rem)] font-black leading-none tracking-[-0.035em] text-[#111]"
          >
            {title}
          </h2>
          {showControls && !showSettings ? (
            <LiquidGlassButton
              onClick={() => setShowSettings(true)}
              aria-label="Customize muscle demo"
              size="compact"
              className="!size-8 !px-0"
            >
              <img
                src={paintbrushIcon.src}
                alt=""
                className="size-[14px]"
                aria-hidden="true"
              />
            </LiquidGlassButton>
          ) : null}
        </div>
      ) : null}

      <div
        className={[
          showSettings
            ? "mx-auto grid w-full max-w-[90rem] grid-cols-1 items-stretch justify-center gap-6 overflow-visible px-0 sm:px-4 lg:grid-cols-[minmax(22rem,24rem)_minmax(30rem,36rem)_minmax(22rem,24rem)] lg:gap-x-4 lg:gap-y-6"
            : "mx-auto grid w-full max-w-[90rem] grid-cols-1 items-stretch justify-center gap-6 overflow-visible px-0 sm:px-4 lg:grid-cols-[minmax(30rem,36rem)_minmax(22rem,24rem)] lg:gap-x-4 lg:gap-y-6",
        ].join(" ")}
      >
      {showControls &&
        (enablePhysics ? (
          showSettings ? (
            <div className="w-full self-start">
              <button
                type="button"
                onClick={() => setShowSettings(false)}
                className="mb-3 rounded-full bg-white px-3.5 py-2 text-xs font-semibold text-[#111] shadow-[0_8px_24px_rgba(17,17,17,0.08)] transition-[background-color,transform] duration-150 hover:bg-[#f5f5f5] active:scale-[0.98]"
              >
                Hide settings
              </button>
              <MusclePhysicsControls
                value={physicsConfig}
                onChange={handlePhysicsChange}
                onReset={handlePhysicsReset}
              />
            </div>
          ) : null
        ) : (
          showSettings ? (
            <div ref={controlsRef} className="w-full self-start">
              <button
                type="button"
                onClick={() => setShowSettings(false)}
                className="mb-3 rounded-full bg-white px-3.5 py-2 text-xs font-semibold text-[#111] shadow-[0_8px_24px_rgba(17,17,17,0.08)] transition-[background-color,transform] duration-150 hover:bg-[#f5f5f5] active:scale-[0.98]"
              >
                Hide settings
              </button>
              <ShockwaveControls
                value={clickShockwaveConfig}
                exerciseWaveColorMode={exerciseWaveColorMode}
                exerciseWaveSecondaryColorMix={exerciseWaveSecondaryColorMix}
                onChange={handleShockwaveConfigChange}
                onExerciseWaveColorModeChange={handleExerciseWaveColorModeChange}
                onExerciseWaveSecondaryColorMixChange={
                  handleExerciseWaveSecondaryColorMixChange
                }
                onPlay={handleShockwavePlay}
                onReset={handleShockwaveReset}
                compact
              />
            </div>
          ) : null
        ))}
      <div className="flex min-h-0 w-full min-w-0 flex-col items-center lg:h-[50rem]">
        <div
          className={`relative w-full shrink-0 overflow-visible ${bodyStageHeight ? "min-h-0" : ""}`}
          style={
            bodyStageHeight
              ? { height: bodyStageHeight, minHeight: 0 }
              : undefined
          }
        >
          <div
            className={`flex w-full flex-col items-center lg:h-full lg:justify-center ${bodyStageHeight ? "h-full min-h-0 overflow-hidden" : ""}`}
          >
            <MaleBody
              className={bodyStageHeight ? "h-full min-h-0" : undefined}
              stageMaxHeight={!enablePhysics ? bodyStageHeight : undefined}
              workLevels={enablePhysics ? {} : sessionWorkLevels}
              hoveredMuscle={enablePhysics ? hoveredMuscle : null}
              exerciseWaveSecondaryColorMix={
                !enablePhysics ? exerciseWaveSecondaryColorMix : undefined
              }
              exerciseWaveColorMode={
                !enablePhysics ? exerciseWaveColorMode : undefined
              }
              onMuscleClick={
                enablePhysics
                  ? undefined
                  : (muscleId) => {
                      setReplayOriginMuscleId(muscleId);
                      setReplayHighlightMuscleIds([]);
                      setPreWaveWorkLevels({});
                      setReplayNonce((nonce) => nonce + 1);
                    }
              }
              onMuscleHover={enablePhysics ? setHoveredMuscle : undefined}
              enablePhysics={enablePhysics}
              physicsConfig={physicsConfig}
              clickShockwaveConfig={clickShockwaveConfig}
              grayOnly={false}
              previewProgress={0}
              replayNonce={!enablePhysics ? replayNonce : 0}
              replayOriginMuscleId={
                !enablePhysics ? replayOriginMuscleId : null
              }
              replayHighlightMuscleIds={
                !enablePhysics ? replayHighlightMuscleIds : []
              }
              preWaveWorkLevels={!enablePhysics ? preWaveWorkLevels : {}}
              waveActivationNonce={!enablePhysics ? waveActivationNonce : 0}
            />
          </div>
        </div>
      </div>
      {!enablePhysics && (
        <div
          className="h-full w-full min-w-0 self-start lg:h-[50rem] lg:max-w-[349px] lg:justify-self-end"
          style={
            controlsHeight
              ? { height: controlsHeight, minHeight: 0 }
              : undefined
          }
        >
          <ExercisePanel
            variant="column"
            setCounts={exerciseSetCounts}
            sessionWorkLevels={sessionWorkLevels}
            onAddExercise={handleAddExercise}
            onRemoveExercise={handleRemoveExercise}
            onClearSession={handleClearSession}
          />
        </div>
      )}
      {showControls && !showSettings && !title && (
        <button
          type="button"
          onClick={() => setShowSettings(true)}
          className="order-last rounded-full bg-white px-4 py-2 text-sm font-semibold text-[#111] shadow-[0_8px_24px_rgba(17,17,17,0.08)] transition-[background-color,transform] duration-150 hover:bg-[#f5f5f5] active:scale-[0.98] lg:col-span-2 lg:justify-self-center"
        >
          Show settings
        </button>
      )}
      </div>
    </div>
  );
}
