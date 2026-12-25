import {
  type FormEvent,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";

import MaleBody, {
  CLICK_SHOCKWAVE_EASING_OPTIONS,
  type ClickShockwaveEase,
  type ClickShockwaveConfig,
  type MuscleWorkLevel,
} from "./MaleBody";

type MuscleRole = "primary" | "secondary" | "stabilizer";

type MuscleEstimate = {
  id: number;
  name: string;
  role: MuscleRole;
  activation: number;
  reason: string;
};

type ExerciseAnalysis = {
  exercise: string;
  summary: string;
  confidence: "high" | "medium" | "low";
  muscles: MuscleEstimate[];
};

type RequestState = "idle" | "loading" | "success" | "error";
type LoadingMode = "scan" | "breathing" | "blush" | "shimmer" | "fog" | "ripple" | "glints";

const LOADING_MODES: ReadonlyArray<{ id: LoadingMode; label: string; shortLabel: string }> = [
  { id: "scan", label: "Activation scan", shortLabel: "Scan" },
  { id: "breathing", label: "Breathing map", shortLabel: "Breathe" },
  { id: "blush", label: "Muscle blush", shortLabel: "Blush" },
  { id: "shimmer", label: "Liquid shimmer", shortLabel: "Shimmer" },
  { id: "fog", label: "Heatmap fog", shortLabel: "Fog" },
  { id: "ripple", label: "Center ripple", shortLabel: "Ripple" },
  { id: "glints", label: "Thinking glints", shortLabel: "Glints" },
];

type ConvexEstimate = {
  activations: Array<{ muscleGroupId: string; activationPercent: number }>;
  diagnostic?: string;
};

type ConvexActionResponse = {
  status: "success" | "error";
  value?: ConvexEstimate;
  errorMessage?: string;
};

const ESTIMATOR_RIPPLE_CONFIG: ClickShockwaveConfig = {
  pressScale: 0.94,
  peakScale: 1.22,
  spread: 430,
  spreadReach: "all",
  maxDelay: 1300,
  endDelay: 1500,
  duration: 550,
  easing: "smooth",
  customEase: [0.4, 0, 0.2, 1],
  palette: "Lime",
  color: "#ADE859",
};

const DEFAULT_RIPPLE_LOOP_INTERVAL = 2100;
const MIN_RIPPLE_LOOP_INTERVAL = 1400;
const MAX_RIPPLE_LOOP_INTERVAL = 3200;
const DEFAULT_RIPPLE_SPEED = 1;
const DEFAULT_RIPPLE_PEAK_SCALE = ESTIMATOR_RIPPLE_CONFIG.peakScale;
const DEFAULT_RIPPLE_COLOR = ESTIMATOR_RIPPLE_CONFIG.color ?? "#ADE859";

const EMPTY_MUSCLE_IDS: number[] = [];
const EMPTY_WORK_LEVELS: Record<number, MuscleWorkLevel> = {};

const EXAMPLES = ["Barbell back squat", "Pull-up"];

const CONVEX_URL = import.meta.env.VITE_CONVEX_URL.replace(/\/$/, "");

const MUSCLE_NAMES: Record<number, string> = {
  1: "Lower Chest",
  2: "Upper Chest",
  3: "Triceps",
  4: "Front Delts",
  5: "Side Delts",
  6: "Biceps",
  7: "Lats",
  8: "Rear Delts",
  9: "Forearms",
  10: "Abs",
  11: "Obliques",
  12: "Hamstrings",
  13: "Quadriceps",
  14: "Glutes",
  15: "Traps",
  16: "Calves",
  17: "Lower Back",
};

const roleForActivation = (activation: number): MuscleRole =>
  activation >= 75 ? "primary" : activation >= 45 ? "secondary" : "stabilizer";

const reasonForRole = (role: MuscleRole) =>
  role === "primary"
    ? "Primary mover in the exercise pattern."
    : role === "secondary"
      ? "Assists the primary movement."
      : "Helps stabilize the movement.";

const createFakeMuscle = (
  id: number,
  name: string,
  role: MuscleRole,
  activation: number,
): MuscleEstimate => ({ id, name, role, activation, reason: reasonForRole(role) });

const FAKE_ANALYSIS: ExerciseAnalysis = {
  exercise: "Barbell back squat",
  summary: "Quadriceps and Glutes lead this movement, with supporting groups shown below.",
  confidence: "medium",
  muscles: [
    createFakeMuscle(13, "Quadriceps", "primary", 85),
    createFakeMuscle(14, "Glutes", "primary", 75),
    createFakeMuscle(12, "Hamstrings", "secondary", 70),
    createFakeMuscle(17, "Lower Back", "secondary", 55),
    createFakeMuscle(10, "Abs", "secondary", 45),
    createFakeMuscle(11, "Obliques", "stabilizer", 35),
    createFakeMuscle(9, "Forearms", "stabilizer", 30),
    createFakeMuscle(15, "Traps", "stabilizer", 25),
  ],
};

const FAKE_REQUEST_DELAY = 3600;

const workLevelForActivation = (activation: number): MuscleWorkLevel =>
  activation >= 85 ? 4 : activation >= 70 ? 3 : activation >= 45 ? 2 : 1;

const ESTIMATOR_WORK_COLORS: Record<MuscleWorkLevel, string> = {
  0: "#d8ddda",
  1: "#b9e66e",
  2: "#83d466",
  3: "#54c45f",
  4: "#15803d",
};

const getEstimatorWorkColor = (level: MuscleWorkLevel) =>
  ESTIMATOR_WORK_COLORS[level];

type ExerciseMuscleEstimatorProps = {
  showAnimationControls?: boolean;
};

export default function ExerciseMuscleEstimator({
  showAnimationControls = true,
}: ExerciseMuscleEstimatorProps) {
  const [exercise, setExercise] = useState("");
  const [state, setState] = useState<RequestState>("idle");
  const [analysis, setAnalysis] = useState<ExerciseAnalysis | null>(null);
  const [error, setError] = useState("");
  const [showToolSettings, setShowToolSettings] = useState(false);
  const [loadingMode, setLoadingMode] = useState<LoadingMode>("scan");
  const [completionKey, setCompletionKey] = useState(0);
  const [rippleNonce, setRippleNonce] = useState(0);
  const [rippleLoopInterval, setRippleLoopInterval] = useState(
    DEFAULT_RIPPLE_LOOP_INTERVAL,
  );
  const [rippleSpeed, setRippleSpeed] = useState(DEFAULT_RIPPLE_SPEED);
  const [ripplePeakScale, setRipplePeakScale] = useState(
    DEFAULT_RIPPLE_PEAK_SCALE,
  );
  const [rippleColor, setRippleColor] = useState(DEFAULT_RIPPLE_COLOR);
  const [rippleEasing, setRippleEasing] = useState<ClickShockwaveEase>(
    ESTIMATOR_RIPPLE_CONFIG.easing,
  );
  const [waveActivationNonce, setWaveActivationNonce] = useState(0);
  const abortRef = useRef<AbortController | null>(null);
  const fakeTimeoutRef = useRef<number | null>(null);

  const mappedMuscleIds = useMemo(
    () => analysis?.muscles.map((muscle) => muscle.id) ?? [],
    [analysis],
  );
  const workLevels = useMemo(
    () => Object.fromEntries(
      analysis?.muscles.map((muscle) => [
        muscle.id,
        workLevelForActivation(muscle.activation),
      ]) ?? [],
    ) as Record<number, MuscleWorkLevel>,
    [analysis],
  );
  const muscleColors = useMemo(
    () => Object.fromEntries(
      analysis?.muscles.map((muscle) => [
        muscle.id,
        getEstimatorWorkColor(workLevelForActivation(muscle.activation)),
      ]) ?? [],
    ) as Record<number, string>,
    [analysis],
  );
  const preWaveWorkLevels = useMemo(
    () => Object.fromEntries(mappedMuscleIds.map((muscleId) => [muscleId, 0])) as Record<
      number,
      MuscleWorkLevel
    >,
    [mappedMuscleIds],
  );
  const rippleConfig = useMemo<ClickShockwaveConfig>(
    () => ({
      ...ESTIMATOR_RIPPLE_CONFIG,
      easing: rippleEasing,
      peakScale: ripplePeakScale,
      color: rippleColor,
      maxDelay: Math.round(ESTIMATOR_RIPPLE_CONFIG.maxDelay / rippleSpeed),
      endDelay: Math.round(ESTIMATOR_RIPPLE_CONFIG.endDelay / rippleSpeed),
      duration: Math.round(ESTIMATOR_RIPPLE_CONFIG.duration / rippleSpeed),
    }),
    [rippleColor, rippleEasing, ripplePeakScale, rippleSpeed],
  );

  useEffect(() => {
    return () => {
      abortRef.current?.abort();
      if (fakeTimeoutRef.current !== null) {
        window.clearTimeout(fakeTimeoutRef.current);
      }
    };
  }, []);

  useEffect(() => {
    if (state !== "loading" || loadingMode !== "ripple") return;

    setRippleNonce((nonce) => nonce + 1);
    const intervalId = window.setInterval(() => {
      setRippleNonce((nonce) => nonce + 1);
    }, rippleLoopInterval);

    return () => window.clearInterval(intervalId);
  }, [loadingMode, rippleLoopInterval, state]);

  const clearFakeTimeout = () => {
    if (fakeTimeoutRef.current === null) return;
    window.clearTimeout(fakeTimeoutRef.current);
    fakeTimeoutRef.current = null;
  };

  const startLoadingPreview = () => {
    abortRef.current?.abort();
    abortRef.current = null;
    clearFakeTimeout();
    setExercise(FAKE_ANALYSIS.exercise);
    setAnalysis(null);
    setError("");
    setState("loading");
  };

  const revealAnalysis = (result: ExerciseAnalysis) => {
    clearFakeTimeout();
    setExercise(result.exercise);
    setAnalysis(result);
    setError("");
    setState("success");
    setCompletionKey((key) => key + 1);
    setWaveActivationNonce((nonce) => nonce + 1);
    setRippleNonce((nonce) => nonce + 1);
  };

  const runFakeAnalysis = () => {
    startLoadingPreview();
    fakeTimeoutRef.current = window.setTimeout(() => {
      fakeTimeoutRef.current = null;
      revealAnalysis(FAKE_ANALYSIS);
    }, FAKE_REQUEST_DELAY);
  };

  const revealFakeAnalysis = () => {
    abortRef.current?.abort();
    abortRef.current = null;
    revealAnalysis(FAKE_ANALYSIS);
  };

  const runAnalysis = async (name: string) => {
    const trimmed = name.trim();
    if (trimmed.length < 2) {
      setError("Enter an exercise name first.");
      setState("error");
      return;
    }

    clearFakeTimeout();
    abortRef.current?.abort();
    const controller = new AbortController();
    abortRef.current = controller;
    setExercise(trimmed);
    setState("loading");
    setAnalysis(null);
    setError("");

    try {
      const response = await fetch(`${CONVEX_URL}/api/action`, {
        method: "POST",
        signal: controller.signal,
        headers: {
          "Content-Type": "application/json",
          "Convex-Client": "gym-landing",
        },
        body: JSON.stringify({
          path: "exerciseEstimation:estimateLandingMuscles",
          format: "convex_encoded_json",
          args: [{ name: trimmed }],
        }),
      });
      const payload = await response.json() as ConvexActionResponse;

      if (!response.ok || payload.status !== "success" || !payload.value) {
        throw new Error(payload.errorMessage || "Could not analyze that exercise.");
      }
      if (payload.value.diagnostic) throw new Error(payload.value.diagnostic);

      const muscles = payload.value.activations
        .flatMap((item): MuscleEstimate[] => {
          const id = Number(item.muscleGroupId);
          const name = MUSCLE_NAMES[id];
          if (!name || !Number.isFinite(item.activationPercent)) return [];

          const activation = Math.min(100, Math.max(1, Math.round(item.activationPercent)));
          const role = roleForActivation(activation);
          return [{ id, name, role, activation, reason: reasonForRole(role) }];
        })
        .sort((a, b) => b.activation - a.activation);

      if (muscles.length === 0) throw new Error("No meaningful muscle groups were returned.");

      const leaders = muscles.slice(0, 2).map((muscle) => muscle.name).join(" and ");
      const result: ExerciseAnalysis = {
        exercise: trimmed,
        summary: `${leaders} lead this movement, with supporting groups shown below.`,
        confidence: "medium",
        muscles,
      };

      abortRef.current = null;
      revealAnalysis(result);
    } catch (requestError) {
      if (requestError instanceof Error && requestError.name === "AbortError") return;
      setError(requestError instanceof Error ? requestError.message : "Could not analyze that exercise.");
      setState("error");
    }
  };

  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    void runAnalysis(exercise);
  };

  return (
    <section className="exercise-estimator" aria-labelledby="exercise-estimator-title">
      <style>{`
        .exercise-estimator {
          --estimator-fg: #111111;
          --estimator-muted: rgba(17, 17, 17, 0.5);
          --estimator-line: rgba(17, 17, 17, 0.08);
          --estimator-green: #15803d;
          --estimator-heading: "SF Pro Rounded", ui-rounded, "Nunito", ui-sans-serif, system-ui, sans-serif;
          --ease-out: cubic-bezier(0.23, 1, 0.32, 1);
          display: grid;
          grid-template-columns: minmax(250px, 0.42fr) minmax(0, 1fr);
          align-items: start;
          gap: clamp(28px, 4vw, 64px);
          color: var(--estimator-fg);
        }

        .estimator-sidebar {
          min-width: 0;
          padding: clamp(18px, 2.4vw, 34px) 0;
        }

        .estimator-header {
          display: flex;
          flex-direction: column;
          align-items: flex-start;
          text-align: left;
        }

        .estimator-main {
          min-width: 0;
          overflow: hidden;
          border-radius: 48px;
          background: #fff;
        }

        .estimator-main-content {
          padding: clamp(26px, 3vw, 40px);
        }

        .estimator-header h2 {
          max-width: 10ch;
          margin: 0;
          color: #111;
          font-family: var(--estimator-heading);
          font-size: clamp(2rem, 3.25vw, 2.7rem);
          font-weight: 900;
          line-height: 0.98;
          letter-spacing: -0.045em;
        }

        .estimator-intro {
          max-width: 27rem;
          margin: 16px 0 0;
          color: var(--estimator-muted);
          font-size: 13.333px;
          font-weight: 500;
          line-height: 1.5;
        }

        .estimator-form { position: relative; }
        .estimator-label {
          display: block;
          margin-bottom: 9px;
          color: rgba(17, 17, 17, 0.72);
          font-size: 12px;
          font-weight: 650;
        }

        .estimator-input-row {
          display: flex;
          gap: 8px;
          padding: 6px;
          border: 1px solid rgba(17, 17, 17, 0.08);
          border-radius: 15px;
          background: #f5f5f5;
          transition: border-color 180ms var(--ease-out), box-shadow 180ms var(--ease-out), background 180ms var(--ease-out);
        }

        .estimator-input-row:focus-within {
          border-color: rgba(17, 17, 17, 0.22);
          background: #fff;
          box-shadow: 0 0 0 4px rgba(17, 17, 17, 0.05);
        }

        .estimator-input {
          min-width: 0;
          flex: 1;
          border: 0;
          outline: 0;
          padding: 0 10px;
          background: transparent;
          color: var(--estimator-fg);
          font: inherit;
          font-size: 15px;
        }

        .estimator-input::placeholder { color: #8b958e; }

        .estimator-submit {
          min-width: 108px;
          border: 0;
          border-radius: 12px;
          padding: 12px 16px;
          background: #111;
          color: white;
          font: inherit;
          font-size: 14px;
          font-weight: 650;
          cursor: pointer;
          box-shadow: 0 6px 16px rgba(17, 17, 17, 0.12);
          transition: transform 140ms var(--ease-out), background 180ms var(--ease-out), opacity 180ms var(--ease-out);
        }

        .estimator-submit:active { transform: scale(0.97); }
        .estimator-submit:disabled { cursor: wait; opacity: 0.72; }

        .estimator-examples {
          display: flex;
          flex-wrap: wrap;
          gap: 7px;
          margin-top: 12px;
        }

        .estimator-example {
          border: 1px solid var(--estimator-line);
          border-radius: 999px;
          padding: 7px 10px;
          background: transparent;
          background: #fff;
          color: rgba(17, 17, 17, 0.5);
          font: inherit;
          font-size: 12px;
          cursor: pointer;
          transition: transform 140ms var(--ease-out), border-color 180ms var(--ease-out), color 180ms var(--ease-out), background 180ms var(--ease-out);
        }

        .estimator-example:active { transform: scale(0.97); }

        .estimator-submit:focus-visible,
        .estimator-example:focus-visible,
        .estimator-test-button:focus-visible {
          outline: 2px solid #111;
          outline-offset: 2px;
        }

        .estimator-test-controls {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          gap: 6px;
          margin-top: 32px;
          padding-top: 20px;
          border-top: 1px solid var(--estimator-line);
        }

        .estimator-test-label {
          width: 100%;
          margin-bottom: 2px;
          margin-right: 2px;
          color: rgba(17, 17, 17, 0.42);
          font-size: 9px;
          font-weight: 750;
          letter-spacing: 0.09em;
          text-transform: uppercase;
        }

        .estimator-test-button {
          border: 1px solid rgba(17, 17, 17, 0.07);
          border-radius: 999px;
          padding: 6px 9px;
          background: #f5f5f5;
          color: rgba(17, 17, 17, 0.68);
          font: inherit;
          font-size: 10px;
          font-weight: 650;
          cursor: pointer;
          transition: transform 140ms var(--ease-out), border-color 180ms var(--ease-out), background 180ms var(--ease-out), color 180ms var(--ease-out);
        }

        .estimator-test-button:active { transform: scale(0.97); }
        .estimator-test-button[aria-pressed="true"] {
          border-color: #111;
          background: #111;
          color: #fff;
        }

        .estimator-settings-toggle {
          display: inline-flex;
          align-items: center;
          gap: 5px;
        }

        .estimator-settings-toggle svg {
          width: 11px;
          height: 11px;
          transition: transform 180ms var(--ease-out);
        }

        .estimator-settings-toggle[aria-expanded="true"] svg {
          transform: rotate(180deg);
        }

        .estimator-tool-panel {
          display: grid;
          gap: 8px;
          width: 100%;
          margin-top: 5px;
          padding: 12px;
          border: 1px solid rgba(17, 17, 17, 0.06);
          border-radius: 17px;
          background: rgba(17, 17, 17, 0.03);
        }

        .estimator-tuning-control {
          display: grid;
          grid-template-columns: 84px minmax(92px, 1fr) 42px;
          align-items: center;
          gap: 8px;
          width: 100%;
          margin-top: 3px;
        }

        .estimator-tuning-label,
        .estimator-tuning-value {
          color: rgba(17, 17, 17, 0.54);
          font-size: 10px;
          font-weight: 650;
        }

        .estimator-tuning-value {
          text-align: right;
          font-variant-numeric: tabular-nums;
        }

        .estimator-tuning-slider {
          width: 100%;
          height: 18px;
          margin: 0;
          accent-color: #111;
          cursor: ew-resize;
        }

        .estimator-tuning-color {
          grid-column: 2;
          width: 30px;
          height: 30px;
          border: 1px solid rgba(17, 17, 17, 0.12);
          border-radius: 9px;
          padding: 3px;
          background: #fff;
          cursor: pointer;
        }

        .estimator-tuning-color::-webkit-color-swatch-wrapper { padding: 0; }
        .estimator-tuning-color::-webkit-color-swatch { border: 0; border-radius: 5px; }

        .estimator-tuning-select {
          grid-column: 2 / 4;
          width: 100%;
          min-height: 30px;
          border: 1px solid rgba(17, 17, 17, 0.09);
          border-radius: 9px;
          outline: 0;
          padding: 5px 28px 5px 9px;
          background: #fff;
          color: rgba(17, 17, 17, 0.72);
          font: inherit;
          font-size: 10px;
          font-weight: 650;
          cursor: pointer;
          transition: border-color 180ms var(--ease-out), box-shadow 180ms var(--ease-out), background 180ms var(--ease-out);
        }

        .estimator-tuning-select:focus-visible {
          border-color: rgba(17, 17, 17, 0.26);
          background: #fff;
          box-shadow: 0 0 0 3px rgba(17, 17, 17, 0.05);
        }

        @media (hover: hover) and (pointer: fine) {
          .estimator-submit:hover { background: #292929; }
          .estimator-example:hover { border-color: rgba(17,17,17,0.14); background: #f5f5f5; color: #111; }
          .estimator-test-button:hover { border-color: rgba(17,17,17,0.12); background: #ececec; color: #111; }
        }

        .estimator-response {
          min-height: 54px;
          margin-top: 24px;
          padding-top: 24px;
          border-top: 1px solid var(--estimator-line);
        }

        .estimator-idle {
          display: flex;
          gap: 11px;
          align-items: flex-start;
          margin: 0;
          color: rgba(17, 17, 17, 0.46);
          font-size: 13px;
          line-height: 1.55;
        }

        .estimator-idle svg { flex: 0 0 auto; margin-top: 2px; }

        .estimator-status-row {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 12px;
          margin-bottom: 14px;
        }

        .estimator-result-title {
          margin: 0;
          font-family: var(--estimator-heading);
          font-size: 21px;
          font-weight: 900;
          line-height: 1.1;
          letter-spacing: -0.035em;
        }

        .estimator-confidence {
          flex: 0 0 auto;
          padding: 6px 9px;
          border-radius: 999px;
          background: #f0f0f0;
          color: rgba(17, 17, 17, 0.54);
          font-size: 10px;
          font-weight: 750;
          letter-spacing: 0.08em;
          text-transform: uppercase;
        }

        .estimator-summary {
          margin: 0 0 16px;
          color: var(--estimator-muted);
          font-size: 13px;
          line-height: 1.5;
        }

        .estimator-muscles {
          display: grid;
          gap: 7px;
          margin: 0;
          padding: 0;
          list-style: none;
        }

        .estimator-muscle {
          display: grid;
          grid-template-columns: 10px minmax(100px, 0.75fr) minmax(90px, 1fr) auto;
          align-items: center;
          gap: 9px;
          min-width: 0;
          padding: 8px 10px;
          border-radius: 11px;
          background: #f5f5f5;
          animation: estimatorResultIn 240ms var(--ease-out) both;
          animation-delay: calc(var(--result-index) * 45ms);
        }

        .estimator-muscle-dot { width: 8px; height: 8px; border-radius: 999px; background: var(--role-color); }
        .estimator-muscle-name { overflow: hidden; font-size: 12px; font-weight: 650; text-overflow: ellipsis; white-space: nowrap; }
        .estimator-muscle-bar { height: 5px; overflow: hidden; border-radius: 999px; background: #dedfdd; }
        .estimator-muscle-bar span { display: block; width: var(--activation); height: 100%; border-radius: inherit; background: var(--role-color); transform-origin: left; animation: estimatorBarIn 280ms var(--ease-out) both; animation-delay: calc(90ms + var(--result-index) * 45ms); }
        .estimator-muscle-value { color: rgba(17, 17, 17, 0.46); font-size: 11px; font-variant-numeric: tabular-nums; }

        .estimator-loading-copy { display: flex; align-items: center; gap: 10px; margin: 0; color: rgba(17, 17, 17, 0.58); font-size: 13px; }
        .estimator-loading-dot { width: 8px; height: 8px; border-radius: 999px; background: #2da454; animation: estimatorDot 900ms ease-in-out infinite; }
        .estimator-error { margin: 0; color: #a03d32; font-size: 13px; line-height: 1.55; }
        .estimator-disclaimer { margin: 0; padding-top: 22px; color: rgba(17, 17, 17, 0.38); font-size: 11px; line-height: 1.5; }

        .estimator-visual {
          position: relative;
          display: grid;
          place-items: center;
          min-height: 460px;
          overflow: hidden;
          border-bottom: 1px solid var(--estimator-line);
          background:
            radial-gradient(circle at 50% 42%, rgba(84, 196, 95, 0.1), transparent 29%),
            #fff;
        }

        .estimator-body-wrap {
          position: relative;
          z-index: 2;
          width: min(88%, 560px);
          height: 390px;
        }

        .estimator-body-wrap > div,
        .estimator-body-wrap > div > div {
          height: 100%;
          min-height: 0;
        }

        .estimator-body-wrap .bodymap-views {
          min-height: 0;
          padding-top: 0;
        }

        .estimator-body-wrap.ai-loading-stage { isolation: isolate; }
        .estimator-body-wrap.ai-loading-stage .estimator-ai-loading-body { position: relative; z-index: 2; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="scan"] .estimator-ai-loading-body,
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="ripple"] .estimator-ai-loading-body {
          animation: aiEstimatorBreathe 2.8s ease-in-out infinite;
          transform-origin: 50% 35%;
        }

        @keyframes aiEstimatorBreathe { 0%, 100% { transform: scale(1); } 50% { transform: scale(1.012); } }
        @keyframes aiEstimatorPathBreathe {
          0%, 100% { transform: scale(0.985); opacity: 0.68; }
          45%, 55% { transform: scale(1.075); opacity: 1; }
        }
        @keyframes aiEstimatorScan { 0% { transform: translateY(-115%); opacity: 0; } 12%, 88% { opacity: 0.86; } 100% { transform: translateY(115%); opacity: 0; } }
        @keyframes aiEstimatorBlush {
          0%, 100% { fill: #d8ddda; filter: none; }
          42% { fill: #efb8bd; filter: drop-shadow(0 0 8px rgba(239,184,189,0.3)); }
          60% { fill: #cdb7e9; filter: drop-shadow(0 0 7px rgba(205,183,233,0.22)); }
        }
        @keyframes aiEstimatorShimmer { 0% { transform: translateX(-125%) rotate(8deg); opacity: 0; } 18% { opacity: 0.38; } 52% { opacity: 0.2; } 100% { transform: translateX(125%) rotate(8deg); opacity: 0; } }
        @keyframes aiEstimatorFog { 0%, 100% { transform: translate3d(-4%,2%,0) scale(1); } 50% { transform: translate3d(4%,-3%,0) scale(1.08); } }
        @keyframes aiEstimatorGlint { 0%, 100% { opacity: 0; transform: translate3d(0,10px,0) scale(0.7); } 35%, 65% { opacity: 0.9; transform: translate3d(0,0,0) scale(1); } }

        .ai-estimator-scan-line { position: absolute; z-index: 3; left: 12%; right: 12%; top: 3%; height: 22%; border-radius: 999px; background: linear-gradient(180deg, transparent, rgba(246,168,163,0.72), rgba(201,183,233,0.5), transparent); filter: blur(10px); mix-blend-mode: multiply; animation: aiEstimatorScan 2.1s cubic-bezier(0.77,0,0.175,1) infinite; pointer-events: none; }
        .ai-estimator-scan-glow { position: absolute; z-index: 1; inset: 8% 18%; border-radius: 50%; background: radial-gradient(ellipse, rgba(244,183,183,0.22), transparent 66%); filter: blur(18px); animation: aiEstimatorBreathe 2.1s ease-in-out infinite; pointer-events: none; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="1"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="6"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="12"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="16"] { animation: aiEstimatorBlush 2.4s ease-in-out infinite; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="2"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="7"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="13"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="17"] { animation: aiEstimatorBlush 2.4s ease-in-out 180ms infinite; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="3"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="8"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="14"] { animation: aiEstimatorBlush 2.4s ease-in-out 360ms infinite; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="4"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="5"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="9"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="10"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="11"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id="15"] { animation: aiEstimatorBlush 2.4s ease-in-out 540ms infinite; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id]:not([data-muscle-id="0"]) {
          transform-box: fill-box;
          transform-origin: center;
          animation: aiEstimatorPathBreathe 3.2s cubic-bezier(0.77, 0, 0.175, 1) infinite both;
        }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="1"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="2"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="7"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="10"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="11"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="15"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="17"] { animation-delay: 0ms; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="3"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="4"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="5"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="6"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="8"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="9"] { animation-delay: 80ms; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="12"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="13"],
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="14"] { animation-delay: 160ms; }
        .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id="16"] { animation-delay: 240ms; }
        .ai-estimator-shimmer { position: absolute; z-index: 3; inset: -20% 35%; background: linear-gradient(90deg, transparent, rgba(255,255,255,0.72), rgba(196,185,225,0.3), transparent); filter: blur(12px); mix-blend-mode: screen; animation: aiEstimatorShimmer 2.4s ease-in-out infinite; pointer-events: none; }
        .ai-estimator-fog { position: absolute; z-index: 1; width: 45%; aspect-ratio: 1; border-radius: 50%; filter: blur(28px); opacity: 0.38; animation: aiEstimatorFog 3.6s ease-in-out infinite; pointer-events: none; }
        .ai-estimator-fog--one { left: 10%; top: 18%; background: #efb8bd; }
        .ai-estimator-fog--two { right: 10%; top: 38%; background: #cdb7e9; animation-delay: -1.2s; }
        .ai-estimator-fog--three { left: 28%; bottom: 8%; background: #f4cfa8; animation-delay: -2.2s; }
        .ai-estimator-ripple { position: absolute; z-index: 1; left: 50%; top: 37%; width: 34%; aspect-ratio: 1; border: 1px solid rgba(222,169,185,0.34); border-radius: 50%; background: radial-gradient(circle, rgba(238,192,190,0.18), transparent 68%); animation: aiEstimatorRipple 2.6s cubic-bezier(0.2,0.9,0.25,1) infinite; pointer-events: none; }
        .ai-estimator-ripple--two { animation-delay: 850ms; }
        .ai-estimator-ripple--three { animation-delay: 1700ms; }
        @keyframes aiEstimatorRipple { 0% { opacity: 0.48; transform: translate(-50%,-50%) scale(0.18); } 70% { opacity: 0.18; } 100% { opacity: 0; transform: translate(-50%,-50%) scale(1); } }
        .ai-estimator-glint { position: absolute; z-index: 4; width: 7px; height: 7px; border-radius: 50%; background: #fff; box-shadow: 0 0 0 4px rgba(255,255,255,0.24), 0 0 18px rgba(238,174,185,0.8); animation: aiEstimatorGlint 2.2s ease-in-out infinite; pointer-events: none; }
        .ai-estimator-glint--one { left: 34%; top: 25%; }
        .ai-estimator-glint--two { left: 61%; top: 43%; animation-delay: 650ms; }
        .ai-estimator-glint--three { left: 43%; top: 69%; animation-delay: 1250ms; }

        .estimator-loading-mode { display: grid; gap: 6px; width: 100%; margin-top: 7px; padding-top: 8px; border-top: 1px solid rgba(17,17,17,0.06); }
        .estimator-loading-mode-label { display: flex; justify-content: space-between; gap: 8px; color: rgba(17,17,17,0.42); font-size: 9px; font-weight: 750; letter-spacing: 0.09em; text-transform: uppercase; }
        .estimator-loading-mode-label strong { color: rgba(17,17,17,0.62); font-size: 9px; letter-spacing: 0; text-transform: none; }
        .estimator-loading-mode-segmented { display: flex; gap: 3px; max-width: 100%; overflow-x: auto; padding: 2px; scrollbar-width: none; }
        .estimator-loading-mode-segmented::-webkit-scrollbar { display: none; }
        .estimator-loading-mode-segmented button { flex: 0 0 auto; border: 0; border-radius: 9px; padding: 6px 8px; background: transparent; color: rgba(17,17,17,0.54); font: inherit; font-size: 9px; font-weight: 700; cursor: pointer; transition: background-color 160ms ease, color 160ms ease, transform 160ms var(--ease-out); }
        .estimator-loading-mode-segmented button:hover { background: #ececec; color: #111; }
        .estimator-loading-mode-segmented button.is-active { background: #111; color: #fff; transform: translateY(-1px); }

        @keyframes estimatorDot { 0%, 100% { opacity: 0.42; transform: scale(0.82); } 50% { opacity: 1; transform: scale(1); } }
        @keyframes estimatorResultIn { from { opacity: 0; transform: translateY(6px) scale(0.98); } to { opacity: 1; transform: translateY(0) scale(1); } }
        @keyframes estimatorBarIn { from { transform: scaleX(0); } to { transform: scaleX(1); } }

        @media (max-width: 900px) {
          .exercise-estimator { grid-template-columns: 1fr; gap: 28px; }
          .estimator-sidebar { padding: 0; }
          .estimator-header h2 { max-width: 16ch; }
          .estimator-visual { min-height: 520px; }
          .estimator-body-wrap { height: 390px; }
        }

        @media (max-width: 560px) {
          .exercise-estimator { gap: 22px; }
          .estimator-main { border-radius: 36px; }
          .estimator-main-content { padding: 26px 20px; }
          .estimator-header h2 { max-width: none; font-size: 2rem; }
          .estimator-input-row { display: grid; }
          .estimator-input { min-height: 42px; }
          .estimator-submit { width: 100%; }
          .estimator-visual { min-height: 440px; }
          .estimator-body-wrap { width: min(96%, 520px); height: 330px; }
          .estimator-muscle { grid-template-columns: 9px minmax(88px, 0.85fr) 1fr auto; gap: 7px; }
          .estimator-tuning-control { grid-template-columns: 78px minmax(72px, 1fr) 42px; }
        }

        @media (prefers-reduced-motion: reduce) {
          .estimator-body-wrap.is-loading { animation: estimatorMuscleFade 1200ms ease infinite; }
          .estimator-muscle, .estimator-muscle-bar span { animation: none; }
          .ai-estimator-scan-line, .ai-estimator-scan-glow, .ai-estimator-shimmer, .ai-estimator-fog, .ai-estimator-ripple, .ai-estimator-glint,
          .estimator-body-wrap.ai-loading-stage .estimator-ai-loading-body, .estimator-body-wrap.ai-loading-stage[data-loading-mode="blush"] path[data-muscle-id], .estimator-body-wrap.ai-loading-stage[data-loading-mode="breathing"] path[data-muscle-id] { animation: none !important; }
          @keyframes estimatorMuscleFade { 0%, 100% { opacity: 0.72; } 50% { opacity: 0.9; } }
        }
      `}</style>

      <aside className="estimator-sidebar">
          <header className="estimator-header">
            <h2 id="exercise-estimator-title">See what the movement works.</h2>
            <p className="estimator-intro">
              Name an exercise and the body map will estimate its primary movers,
              secondary muscles, and stabilizers.
            </p>
          </header>

          {showAnimationControls ? <div className="estimator-test-controls" aria-label="Animation test controls">
            <span className="estimator-test-label">Animation test</span>
            <button className="estimator-test-button" type="button" onClick={runFakeAnalysis}>
              Fake call (3.6s)
            </button>
            <button
              className="estimator-test-button"
              type="button"
              aria-pressed={state === "loading"}
              onClick={startLoadingPreview}
            >
              Loading loop
            </button>
            <button className="estimator-test-button" type="button" onClick={revealFakeAnalysis}>
              Reveal result
            </button>
            <button
              className="estimator-test-button estimator-settings-toggle"
              type="button"
              aria-expanded={showToolSettings}
              aria-controls="estimator-tool-settings"
              onClick={() => setShowToolSettings((visible) => !visible)}
            >
              Tool settings
              <svg viewBox="0 0 12 12" fill="none" aria-hidden="true">
                <path d="m3 4.5 3 3 3-3" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
            </button>
            {showToolSettings ? (
              <div id="estimator-tool-settings" className="estimator-tool-panel">
                <label className="estimator-tuning-control">
                  <span className="estimator-tuning-label">Next loop</span>
                  <input
                    className="estimator-tuning-slider"
                    type="range"
                    min={MIN_RIPPLE_LOOP_INTERVAL}
                    max={MAX_RIPPLE_LOOP_INTERVAL}
                    step={50}
                    value={rippleLoopInterval}
                    onChange={(event) => setRippleLoopInterval(Number(event.target.value))}
                    aria-label="Time before the next loading ripple starts"
                  />
                  <output className="estimator-tuning-value">
                    {(rippleLoopInterval / 1000).toFixed(2)}s
                  </output>
                </label>
                <label className="estimator-tuning-control">
                  <span className="estimator-tuning-label">Wave speed</span>
                  <input
                    className="estimator-tuning-slider"
                    type="range"
                    min={0.6}
                    max={2}
                    step={0.05}
                    value={rippleSpeed}
                    onChange={(event) => setRippleSpeed(Number(event.target.value))}
                    aria-label="Loading ripple animation speed"
                  />
                  <output className="estimator-tuning-value">{rippleSpeed.toFixed(2)}×</output>
                </label>
                <label className="estimator-tuning-control">
                  <span className="estimator-tuning-label">Active scale</span>
                  <input
                    className="estimator-tuning-slider"
                    type="range"
                    min={1.04}
                    max={1.3}
                    step={0.01}
                    value={ripplePeakScale}
                    onChange={(event) => setRipplePeakScale(Number(event.target.value))}
                    aria-label="Active muscle peak scale"
                  />
                  <output className="estimator-tuning-value">{ripplePeakScale.toFixed(2)}×</output>
                </label>
                <label className="estimator-tuning-control">
                  <span className="estimator-tuning-label">Wave color</span>
                  <input
                    className="estimator-tuning-color"
                    type="color"
                    value={rippleColor}
                    onChange={(event) => setRippleColor(event.target.value)}
                    aria-label="Loading ripple color"
                  />
                  <output className="estimator-tuning-value">{rippleColor.toUpperCase()}</output>
                </label>
                <label className="estimator-tuning-control">
                  <span className="estimator-tuning-label">Curve</span>
                  <select
                    className="estimator-tuning-select"
                    value={rippleEasing}
                    onChange={(event) => setRippleEasing(event.target.value as ClickShockwaveEase)}
                    aria-label="Loading ripple animation curve"
                  >
                    {CLICK_SHOCKWAVE_EASING_OPTIONS.map((option) => (
                      <option key={option.key} value={option.key}>{option.label}</option>
                    ))}
                  </select>
                </label>
              </div>
            ) : null}
            <div className="estimator-loading-mode" aria-label="AI loading animation style">
              <div className="estimator-loading-mode-label">
                <span>Loading language</span>
                <strong>{LOADING_MODES.find(({ id }) => id === loadingMode)?.label}</strong>
              </div>
              <div className="estimator-loading-mode-segmented" role="tablist" aria-label="Loading animation styles">
                {LOADING_MODES.map((mode) => (
                  <button
                    key={mode.id}
                    type="button"
                    role="tab"
                    aria-selected={loadingMode === mode.id}
                    className={loadingMode === mode.id ? "is-active" : ""}
                    onClick={() => setLoadingMode(mode.id)}
                    title={mode.label}
                  >
                    {mode.shortLabel}
                  </button>
                ))}
              </div>
            </div>
          </div> : null}
      </aside>

      <div className="estimator-main">
          <div className={`estimator-visual ${state === "loading" ? "is-loading" : ""}`} aria-busy={state === "loading"}>
            <div
              className={`estimator-body-wrap ${state === "loading" ? "is-loading ai-loading-stage" : ""}`}
              data-loading-mode={state === "loading" ? loadingMode : undefined}
              role="img"
              aria-label="Muscle activation body map"
            >
              {state === "loading" && loadingMode === "scan" ? <><span className="ai-estimator-scan-glow" /><span className="ai-estimator-scan-line" /></> : null}
              {state === "loading" && loadingMode === "shimmer" ? <span className="ai-estimator-shimmer" /> : null}
              {state === "loading" && loadingMode === "fog" ? <><span className="ai-estimator-fog ai-estimator-fog--one" /><span className="ai-estimator-fog ai-estimator-fog--two" /><span className="ai-estimator-fog ai-estimator-fog--three" /></> : null}
              {state === "loading" && loadingMode === "ripple" ? <><span className="ai-estimator-ripple" /><span className="ai-estimator-ripple ai-estimator-ripple--two" /><span className="ai-estimator-ripple ai-estimator-ripple--three" /></> : null}
              {state === "loading" && loadingMode === "glints" ? <><span className="ai-estimator-glint ai-estimator-glint--one" /><span className="ai-estimator-glint ai-estimator-glint--two" /><span className="ai-estimator-glint ai-estimator-glint--three" /></> : null}
              <MaleBody
                key={`estimator-body-${completionKey}`}
                className={`h-full min-h-0 ${state === "loading" ? "estimator-ai-loading-body" : ""}`}
                stageMaxHeight={430}
                initialBodyView="both"
                showBodyViewControl={false}
                enablePhysics={false}
                enableShockwaveReplay
                clickShockwaveConfig={rippleConfig}
                replayNonce={rippleNonce}
                replayOriginMuscleId={0}
                replayHighlightMuscleIds={state === "success" ? mappedMuscleIds : EMPTY_MUSCLE_IDS}
                preferReplayOriginOverHighlights
                preserveActiveShockwavePaths
                workLevels={state === "success" ? workLevels : EMPTY_WORK_LEVELS}
                muscleColors={state === "success" ? muscleColors : undefined}
                preWaveWorkLevels={state === "success" ? preWaveWorkLevels : EMPTY_WORK_LEVELS}
                waveActivationNonce={waveActivationNonce}
                exerciseWaveColorMode="workout"
              />
            </div>
          </div>

          <div className="estimator-main-content">
            <form className="estimator-form" onSubmit={handleSubmit}>
              <label className="estimator-label" htmlFor="exercise-name">Exercise name</label>
              <div className="estimator-input-row">
                <input
                  id="exercise-name"
                  className="estimator-input"
                  type="text"
                  value={exercise}
                  onChange={(event) => setExercise(event.target.value)}
                  placeholder="e.g. Bulgarian split squat"
                  autoComplete="off"
                  maxLength={100}
                  disabled={state === "loading"}
                />
                <button className="estimator-submit" type="submit" disabled={state === "loading"}>
                  {state === "loading" ? "Mapping…" : "Map muscles"}
                </button>
              </div>
              <div className="estimator-examples" aria-label="Example exercises">
                {EXAMPLES.map((example) => (
                  <button
                    key={example}
                    className="estimator-example"
                    type="button"
                    disabled={state === "loading"}
                    onClick={() => void runAnalysis(example)}
                  >
                    {example}
                  </button>
                ))}
              </div>
            </form>

            <div className="estimator-response" aria-live="polite" aria-busy={state === "loading"}>
              {state === "idle" ? (
                <p className="estimator-idle">
                  <svg width="17" height="17" viewBox="0 0 17 17" fill="none" aria-hidden="true">
                    <circle cx="8.5" cy="8.5" r="7.5" stroke="#9AA49D" />
                    <path d="M8.5 7.5v4M8.5 5.1v.2" stroke="#718078" strokeLinecap="round" />
                  </svg>
                  Try a specific variation for a more useful estimate—stance, grip, and equipment can change the result.
                </p>
              ) : null}

              {state === "loading" ? (
                <p className="estimator-loading-copy"><span className="estimator-loading-dot" />Tracing the movement pattern…</p>
              ) : null}

              {state === "error" ? <p className="estimator-error">{error}</p> : null}

              {state === "success" && analysis ? (
                <div key={completionKey}>
                  <div className="estimator-status-row">
                    <h3 className="estimator-result-title">{analysis.exercise}</h3>
                    <span className="estimator-confidence">{analysis.confidence} confidence</span>
                  </div>
                  <p className="estimator-summary">{analysis.summary}</p>
                  <ul className="estimator-muscles">
                    {analysis.muscles.map((muscle, index) => (
                      <li
                        key={muscle.id}
                        className="estimator-muscle"
                        title={muscle.reason}
                        style={{
                          "--result-index": index,
                          "--role-color": getEstimatorWorkColor(
                            workLevelForActivation(muscle.activation),
                          ),
                          "--activation": `${muscle.activation}%`,
                        } as React.CSSProperties}
                      >
                        <span className="estimator-muscle-dot" />
                        <span className="estimator-muscle-name">{muscle.name}</span>
                        <span className="estimator-muscle-bar"><span /></span>
                        <span className="estimator-muscle-value">{muscle.activation}%</span>
                      </li>
                    ))}
                  </ul>
                </div>
              ) : null}
            </div>

            <p className="estimator-disclaimer">AI-generated training estimate—not medical advice or an EMG measurement.</p>
          </div>
      </div>
    </section>
  );
}
