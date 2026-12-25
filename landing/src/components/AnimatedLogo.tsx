import { useCallback, useEffect, useRef, useState } from "react";
import { motion, useReducedMotion } from "motion/react";

type Frame = { src: string; width: number; height: number };

const explosionModules = import.meta.glob<{ default: Frame }>(
  "../assets/explostion3/logo_*.webp",
  { eager: true },
);

function frameNumberFromPath(path: string): number {
  const match = path.match(/logo_(\d+)\.webp$/);
  if (!match) return 0;
  const raw = Number.parseInt(match[1], 10);
  return raw >= 10000 ? raw - 10000 : raw;
}

function buildFrameMap(
  modules: Record<string, { default: Frame }>,
): Map<number, Frame> {
  const map = new Map<number, Frame>();
  for (const [path, mod] of Object.entries(modules)) {
    const num = frameNumberFromPath(path);
    if (num > 0) map.set(num, mod.default);
  }
  return map;
}

const FRAME_MAP = buildFrameMap(explosionModules);

const FRAME_IDLE = 15;
const FRAME_PREVIEW_START = 15;
const FRAME_PREVIEW_END = 35;
const FRAME_HOLD_START = 40;
const FRAME_HOLD_END = 100;

const PREVIEW_FRAME_MS = 34;
const PREVIEW_FRAME_MS_MIN = 16;
const PREVIEW_CYCLES_MAX = 4;
const HOLD_BRIDGE_MS = 1000;
const HOLD_FRAME_MS = 8;
const HOVER_SCALE = 1.06;
const HOLD_SCALE = 1.22;

type Phase = "idle" | "preview" | "finishing" | "bridge" | "hold";

type Controller = {
  phase: Phase;
  frameNum: number;
  previewCycle: number;
  isHovered: boolean;
  timerId: ReturnType<typeof setTimeout> | null;
};

function previewFrameMs(cycle: number): number {
  if (cycle <= 1) return PREVIEW_FRAME_MS;
  const t = (cycle - 1) / (PREVIEW_CYCLES_MAX - 1);
  return Math.round(
    PREVIEW_FRAME_MS - (PREVIEW_FRAME_MS - PREVIEW_FRAME_MS_MIN) * t,
  );
}

type AnimatedLogoProps = {
  className?: string;
};

function getFrame(frameNum: number): Frame | undefined {
  return FRAME_MAP.get(frameNum);
}

export default function AnimatedLogo({ className = "" }: AnimatedLogoProps) {
  const shouldReduceMotion = useReducedMotion();
  const rootRef = useRef<HTMLSpanElement>(null);
  const controllerRef = useRef<Controller>({
    phase: "idle",
    frameNum: FRAME_IDLE,
    previewCycle: 1,
    isHovered: false,
    timerId: null,
  });

  const [frameNum, setFrameNum] = useState(FRAME_IDLE);
  const [phase, setPhase] = useState<Phase>("idle");
  const [scale, setScale] = useState(1);

  const activeFrame = getFrame(frameNum) ?? getFrame(FRAME_IDLE)!;

  const setAnimPhase = useCallback((next: Phase) => {
    controllerRef.current.phase = next;
    setPhase(next);
  }, []);

  const showFrame = useCallback((num: number) => {
    controllerRef.current.frameNum = num;
    setFrameNum(num);
  }, []);

  const clearTimer = useCallback(() => {
    const c = controllerRef.current;
    if (c.timerId !== null) {
      clearTimeout(c.timerId);
      c.timerId = null;
    }
  }, []);

  const settleIdle = useCallback(() => {
    setAnimPhase("idle");
    showFrame(FRAME_IDLE);
    setScale(1);
  }, [setAnimPhase, showFrame]);

  const reset = useCallback(() => {
    clearTimer();
    const c = controllerRef.current;
    c.isHovered = false;
    c.previewCycle = 1;
    settleIdle();
  }, [clearTimer, settleIdle]);

  const schedule = useCallback(
    (fn: () => void, ms: number) => {
      clearTimer();
      controllerRef.current.timerId = setTimeout(fn, ms);
    },
    [clearTimer],
  );

  const startHold = useCallback(() => {
    const c = controllerRef.current;
    if (!c.isHovered || c.phase === "hold") return;
    setAnimPhase("hold");
    showFrame(FRAME_HOLD_START);
    setScale(HOLD_SCALE);
  }, [setAnimPhase, showFrame]);

  const tick = useCallback(() => {
    const c = controllerRef.current;

    if (c.phase === "preview" || c.phase === "finishing") {
      if (c.frameNum < FRAME_PREVIEW_END) {
        showFrame(c.frameNum + 1);
        schedule(tick, previewFrameMs(c.previewCycle));
        return;
      }

      if (!c.isHovered) {
        settleIdle();
        return;
      }

      if (c.previewCycle === 1) {
        showFrame(FRAME_PREVIEW_END);
        setAnimPhase("bridge");
        schedule(() => {
          const current = controllerRef.current;
          if (!current.isHovered) {
            settleIdle();
            return;
          }
          const next = controllerRef.current;
          next.previewCycle = 2;
          setAnimPhase("preview");
          showFrame(FRAME_PREVIEW_START);
          schedule(tick, previewFrameMs(2));
        }, HOLD_BRIDGE_MS);
        return;
      }

      if (c.previewCycle < PREVIEW_CYCLES_MAX) {
        const nextCycle = c.previewCycle + 1;
        c.previewCycle = nextCycle;
        setAnimPhase("preview");
        showFrame(FRAME_PREVIEW_START);
        schedule(tick, previewFrameMs(nextCycle));
        return;
      }

      startHold();
      schedule(tick, HOLD_FRAME_MS);
      return;
    }

    if (c.phase === "hold") {
      if (!c.isHovered) {
        settleIdle();
        return;
      }

      const next = c.frameNum + 1;
      if (next <= FRAME_HOLD_END && getFrame(next)) {
        showFrame(next);
        schedule(tick, HOLD_FRAME_MS);
      }
    }
  }, [schedule, setAnimPhase, settleIdle, showFrame, startHold]);

  const startHover = useCallback(() => {
    if (shouldReduceMotion) {
      showFrame(FRAME_IDLE);
      setScale(HOVER_SCALE);
      return;
    }

    const c = controllerRef.current;
    c.isHovered = true;

    if (c.phase === "finishing") {
      return;
    }

    clearTimer();
    c.previewCycle = 1;
    setAnimPhase("preview");
    showFrame(FRAME_PREVIEW_START);
    setScale(HOVER_SCALE);
    schedule(tick, previewFrameMs(1));
  }, [clearTimer, schedule, setAnimPhase, shouldReduceMotion, showFrame, tick]);

  const stopHover = useCallback(() => {
    const c = controllerRef.current;
    c.isHovered = false;

    if (c.phase === "preview") {
      setAnimPhase("finishing");
      return;
    }

    if (c.phase === "bridge" || c.phase === "hold") {
      settleIdle();
      clearTimer();
    }
  }, [clearTimer, setAnimPhase, settleIdle]);

  useEffect(() => {
    for (let n = FRAME_PREVIEW_START; n <= FRAME_HOLD_END; n++) {
      const frame = getFrame(n);
      if (!frame) continue;
      const img = new Image();
      img.src = frame.src;
    }
  }, []);

  useEffect(() => {
    return () => reset();
  }, [reset]);

  const scaleTransition =
    phase === "hold"
      ? { duration: 0.18, ease: [0.4, 0, 0.72, 0] as const }
      : { duration: 0.2, ease: [0.25, 0.1, 0.25, 1] as const };

  return (
    <motion.span
      ref={rootRef}
      className={`inline-flex shrink-0 ${className}`}
      onPointerEnter={startHover}
      onPointerLeave={stopHover}
      animate={{ scale }}
      transition={scaleTransition}
      aria-hidden
    >
      <img
        src={activeFrame.src}
        alt=""
        className="h-32 w-auto"
        width={activeFrame.width}
        height={activeFrame.height}
        decoding="async"
      />
    </motion.span>
  );
}
