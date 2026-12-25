import { resolveCoachTimeZone } from "./coachTimeZone";

type ChartSet = { weightLb: number; reps: number; kind: "warmup" | "working"; notes?: string };
type ChartSession = { label: string; sets: ChartSet[] };
type ChartPoint = { label: string; value: number; detail: string };

export type CoachProgressChart = {
  title: string;
  metric: string;
  unit: "lb";
  chartType: "prs" | "workouts" | "working-weights";
  sessions?: ChartSession[];
  points?: ChartPoint[];
};

type ProgressResult = {
  exercise?: { name?: string };
  history?: Array<{ date: string; sets: Array<{ order?: number; metrics?: { kind?: string; reps?: number; weightLb?: number }; notes?: string | null }> }>;
  summary?: unknown;
  bestStrengthSet?: unknown;
  coverage?: unknown;
};

function chartLabel(date: string, timeZone: string): string {
  return new Date(date).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "2-digit", timeZone });
}

export function progressChartFromToolResult(result: unknown, request: string, timeZone?: string): CoachProgressChart | null {
  if (!result || typeof result !== "object") return null;
  const progress = result as ProgressResult;
  if (!Array.isArray(progress.history) || typeof progress.exercise?.name !== "string") return null;

  const sessions = [...progress.history].reverse().map((entry) => ({
    label: chartLabel(entry.date, resolveCoachTimeZone(timeZone)),
    sets: [...entry.sets].sort((a, b) => (a.order ?? 0) - (b.order ?? 0)).flatMap((set) => {
      const metrics = set.metrics;
      if (metrics?.kind !== "strength" || !Number.isFinite(metrics.weightLb) || !Number.isFinite(metrics.reps) || (metrics.weightLb ?? 0) <= 0) return [];
      return [{
        weightLb: metrics.weightLb!,
        reps: metrics.reps!,
        kind: /\bwarm[\s-]?up\b/i.test(set.notes ?? "") ? "warmup" as const : "working" as const,
        ...(set.notes ? { notes: set.notes } : {}),
      }];
    }),
  })).filter((session) => session.sets.length > 0);
  if (!sessions.length) return null;

  const name = progress.exercise.name;
  if (/\b(prs?|personal records?|record weights?|heaviest|best lift|long[\s-]?term progress)\b/i.test(request)) {
    let best = 0;
    const points: ChartPoint[] = [];
    for (const session of sessions) {
      const sessionBest = session.sets.reduce<ChartSet | null>(
        (current, set) => !current || set.weightLb > current.weightLb ? set : current,
        null,
      );
      if (sessionBest && sessionBest.weightLb > best) {
        best = sessionBest.weightLb;
        points.push({ label: session.label, value: sessionBest.weightLb, detail: `${sessionBest.reps} reps` });
      }
    }
    return { title: `${name} PRs`, metric: "Record weight", unit: "lb", chartType: "prs", points };
  }

  const chartType = /\b(sets?|set.by.set|workouts?|grouped)\b/i.test(request) && !/\bworking weights?|weight tiers?|stacked\b/i.test(request)
    ? "workouts" : "working-weights";
  return {
    title: `${name} ${chartType === "workouts" ? "workouts" : "working weights"}`,
    metric: chartType === "workouts" ? "Weight per set" : "Working weight",
    unit: "lb",
    chartType,
    sessions,
  };
}

export function progressSummaryForCoach(result: unknown): unknown {
  if (!result || typeof result !== "object") return result;
  const progress = result as ProgressResult;
  if (!Array.isArray(progress.history)) return result;
  return {
    exercise: progress.exercise,
    // Preserve the evidence used for trend analysis even when the UI owns rendering.
    history: progress.history.map((entry) => ({ date: entry.date, sets: entry.sets.map((set) => ({ metrics: set.metrics, ...(set.notes ? { notes: set.notes } : {}) })) })),
    summary: progress.summary,
    bestStrengthSet: progress.bestStrengthSet,
    coverage: progress.coverage,
    oldestReturnedSession: progress.history.at(-1)?.date ?? null,
    newestReturnedSession: progress.history[0]?.date ?? null,
    visualization: "The app renders the returned sets as a chart. Check coverage before describing the period. Do not reproduce its data as a UI block.",
  };
}
