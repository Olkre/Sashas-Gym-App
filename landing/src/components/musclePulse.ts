import { animate, type AnimationPlaybackControls } from "motion/react";
import {
  getPulseMuscleLayers,
  getSettleWaveMuscleLayers,
  type PulseLayer,
  type SettleWaveLayer,
} from "./muscleConnections";
import {
  formatMuscleTransform,
  ZERO_MUSCLE_TRANSFORM,
  type MuscleTransform,
} from "./muscleTransforms";

type PulseConfig = {
  scale: number;
  color: string;
  delay: number;
  duration: number;
  keyframes: readonly number[];
  ease: readonly [number, number, number, number];
};

const PULSE_BY_LAYER: Record<PulseLayer, PulseConfig> = {
  0: {
    scale: 1.16,
    color: "#16a34a",
    delay: 0,
    duration: 0.46,
    keyframes: [1, 1.16, 1],
    ease: [0.22, 1, 0.36, 1],
  },
  1: {
    scale: 1.09,
    color: "#84cc16",
    delay: 0.08,
    duration: 0.4,
    keyframes: [1, 1.09, 1],
    ease: [0.22, 1, 0.36, 1],
  },
  2: {
    scale: 1.045,
    color: "#facc15",
    delay: 0.16,
    duration: 0.36,
    keyframes: [1, 1.045, 1],
    ease: [0.22, 1, 0.36, 1],
  },
};

const SETTLE_WAVE_BY_LAYER: Record<SettleWaveLayer, PulseConfig> = {
  0: {
    scale: 1.08,
    color: "#22c55e",
    delay: 0,
    duration: 0.5,
    keyframes: [1, 1.08, 0.99, 1],
    ease: [0.28, 1.2, 0.42, 1],
  },
  1: {
    scale: 1.055,
    color: "#a3e635",
    delay: 0.05,
    duration: 0.46,
    keyframes: [1, 1.055, 0.993, 1],
    ease: [0.28, 1.15, 0.42, 1],
  },
  2: {
    scale: 1.032,
    color: "#fde047",
    delay: 0.1,
    duration: 0.42,
    keyframes: [1, 1.032, 0.996, 1],
    ease: [0.28, 1.1, 0.44, 1],
  },
  3: {
    scale: 1.018,
    color: "#fef08a",
    delay: 0.15,
    duration: 0.38,
    keyframes: [1, 1.018, 0.998, 1],
    ease: [0.28, 1.05, 0.46, 1],
  },
  4: {
    scale: 1.01,
    color: "#dcfce7",
    delay: 0.2,
    duration: 0.34,
    keyframes: [1, 1.01, 1],
    ease: [0.22, 1, 0.36, 1],
  },
};

export type MusclePulseController = {
  bindRoot: (node: HTMLDivElement | null) => void;
  setPathTransformGetter: (
    getter: (pathKey: string) => MuscleTransform,
  ) => void;
  refreshPath: (pathKey: string) => void;
  refreshAll: () => void;
  triggerPulse: (originMuscleId: number, originPathKey: string) => void;
  triggerSettleWave: (originMuscleId: number, originPathKey: string) => void;
  stopAll: () => void;
};

export function createMusclePulseController(): MusclePulseController {
  let root: HTMLDivElement | null = null;
  let getPathTransform: (pathKey: string) => MuscleTransform = () =>
    ZERO_MUSCLE_TRANSFORM;
  const pulseScales = new Map<string, number>();
  const pulseColors = new Map<string, string>();
  const pulseAnimations = new Map<string, AnimationPlaybackControls>();

  const applyPathKey = (pathKey: string) => {
    if (!root) return;

    const base = getPathTransform(pathKey);
    const scale = pulseScales.get(pathKey) ?? 1;
    const cssTransform = formatMuscleTransform(base, scale);

    root
      .querySelectorAll<SVGPathElement>(`path[data-path-key="${pathKey}"]`)
      .forEach((path) => {
        path.style.transform = cssTransform;
        path.style.fill = pulseColors.get(pathKey) ?? "";
      });
  };

  const stopPulse = (pathKey: string) => {
    pulseAnimations.get(pathKey)?.stop();
    pulseAnimations.delete(pathKey);
    pulseScales.delete(pathKey);
    pulseColors.delete(pathKey);
  };

  const stopAllPulses = () => {
    for (const pathKey of [...pulseAnimations.keys()]) {
      stopPulse(pathKey);
    }
  };

  const pulsePathWithConfig = (pathKey: string, config: PulseConfig) => {
    stopPulse(pathKey);

    const pulseScale = { value: 1 };
    const colorFlash = { value: 0 };
    const animation = animate(pulseScale, [...config.keyframes], {
      duration: config.duration,
      delay: config.delay,
      ease: config.ease,
      onUpdate: () => {
        pulseScales.set(pathKey, pulseScale.value);
        applyPathKey(pathKey);
      },
      onComplete: () => {
        pulseAnimations.delete(pathKey);
        pulseScales.delete(pathKey);
        applyPathKey(pathKey);
      },
    });

    pulseAnimations.set(pathKey, animation);

    animate(colorFlash, [0, 1, 0], {
      duration: config.duration,
      delay: config.delay,
      ease: config.ease,
      onUpdate: () => {
        if (colorFlash.value > 0.02) {
          pulseColors.set(pathKey, config.color);
        } else {
          pulseColors.delete(pathKey);
        }
        applyPathKey(pathKey);
      },
      onComplete: () => {
        pulseColors.delete(pathKey);
        applyPathKey(pathKey);
      },
    });
  };

  const pulsePath = (pathKey: string, layer: PulseLayer) => {
    pulsePathWithConfig(pathKey, PULSE_BY_LAYER[layer]);
  };

  const propagateWave = (
    originPathKey: string,
    layers: Map<number, PulseLayer | SettleWaveLayer>,
    byLayer: Record<number, PulseConfig>,
    extraPathDelay = 0,
  ) => {
    if (!root) return;

    pulsePathWithConfig(originPathKey, byLayer[0]);

    root.querySelectorAll<SVGPathElement>("path[data-muscle-id]").forEach(
      (path) => {
        const muscleId = Number(path.dataset.muscleId);
        const pathKey = path.dataset.pathKey;
        if (!pathKey || Number.isNaN(muscleId)) return;

        const layer = layers.get(muscleId);
        if (layer === undefined) return;
        if (pathKey === originPathKey) return;

        const config = byLayer[layer];
        if (!config) return;

        const stagger =
          pathKey === originPathKey ? 0 : extraPathDelay;
        pulsePathWithConfig(pathKey, {
          ...config,
          delay: config.delay + stagger,
        });
      },
    );
  };

  return {
    bindRoot(node) {
      root = node;
    },
    setPathTransformGetter(getter) {
      getPathTransform = getter;
    },
    refreshPath: applyPathKey,
    refreshAll() {
      if (!root) return;
      root
        .querySelectorAll<SVGPathElement>("path[data-path-key]")
        .forEach((path) => {
          const pathKey = path.dataset.pathKey;
          if (pathKey) applyPathKey(pathKey);
        });
    },
    triggerPulse(originMuscleId, originPathKey) {
      if (!root) return;
      const layers = getPulseMuscleLayers(originMuscleId);
      propagateWave(originPathKey, layers, PULSE_BY_LAYER);
    },
    triggerSettleWave(originMuscleId, originPathKey) {
      if (!root) return;
      const layers = getSettleWaveMuscleLayers(originMuscleId, 3);
      propagateWave(originPathKey, layers, SETTLE_WAVE_BY_LAYER, 0.01);
    },
    stopAll() {
      stopAllPulses();
      if (!root) return;
      root
        .querySelectorAll<SVGPathElement>("path[data-path-key]")
        .forEach((path) => {
          const pathKey = path.dataset.pathKey;
          if (pathKey) applyPathKey(pathKey);
        });
    },
  };
}
