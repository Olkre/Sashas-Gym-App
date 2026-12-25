import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";

import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { calculateWorkoutStreak } from "./streak";
import { classifyThousandClubLift } from "./thousandClub";

const DAY_MS = 24 * 60 * 60 * 1000;
const DEFAULT_TIME_ZONE = "America/New_York";

export type BadgeCategory =
  | "milestones"
  | "strength"
  | "consistency"
  | "volume"
  | "exploration";

/** Barbell lifts with plate milestones. */
export type MilestoneLift = "bench" | "squat" | "deadlift" | "overhead_press";

export const MILESTONE_LIFTS: readonly MilestoneLift[] = [
  "bench",
  "squat",
  "deadlift",
  "overhead_press",
];

export type BadgeCriteria =
  | { kind: "completed_sessions"; count: number }
  | { kind: "current_streak_days"; count: number }
  | { kind: "total_sets"; count: number }
  | { kind: "total_volume_lb"; count: number }
  | { kind: "distinct_exercises"; count: number }
  | { kind: "sessions_in_calendar_week"; count: number }
  /** Heaviest bar weight moved for at least one rep, in pounds. */
  | { kind: "lift_max_lb"; lift: MilestoneLift; count: number }
  /** Best squat + bench + deadlift, in pounds. */
  | { kind: "big_three_total_lb"; count: number };

export type BadgeDefinition = {
  id: string;
  name: string;
  description: string;
  category: BadgeCategory;
  /** SF Symbol name on iOS; lucide-style key for web. */
  icon: string;
  criteria: BadgeCriteria;
};

const LIFT_LABELS: Record<MilestoneLift, string> = {
  bench: "Bench",
  squat: "Squat",
  deadlift: "Deadlift",
  overhead_press: "Overhead press",
};

const LIFT_ICONS: Record<MilestoneLift, string> = {
  bench: "figure.strengthtraining.traditional",
  squat: "figure.strengthtraining.functional",
  deadlift: "figure.cross.training",
  overhead_press: "figure.arms.open",
};

/** Plate milestones in pounds: a 45 lb bar plus 45s (or 25s) on each side. */
const LIFT_MILESTONES: Record<MilestoneLift, number[]> = {
  bench: [135, 185, 225, 275, 315, 405],
  squat: [135, 225, 315, 405, 495],
  deadlift: [135, 225, 315, 405, 495, 585],
  overhead_press: [95, 135, 185, 225],
};

/** Gym shorthand for a milestone: "1 plate", "2 plates", "bar + 25s". */
export function plateLabel(weightLb: number): string {
  const perSide = (weightLb - 45) / 2;
  if (perSide > 0 && perSide % 45 === 0) {
    const plates = perSide / 45;
    return plates === 1 ? "1 plate" : `${plates} plates`;
  }
  if (perSide > 0 && perSide % 45 === 25) {
    const plates = Math.floor(perSide / 45);
    return plates === 0 ? "bar + 25s" : `${plates} plate${plates === 1 ? "" : "s"} + 25s`;
  }
  return `${weightLb} lb`;
}

function liftMilestoneBadges(): BadgeDefinition[] {
  const badges: BadgeDefinition[] = [];
  for (const lift of MILESTONE_LIFTS) {
    for (const weight of LIFT_MILESTONES[lift]) {
      badges.push({
        id: `${lift}_${weight}`,
        name: `${LIFT_LABELS[lift]} ${weight}`,
        description: `${LIFT_LABELS[lift]} ${weight} lb (${plateLabel(weight)}) for a rep.`,
        category: "strength",
        icon: LIFT_ICONS[lift],
        criteria: { kind: "lift_max_lb", lift, count: weight },
      });
    }
  }
  return badges;
}

/** Code-defined badge catalog. Earned rows store only the badge id + timestamp. */
export const BADGE_CATALOG: readonly BadgeDefinition[] = [
  {
    id: "first_workout",
    name: "First workout",
    description: "Complete your first training session.",
    category: "milestones",
    icon: "figure.strengthtraining.traditional",
    criteria: { kind: "completed_sessions", count: 1 },
  },
  {
    id: "workouts_10",
    name: "Getting started",
    description: "Complete 10 workouts.",
    category: "milestones",
    icon: "flame",
    criteria: { kind: "completed_sessions", count: 10 },
  },
  {
    id: "workouts_25",
    name: "Habit forming",
    description: "Complete 25 workouts.",
    category: "milestones",
    icon: "flame",
    criteria: { kind: "completed_sessions", count: 25 },
  },
  {
    id: "workouts_50",
    name: "Dedicated",
    description: "Complete 50 workouts.",
    category: "milestones",
    icon: "flame.fill",
    criteria: { kind: "completed_sessions", count: 50 },
  },
  {
    id: "workouts_100",
    name: "Century club",
    description: "Complete 100 workouts.",
    category: "milestones",
    icon: "trophy.fill",
    criteria: { kind: "completed_sessions", count: 100 },
  },
  {
    id: "workouts_250",
    name: "Iron regular",
    description: "Complete 250 workouts.",
    category: "milestones",
    icon: "medal.fill",
    criteria: { kind: "completed_sessions", count: 250 },
  },
  {
    id: "workouts_500",
    name: "Lifer",
    description: "Complete 500 workouts.",
    category: "milestones",
    icon: "crown.fill",
    criteria: { kind: "completed_sessions", count: 500 },
  },
  ...liftMilestoneBadges(),
  {
    id: "thousand_club",
    name: "1000 club",
    description: "Squat, bench and deadlift a combined 1,000 lb.",
    category: "strength",
    icon: "trophy.fill",
    criteria: { kind: "big_three_total_lb", count: 1000 },
  },
  {
    id: "total_1200",
    name: "1200 club",
    description: "Squat, bench and deadlift a combined 1,200 lb.",
    category: "strength",
    icon: "trophy.fill",
    criteria: { kind: "big_three_total_lb", count: 1200 },
  },
  {
    id: "total_1500",
    name: "1500 club",
    description: "Squat, bench and deadlift a combined 1,500 lb.",
    category: "strength",
    icon: "crown.fill",
    criteria: { kind: "big_three_total_lb", count: 1500 },
  },
  {
    id: "streak_3",
    name: "On a roll",
    description: "Reach a 3-day workout streak.",
    category: "consistency",
    icon: "calendar",
    criteria: { kind: "current_streak_days", count: 3 },
  },
  {
    id: "streak_7",
    name: "Week streak",
    description: "Reach a 7-day workout streak.",
    category: "consistency",
    icon: "calendar.badge.checkmark",
    criteria: { kind: "current_streak_days", count: 7 },
  },
  {
    id: "streak_14",
    name: "Two-week run",
    description: "Reach a 14-day workout streak.",
    category: "consistency",
    icon: "calendar.badge.clock",
    criteria: { kind: "current_streak_days", count: 14 },
  },
  {
    id: "streak_30",
    name: "Unstoppable",
    description: "Reach a 30-day workout streak.",
    category: "consistency",
    icon: "bolt.fill",
    criteria: { kind: "current_streak_days", count: 30 },
  },
  {
    id: "streak_100",
    name: "Triple digits",
    description: "Reach a 100-day workout streak.",
    category: "consistency",
    icon: "bolt.circle.fill",
    criteria: { kind: "current_streak_days", count: 100 },
  },
  {
    id: "week_warrior",
    name: "Week warrior",
    description: "Complete 4 workouts in a single calendar week.",
    category: "consistency",
    icon: "calendar.badge.plus",
    criteria: { kind: "sessions_in_calendar_week", count: 4 },
  },
  {
    id: "week_six",
    name: "Six-day week",
    description: "Complete 6 workouts in a single calendar week.",
    category: "consistency",
    icon: "calendar.circle.fill",
    criteria: { kind: "sessions_in_calendar_week", count: 6 },
  },
  {
    id: "sets_100",
    name: "Hundred sets",
    description: "Log 100 sets across all workouts.",
    category: "volume",
    icon: "square.stack.3d.up",
    criteria: { kind: "total_sets", count: 100 },
  },
  {
    id: "sets_500",
    name: "Five hundred sets",
    description: "Log 500 sets across all workouts.",
    category: "volume",
    icon: "square.stack.3d.up",
    criteria: { kind: "total_sets", count: 500 },
  },
  {
    id: "sets_1000",
    name: "Set machine",
    description: "Log 1,000 sets across all workouts.",
    category: "volume",
    icon: "square.stack.3d.up.fill",
    criteria: { kind: "total_sets", count: 1000 },
  },
  {
    id: "sets_5000",
    name: "Set legend",
    description: "Log 5,000 sets across all workouts.",
    category: "volume",
    icon: "square.stack.3d.up.badge.automatic",
    criteria: { kind: "total_sets", count: 5000 },
  },
  {
    id: "volume_10k",
    name: "10k pounds",
    description: "Move 10,000 lb of training volume.",
    category: "volume",
    icon: "scalemass",
    criteria: { kind: "total_volume_lb", count: 10_000 },
  },
  {
    id: "volume_100k",
    name: "100k pounds",
    description: "Move 100,000 lb of training volume.",
    category: "volume",
    icon: "scalemass.fill",
    criteria: { kind: "total_volume_lb", count: 100_000 },
  },
  {
    id: "volume_500k",
    name: "Half a million",
    description: "Move 500,000 lb of training volume.",
    category: "volume",
    icon: "shippingbox.fill",
    criteria: { kind: "total_volume_lb", count: 500_000 },
  },
  {
    id: "volume_1m",
    name: "Million pound club",
    description: "Move 1,000,000 lb of training volume.",
    category: "volume",
    icon: "mountain.2.fill",
    criteria: { kind: "total_volume_lb", count: 1_000_000 },
  },
  {
    id: "variety_10",
    name: "Well rounded",
    description: "Train 10 different exercises.",
    category: "exploration",
    icon: "dumbbell",
    criteria: { kind: "distinct_exercises", count: 10 },
  },
  {
    id: "variety_25",
    name: "Exercise explorer",
    description: "Train 25 different exercises.",
    category: "exploration",
    icon: "dumbbell.fill",
    criteria: { kind: "distinct_exercises", count: 25 },
  },
  {
    id: "variety_50",
    name: "Library card",
    description: "Train 50 different exercises.",
    category: "exploration",
    icon: "books.vertical.fill",
    criteria: { kind: "distinct_exercises", count: 50 },
  },
];

export type BadgeActivityStats = {
  completedSessions: number;
  currentStreakDays: number;
  totalSets: number;
  totalVolumeLb: number;
  distinctExercises: number;
  sessionsInCalendarWeek: number;
  /** Heaviest bar weight for one or more reps, per milestone lift (0 when never logged). */
  liftMaxLb: Record<MilestoneLift, number>;
};

export type BadgeProgress = {
  current: number;
  target: number;
  met: boolean;
};

type CalendarDateParts = { year: number; month: number; day: number };

function getCalendarDateParts(
  timestamp: number,
  formatter: Intl.DateTimeFormat,
): CalendarDateParts {
  const parts = formatter.formatToParts(new Date(timestamp));
  let year = 0;
  let month = 0;
  let day = 0;
  for (const part of parts) {
    if (part.type === "year") year = Number(part.value);
    if (part.type === "month") month = Number(part.value);
    if (part.type === "day") day = Number(part.value);
  }
  return { year, month, day };
}

function toCalendarDayNumber(parts: CalendarDateParts): number {
  return Math.floor(Date.UTC(parts.year, parts.month - 1, parts.day) / DAY_MS);
}

/** Monday-based ISO week key for grouping sessions in the local calendar. */
export function calendarWeekKey(parts: CalendarDateParts): string {
  const utc = Date.UTC(parts.year, parts.month - 1, parts.day);
  const day = new Date(utc).getUTCDay();
  const mondayOffset = day === 0 ? -6 : 1 - day;
  const monday = new Date(utc + mondayOffset * DAY_MS);
  const year = monday.getUTCFullYear();
  const month = String(monday.getUTCMonth() + 1).padStart(2, "0");
  const date = String(monday.getUTCDate()).padStart(2, "0");
  return `${year}-${month}-${date}`;
}

export function progressToward(
  criteria: BadgeCriteria,
  stats: BadgeActivityStats,
): BadgeProgress {
  const current = (() => {
    switch (criteria.kind) {
      case "completed_sessions":
        return stats.completedSessions;
      case "current_streak_days":
        return stats.currentStreakDays;
      case "total_sets":
        return stats.totalSets;
      case "total_volume_lb":
        return Math.floor(stats.totalVolumeLb);
      case "distinct_exercises":
        return stats.distinctExercises;
      case "sessions_in_calendar_week":
        return stats.sessionsInCalendarWeek;
      case "lift_max_lb":
        return Math.floor(stats.liftMaxLb[criteria.lift] ?? 0);
      case "big_three_total_lb":
        return Math.floor(bigThreeTotalLb(stats));
    }
  })();
  const target = criteria.count;
  return { current, target, met: current >= target };
}

export function newlyEarnedBadgeIds(
  stats: BadgeActivityStats,
  alreadyEarned: ReadonlySet<string>,
): string[] {
  const earned: string[] = [];
  for (const badge of BADGE_CATALOG) {
    if (alreadyEarned.has(badge.id)) continue;
    if (progressToward(badge.criteria, stats).met) earned.push(badge.id);
  }
  return earned;
}

/** Squat + bench + deadlift, counted only once all three have been logged. */
export function bigThreeTotalLb(stats: BadgeActivityStats): number {
  const { squat, bench, deadlift } = stats.liftMaxLb;
  if (!(squat > 0) || !(bench > 0) || !(deadlift > 0)) return 0;
  return squat + bench + deadlift;
}

/**
 * Classify an exercise for plate milestones. Big three reuse the 1000 club
 * rules; overhead press accepts barbell standing/seated/military variants.
 * Only barbell (or untyped "general") exercises count: plates mean a bar.
 */
export function classifyMilestoneLift(
  name: string,
  exerciseType?: string,
): MilestoneLift | null {
  if (exerciseType && exerciseType !== "barbell" && exerciseType !== "general") {
    return null;
  }
  const bigThree = classifyThousandClubLift(name, exerciseType);
  if (bigThree) return bigThree;
  const normalized = name.toLowerCase().replace(/\s+/g, " ").trim();
  const isPress =
    /\b(overhead|military|ohp)\b/.test(normalized) ||
    /^(barbell |standing |seated )*(shoulder )?press$/.test(normalized) ||
    /\bbarbell shoulder press\b/.test(normalized);
  if (!isPress) return null;
  if (
    /\b(dumbbell|machine|smith|cable|landmine|kettlebell|push|behind|tricep|triceps|extension|squat|carry|walk|hold)\b/.test(
      normalized,
    )
  ) {
    return null;
  }
  return "overhead_press";
}

function emptyLiftMaxes(): Record<MilestoneLift, number> {
  return { bench: 0, squat: 0, deadlift: 0, overhead_press: 0 };
}

function emptyStats(): BadgeActivityStats {
  return {
    completedSessions: 0,
    currentStreakDays: 0,
    totalSets: 0,
    totalVolumeLb: 0,
    distinctExercises: 0,
    sessionsInCalendarWeek: 0,
    liftMaxLb: emptyLiftMaxes(),
  };
}

function strengthVolumeLb(metrics: Doc<"exerciseSets">["metrics"]): number {
  const m = metrics as { kind?: string; reps?: number; weightLb?: number };
  if (m.kind !== "strength") return 0;
  const reps = Math.max(0, m.reps ?? 0);
  const weight = Math.max(0, m.weightLb ?? 0);
  return reps * weight;
}

export function buildActivityStatsFromSessions(args: {
  sessions: Array<Pick<Doc<"gymSessions">, "_id" | "startedAt" | "totalSets" | "totalVolumeLb">>;
  sessionExerciseIds: ReadonlyMap<string, string[]>;
  setRows: Array<{ sessionId: string; metrics: Doc<"exerciseSets">["metrics"] }>;
  /** Strength sets from exercises that classify as a milestone lift. */
  liftSets?: Array<{ lift: MilestoneLift; metrics: Doc<"exerciseSets">["metrics"] }>;
  timeZone?: string;
  now?: number;
}): BadgeActivityStats {
  const timeZone = args.timeZone?.trim() || DEFAULT_TIME_ZONE;
  const now = args.now ?? Date.now();
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  const todayParts = getCalendarDateParts(now, formatter);
  const todayDayNumber = toCalendarDayNumber(todayParts);
  const thisWeek = calendarWeekKey(todayParts);

  const daysWithSessions = new Set<number>();
  const exerciseIds = new Set<string>();
  let completedSessions = 0;
  let sessionsInCalendarWeek = 0;
  let totalSetsFromSessions = 0;
  let totalVolumeFromSessions = 0;

  for (const session of args.sessions) {
    completedSessions += 1;
    totalSetsFromSessions += Math.max(0, session.totalSets ?? 0);
    totalVolumeFromSessions += Math.max(0, session.totalVolumeLb ?? 0);
    const parts = getCalendarDateParts(session.startedAt, formatter);
    daysWithSessions.add(toCalendarDayNumber(parts));
    if (calendarWeekKey(parts) === thisWeek) sessionsInCalendarWeek += 1;
    for (const exerciseId of args.sessionExerciseIds.get(String(session._id)) ?? []) {
      exerciseIds.add(exerciseId);
    }
  }

  let totalSetsFromRows = 0;
  let totalVolumeFromRows = 0;
  for (const row of args.setRows) {
    totalSetsFromRows += 1;
    totalVolumeFromRows += strengthVolumeLb(row.metrics);
  }

  const liftMaxLb = emptyLiftMaxes();
  for (const row of args.liftSets ?? []) {
    const m = row.metrics as { kind?: string; reps?: number; weightLb?: number };
    if (m.kind !== "strength") continue;
    const reps = Number.isFinite(m.reps) ? (m.reps ?? 0) : 0;
    const weight = Number.isFinite(m.weightLb) ? (m.weightLb ?? 0) : 0;
    if (!(reps >= 1) || !(weight > 0)) continue;
    liftMaxLb[row.lift] = Math.max(liftMaxLb[row.lift], weight);
  }

  return {
    completedSessions,
    currentStreakDays: calculateWorkoutStreak(daysWithSessions, todayDayNumber - 400),
    totalSets: Math.max(totalSetsFromSessions, totalSetsFromRows),
    totalVolumeLb: Math.max(totalVolumeFromSessions, totalVolumeFromRows),
    distinctExercises: exerciseIds.size,
    sessionsInCalendarWeek,
    liftMaxLb,
  };
}

async function loadActivityStats(
  ctx: QueryCtx | MutationCtx,
  userId: Id<"users">,
  timeZone: string,
): Promise<BadgeActivityStats> {
  const sessions = await ctx.db
    .query("gymSessions")
    .withIndex("by_user_status_started_at", (q) =>
      q.eq("userId", userId).eq("status", "completed"),
    )
    .collect();
  if (sessions.length === 0) return emptyStats();

  const sessionExerciseIds = new Map<string, string[]>();
  const setRows: Array<{ sessionId: string; metrics: Doc<"exerciseSets">["metrics"] }> = [];
  const liftSets: Array<{ lift: MilestoneLift; metrics: Doc<"exerciseSets">["metrics"] }> = [];
  const liftByExercise = new Map<string, MilestoneLift | null>();

  for (const session of sessions) {
    const exercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session", (q) => q.eq("sessionId", session._id))
      .collect();
    sessionExerciseIds.set(
      String(session._id),
      exercises.map((row) => String(row.exerciseId)),
    );
    for (const row of exercises) {
      const key = String(row.exerciseId);
      let lift = liftByExercise.get(key);
      if (lift === undefined) {
        const exercise = await ctx.db.get(row.exerciseId);
        lift = exercise ? classifyMilestoneLift(exercise.name, exercise.exerciseType) : null;
        liftByExercise.set(key, lift);
      }
      if (!lift) continue;
      const sets = await ctx.db
        .query("exerciseSets")
        .withIndex("by_session_exercise", (q) => q.eq("sessionExerciseId", row._id))
        .collect();
      for (const set of sets) liftSets.push({ lift, metrics: set.metrics });
    }
    // Prefer session totals when present; otherwise fall back to counting sets.
    if ((session.totalSets ?? 0) > 0 && (session.totalVolumeLb ?? 0) > 0) continue;
    const sets = await ctx.db
      .query("exerciseSets")
      .withIndex("by_session", (q) => q.eq("sessionId", session._id))
      .collect();
    for (const set of sets) {
      setRows.push({ sessionId: String(session._id), metrics: set.metrics });
    }
  }

  return buildActivityStatsFromSessions({
    sessions,
    sessionExerciseIds,
    setRows,
    liftSets,
    timeZone,
  });
}

/** Award any newly met badges for a user. Safe to call after every completed workout. */
export async function evaluateBadgesForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  timeZone: string = DEFAULT_TIME_ZONE,
): Promise<{ awarded: string[]; stats: BadgeActivityStats }> {
  const [stats, existing] = await Promise.all([
    loadActivityStats(ctx, userId, timeZone),
    ctx.db
      .query("userBadges")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect(),
  ]);
  const already = new Set(existing.map((row) => row.badgeId));
  const awarded = newlyEarnedBadgeIds(stats, already);
  const now = Date.now();
  for (const badgeId of awarded) {
    await ctx.db.insert("userBadges", {
      userId,
      badgeId,
      earnedAt: now,
      pendingCelebration: true,
      progressValue: progressToward(
        BADGE_CATALOG.find((badge) => badge.id === badgeId)!.criteria,
        stats,
      ).current,
    });
  }
  return { awarded, stats };
}

function badgeFields(badge: BadgeDefinition) {
  return {
    id: badge.id,
    name: badge.name,
    description: badge.description,
    category: badge.category,
    icon: badge.icon,
    ...(badge.criteria.kind === "lift_max_lb" ? { lift: badge.criteria.lift } : {}),
  };
}

const badgeStatusValidator = v.object({
  id: v.string(),
  name: v.string(),
  description: v.string(),
  category: v.union(
    v.literal("milestones"),
    v.literal("strength"),
    v.literal("consistency"),
    v.literal("volume"),
    v.literal("exploration"),
  ),
  icon: v.string(),
  /** Set for plate milestones so clients can draw the loaded bar. */
  lift: v.optional(v.string()),
  earned: v.boolean(),
  earnedAt: v.union(v.number(), v.null()),
  progress: v.object({
    current: v.number(),
    target: v.number(),
    met: v.boolean(),
  }),
});

/** Catalog plus earned status and live progress for the signed-in user. */
export const listMine = query({
  args: { timeZone: v.optional(v.string()) },
  returns: v.object({
    badges: v.array(badgeStatusValidator),
    earnedCount: v.number(),
    totalCount: v.number(),
    stats: v.object({
      completedSessions: v.number(),
      currentStreakDays: v.number(),
      totalSets: v.number(),
      totalVolumeLb: v.number(),
      distinctExercises: v.number(),
      sessionsInCalendarWeek: v.number(),
      liftMaxLb: v.object({
        bench: v.number(),
        squat: v.number(),
        deadlift: v.number(),
        overhead_press: v.number(),
      }),
    }),
  }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return {
        badges: BADGE_CATALOG.map((badge) => ({
          ...badgeFields(badge),
          earned: false,
          earnedAt: null,
          progress: { current: 0, target: badge.criteria.count, met: false },
        })),
        earnedCount: 0,
        totalCount: BADGE_CATALOG.length,
        stats: emptyStats(),
      };
    }

    const timeZone = args.timeZone?.trim() || DEFAULT_TIME_ZONE;
    const [stats, earnedRows] = await Promise.all([
      loadActivityStats(ctx, userId, timeZone),
      ctx.db
        .query("userBadges")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .collect(),
    ]);
    const earnedAtById = new Map(earnedRows.map((row) => [row.badgeId, row.earnedAt]));
    const badges = BADGE_CATALOG.map((badge) => {
      const progress = progressToward(badge.criteria, stats);
      const earnedAt = earnedAtById.get(badge.id) ?? null;
      return {
        ...badgeFields(badge),
        earned: earnedAt != null || progress.met,
        earnedAt,
        progress,
      };
    });
    return {
      badges,
      earnedCount: badges.filter((badge) => badge.earned).length,
      totalCount: BADGE_CATALOG.length,
      stats,
    };
  },
});

/** Recompute and persist newly earned badges (backfill / open badges page). */
export const evaluateMine = mutation({
  args: { timeZone: v.optional(v.string()) },
  returns: v.object({
    awarded: v.array(v.string()),
    earnedCount: v.number(),
  }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const timeZone = args.timeZone?.trim() || DEFAULT_TIME_ZONE;
    const { awarded } = await evaluateBadgesForUser(ctx, userId, timeZone);
    const earned = await ctx.db
      .query("userBadges")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect();
    return { awarded, earnedCount: earned.length };
  },
});

const celebrationValidator = v.object({
  id: v.string(),
  name: v.string(),
  description: v.string(),
  category: v.string(),
  icon: v.string(),
  lift: v.optional(v.string()),
  target: v.number(),
  earnedAt: v.number(),
});

/**
 * Badges awarded since the user last saw a congratulation, newest first.
 * Only rows created with `pendingCelebration` qualify, so badges earned before
 * celebrations existed never replay.
 */
export const pendingCelebrations = query({
  args: {},
  returns: v.array(celebrationValidator),
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return [];
    const rows = await ctx.db
      .query("userBadges")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect();
    const catalog = new Map(BADGE_CATALOG.map((badge) => [badge.id, badge]));
    return rows
      .filter((row) => row.pendingCelebration === true)
      .flatMap((row) => {
        const badge = catalog.get(row.badgeId);
        if (!badge) return [];
        return [{
          ...badgeFields(badge),
          target: badge.criteria.count,
          earnedAt: row.earnedAt,
        }];
      })
      .sort((a, b) => b.earnedAt - a.earnedAt || b.target - a.target);
  },
});

/** Mark badges as celebrated so the congratulation shows once per device account. */
export const markCelebrated = mutation({
  args: { badgeIds: v.array(v.string()) },
  returns: v.object({ cleared: v.number() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const wanted = new Set(args.badgeIds.slice(0, 200));
    const rows = await ctx.db
      .query("userBadges")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect();
    let cleared = 0;
    for (const row of rows) {
      if (row.pendingCelebration !== true || !wanted.has(row.badgeId)) continue;
      await ctx.db.patch(row._id, { pendingCelebration: false });
      cleared += 1;
    }
    return { cleared };
  },
});
