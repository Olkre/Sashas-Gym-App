import { finishSessionInvites } from "./sessionInvites";
import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";

import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { evaluateBadgesForUser } from "./badges";
import { dropExercisesWithoutLoggedSets, setHasLoggedWork } from "./sessions";
import { sessionSetSuggestion } from "./workoutToolValidators";
import { calculateWorkoutStreak } from "./streak";
import { getGuestAwareUserId } from "./guest";

import { canViewProfileTraining, visibleTrainingUserIds } from "./profilePrivacy";

const DAY_MS = 24 * 60 * 60 * 1000;
const RECENT_RECOMMENDATION_LOOKBACK_WEEKS = 4;
/** Older completed sessions searched for muscles not trained in the lookback window. */
const OLDER_LAST_TRAINED_SESSION_LIMIT = 30;
const DEFAULT_CALENDAR_TIME_ZONE = "America/New_York";
const CHEST_MUSCLE_NAMES = new Set(["lower chest", "upper chest"]);
const CHEST_FALLBACK_TARGET_SETS = 12;
const RECOMMENDATION_HISTORY_LIMIT = 24;
const USER_IMAGE_FIELD_CANDIDATES = [
  "image",
  "picture",
  "avatarUrl",
  "imageUrl",
  "profileImageUrl",
] as const;

type UserSummary = {
  userId: Id<"users">;
  userName: string;
  userEmail: string | null;
  userImageUrl: string | null;
};

type LeaderboardEntry = {
  userId: Id<"users">;
  userName: string;
  userEmail: string | null;
  userImageUrl: string | null;
  sessionsCount: number;
  setsCount: number;
  streak: number;
  score: number;
  rank: number | null;
};

type CalendarSummary = {
  sessions: Array<{ date: string; count: number; sessionIds: Id<"gymSessions">[] }>;
  streak: number;
  totalSessions: number;
};

async function cacheCompletedSessionForRecommendations(
  ctx: any,
  userId: Id<"users">,
  sessionId: Id<"gymSessions">,
  startedAt: number,
  exerciseIds: Id<"exercises">[],
) {
  if (exerciseIds.length === 0) return;

  const existing = await ctx.db
    .query("exerciseRecommendationCaches")
    .withIndex("by_user", (q: any) => q.eq("userId", userId))
    .unique();
  const session = { sessionId, startedAt, exerciseIds };
  const sessions = [
    session,
    ...(existing?.sessions ?? []).filter(
      (item: { sessionId: Id<"gymSessions"> }) => item.sessionId !== sessionId,
    ),
  ]
    .sort((a, b) => b.startedAt - a.startedAt)
    .slice(0, RECOMMENDATION_HISTORY_LIMIT);
  const updatedAt = Date.now();

  if (existing) {
    await ctx.db.patch(existing._id, { sessions, updatedAt });
  } else {
    await ctx.db.insert("exerciseRecommendationCaches", { userId, sessions, updatedAt });
  }
}

type CalendarDateParts = {
  year: number;
  month: number;
  day: number;
};

function resolveCalendarTimeZone(timeZone: string | undefined): string {
  if (typeof timeZone !== "string" || timeZone.trim().length === 0) {
    return DEFAULT_CALENDAR_TIME_ZONE;
  }

  try {
    new Intl.DateTimeFormat("en-US", { timeZone });
    return timeZone;
  } catch {
    return DEFAULT_CALENDAR_TIME_ZONE;
  }
}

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

function toCalendarDateKey(parts: CalendarDateParts): string {
  return `${String(parts.year).padStart(4, "0")}-${String(parts.month).padStart(2, "0")}-${String(
    parts.day,
  ).padStart(2, "0")}`;
}

function toCalendarDayNumber(parts: CalendarDateParts): number {
  return Math.floor(Date.UTC(parts.year, parts.month - 1, parts.day) / DAY_MS);
}

function startOfCalendarDay(
  calendarDayNumber: number,
  formatter: Intl.DateTimeFormat,
): number {
  let lowerBound = (calendarDayNumber - 1) * DAY_MS;
  let upperBound = (calendarDayNumber + 1) * DAY_MS;

  // Find the first instant that formats as the requested local calendar day.
  // This handles both the time-zone offset and daylight-saving transitions.
  while (lowerBound < upperBound) {
    const midpoint = Math.floor((lowerBound + upperBound) / 2);
    const midpointDayNumber = toCalendarDayNumber(
      getCalendarDateParts(midpoint, formatter),
    );
    if (midpointDayNumber < calendarDayNumber) {
      lowerBound = midpoint + 1;
    } else {
      upperBound = midpoint;
    }
  }

  return lowerBound;
}

export function weekStart(timestamp: number, timeZone: string, firstWeekday = 0): number {
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  const calendarDayNumber = toCalendarDayNumber(
    getCalendarDateParts(timestamp, formatter),
  );
  const dayOfWeek = ((calendarDayNumber + 4 - firstWeekday) % 7 + 7) % 7;
  return startOfCalendarDay(calendarDayNumber - dayOfWeek, formatter);
}

function clampCalendarDays(days: number | undefined): number {
  return Math.max(14, Math.min(days ?? 84, 365));
}

function resolveProfileImageFromUser(userRecord: Record<string, unknown>): string | null {
  const profileImageFromUser = USER_IMAGE_FIELD_CANDIDATES
    .map((key) => userRecord[key])
    .find((value): value is string => typeof value === "string" && value.trim().length > 0);

  return profileImageFromUser ?? null;
}

function hasPositiveNumber(value: number | undefined): boolean {
  return typeof value === "number" && Number.isFinite(value) && value > 0;
}

export function hasMeaningfulSetMetrics(metrics: Doc<"exerciseSets">["metrics"]): boolean {
  if (!metrics || typeof metrics !== "object" || typeof metrics.kind !== "string") {
    return false;
  }

  if (metrics.kind === "strength") {
    return hasPositiveNumber(metrics.reps) || hasPositiveNumber(metrics.weightLb);
  }

  if (metrics.kind === "holds") {
    return hasPositiveNumber(metrics.durationSeconds);
  }

  if (metrics.kind === "cardio" || metrics.kind === "activity") {
    return (
      hasPositiveNumber(metrics.durationMinutes) ||
      hasPositiveNumber(metrics.distanceMiles) ||
      hasPositiveNumber(metrics.calories) ||
      hasPositiveNumber(metrics.effort)
    );
  }

  return false;
}

export const sendFeedback = mutation({
  args: {
    message: v.string(),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Not authenticated");
    }

    const message = args.message.trim();
    if (message.length < 3) {
      throw new Error("Feedback is too short");
    }
    if (message.length > 2000) {
      throw new Error("Feedback is too long");
    }

    return await ctx.db.insert("feedback", {
      userId,
      message,
      createdAt: Date.now(),
      status: "new",
    });
  },
});

async function countMeaningfulSetsForSessionExercise(
  ctx: any,
  sessionExerciseId: Id<"sessionExercises">,
): Promise<number> {
  const sets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session_exercise", (q: any) => q.eq("sessionExerciseId", sessionExerciseId))
    .collect();

  return sets.filter((set: Doc<"exerciseSets">) => hasMeaningfulSetMetrics(set.metrics)).length;
}

function setMetricsSummary(metrics: Doc<"exerciseSets">["metrics"]) {
  if (!metrics || typeof metrics !== "object") {
    return { reps: "", weight: "" };
  }

  if (metrics.kind === "strength") {
    return {
      reps: hasPositiveNumber(metrics.reps) ? String(metrics.reps) : "",
      weight: hasPositiveNumber(metrics.weightLb) ? String(metrics.weightLb) : "",
    };
  }

  if (metrics.kind === "holds") {
    return {
      reps: hasPositiveNumber(metrics.durationSeconds) ? String(metrics.durationSeconds) : "",
      weight: "sec",
    };
  }

  if (metrics.kind === "cardio" || metrics.kind === "activity") {
    return {
      reps: hasPositiveNumber(metrics.durationMinutes) ? String(metrics.durationMinutes) : "",
      weight: "min",
    };
  }

  return { reps: "", weight: "" };
}

async function listMeaningfulSetsForSessionExercise(
  ctx: any,
  sessionExerciseId: Id<"sessionExercises">,
) {
  const sets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session_exercise_order", (q: any) => q.eq("sessionExerciseId", sessionExerciseId))
    .collect();

  return sets
    .filter((set: Doc<"exerciseSets">) => hasMeaningfulSetMetrics(set.metrics))
    .map((set: Doc<"exerciseSets">) => ({
      id: set._id,
      order: set.order,
      ...setMetricsSummary(set.metrics),
    }));
}

async function listCompletedUserSessions(
  ctx: any,
  userId: Id<"users">,
  options: { limit?: number; startedAt?: number } = {},
) {
  const sessions = ctx.db
    .query("gymSessions")
    .withIndex("by_user_status_started_at", (q: any) =>
      options.startedAt === undefined
        ? q.eq("userId", userId).eq("status", "completed")
        : q.eq("userId", userId).eq("status", "completed").gte("startedAt", options.startedAt),
    )
    .order("desc");
  return options.limit === undefined
    ? await sessions.collect()
    : await sessions.take(options.limit);
}

function calendarWindowStart(days: number, timeZone: string): number {
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  const today = toCalendarDayNumber(getCalendarDateParts(Date.now(), formatter));
  return startOfCalendarDay(today - (days - 1), formatter);
}

async function getHiddenUserIdsForUser(ctx: any, userId: Id<"users">): Promise<Set<string>> {
  const [blockedByUser, usersWhoBlockedUser] = await Promise.all([
    ctx.db
      .query("userBlocks")
      .withIndex("by_user", (q: any) => q.eq("userId", userId))
      .collect(),
    ctx.db
      .query("userBlocks")
      .withIndex("by_blocked", (q: any) => q.eq("blockedUserId", userId))
      .collect(),
  ]);

  const hiddenUserIds = new Set<string>();
  for (const block of blockedByUser) {
    hiddenUserIds.add(String(block.blockedUserId));
  }
  for (const block of usersWhoBlockedUser) {
    hiddenUserIds.add(String(block.userId));
  }

  return hiddenUserIds;
}

export async function usersAreHiddenFromEachOther(
  ctx: any,
  currentUserId: Id<"users">,
  otherUserId: Id<"users">,
): Promise<boolean> {
  const [aToB, bToA] = await Promise.all([
    ctx.db
      .query("userBlocks")
      .withIndex("by_user_blocked", (q: any) =>
        q.eq("userId", currentUserId).eq("blockedUserId", otherUserId),
      )
      .first(),
    ctx.db
      .query("userBlocks")
      .withIndex("by_user_blocked", (q: any) =>
        q.eq("userId", otherUserId).eq("blockedUserId", currentUserId),
      )
      .first(),
  ]);

  return Boolean(aToB || bToA);
}

async function getBlockRelationship(
  ctx: any,
  currentUserId: Id<"users">,
  otherUserId: Id<"users">,
) {
  const [blockedByCurrentUser, blockedByOtherUser] = await Promise.all([
    ctx.db
      .query("userBlocks")
      .withIndex("by_user_blocked", (q: any) =>
        q.eq("userId", currentUserId).eq("blockedUserId", otherUserId),
      )
      .first(),
    ctx.db
      .query("userBlocks")
      .withIndex("by_user_blocked", (q: any) =>
        q.eq("userId", otherUserId).eq("blockedUserId", currentUserId),
      )
      .first(),
  ]);

  return {
    isBlockedByCurrentUser: Boolean(blockedByCurrentUser),
    isBlockedByOtherUser: Boolean(blockedByOtherUser),
  };
}

function buildCalendarSummaryFromSessions(
  sessions: Doc<"gymSessions">[],
  days: number,
  timeZone: string,
): CalendarSummary {
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  const todayDayNumber = toCalendarDayNumber(getCalendarDateParts(Date.now(), formatter));
  const startDayNumber = todayDayNumber - (days - 1);

  const byDate = new Map<string, Id<"gymSessions">[]>();
  const daysWithSessions = new Set<number>();
  let totalSessions = 0;

  for (const session of sessions) {
    const sessionParts = getCalendarDateParts(session.startedAt, formatter);
    const sessionDayNumber = toCalendarDayNumber(sessionParts);
    if (sessionDayNumber < startDayNumber) continue;

    const key = toCalendarDateKey(sessionParts);
    const list = byDate.get(key) ?? [];
    list.push(session._id);
    byDate.set(key, list);
    daysWithSessions.add(sessionDayNumber);
    totalSessions += 1;
  }

  // An unworked current day is not a rest day in the streak. The helper starts
  // at the latest workout and only counts a rest day once an older workout
  // confirms that it bridges a one-day gap.
  const streak = calculateWorkoutStreak(daysWithSessions, startDayNumber);

  return {
    sessions: Array.from(byDate.entries())
      .map(([date, sessionIds]) => ({ date, count: sessionIds.length, sessionIds }))
      .sort((a, b) => a.date.localeCompare(b.date)),
    streak,
    totalSessions,
  };
}

/** Read newest workouts only until the current streak's first broken gap. */
async function currentWorkoutStreak(ctx: any, userId: Id<"users">, timeZone: string) {
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone, year: "numeric", month: "2-digit", day: "2-digit",
  });
  const sessions = ctx.db.query("gymSessions")
    .withIndex("by_user_status_started_at", (q: any) =>
      q.eq("userId", userId).eq("status", "completed"),
    )
    .order("desc");
  let previousDay: number | null = null;
  let streak = 0;
  for await (const session of sessions) {
    const day = toCalendarDayNumber(getCalendarDateParts(session.startedAt, formatter));
    if (previousDay === day) continue;
    if (previousDay === null) {
      streak = 1;
    } else {
      const gap = previousDay - day;
      if (gap > 2) break;
      streak += gap;
    }
    previousDay = day;
  }
  return streak;
}

export async function resolveUserSummary(ctx: any, userId: Id<"users">): Promise<UserSummary> {
  const user = await ctx.db.get(userId);
  const profile = await ctx.db
    .query("profiles")
    .withIndex("by_user", (q: any) => q.eq("userId", userId))
    .first();
  const storageImageUrl = profile?.imageStorageId
    ? await ctx.storage.getUrl(profile.imageStorageId)
    : null;
  const profileImageFromUser = resolveProfileImageFromUser((user ?? {}) as Record<string, unknown>);

  return {
    userId,
    userName: user?.name ?? user?.email ?? "Member",
    userEmail: user?.email ?? null,
    userImageUrl: storageImageUrl ?? profileImageFromUser,
  };
}

async function buildRecentSessionsFromList(
  ctx: any,
  sessions: Doc<"gymSessions">[],
  limit: number,
) {
  const selectedSessions = sessions.slice(0, limit);
  const muscleCache = new Map<string, Doc<"muscleGroups"> | null>();
  const categoryCache = new Map<string, Doc<"muscleGroupCategories"> | null>();
  const activationCache = new Map<string, Doc<"exerciseMuscleActivations">[]>();

  return await Promise.all(
    selectedSessions.map(async (session: Doc<"gymSessions">) => {
      const [allExercises, muscleUsageSummary] = await Promise.all([
        listSessionExercisesWithNames(ctx, session._id),
        buildDetailedMuscleUsageSummary(ctx, [session]),
      ]);
      const exercises = historyExercises(session, allExercises);
      const topCategoryNames = await getTopCategoriesForSessionExercises(
        ctx,
        exercises,
        muscleCache,
        categoryCache,
        activationCache,
      );
      const imageUrl = session.imageStorageId
        ? await ctx.storage.getUrl(session.imageStorageId)
        : null;
      return {
        id: session._id,
        status: session.status,
        startedAt: session.startedAt,
        endedAt: session.endedAt ?? null,
        title: session.title ?? null,
        imageUrl,
        exercises,
        topCategoryNames,
        muscleUsageSummary,
        totalSets: session.totalSets ?? exercises.reduce((sum, e) => sum + e.setCount, 0),
      };
    }),
  );
}

/**
 * The parts of a recent-session row that a paginated history list needs:
 * exercises with icons and set counts, and the muscle groups that title the
 * row. Skips the photo and body-map summary that Home's builder also adds.
 */
export async function buildSessionListRows(ctx: any, sessions: Doc<"gymSessions">[]) {
  const muscleCache = new Map<string, Doc<"muscleGroups"> | null>();
  const categoryCache = new Map<string, Doc<"muscleGroupCategories"> | null>();
  const activationCache = new Map<string, Doc<"exerciseMuscleActivations">[]>();

  return await Promise.all(
    sessions.map(async (session) => {
      const exercises = historyExercises(
        session,
        await listSessionExercisesWithNames(ctx, session._id),
      );
      const topCategoryNames = await getTopCategoriesForSessionExercises(
        ctx,
        exercises,
        muscleCache,
        categoryCache,
        activationCache,
      );
      return {
        exercises: exercises.map((exercise) => ({
          exerciseName: exercise.exerciseName,
          exerciseType: exercise.exerciseType,
          icon: exercise.icon,
          setCount: exercise.setCount,
        })),
        topCategoryNames,
      };
    }),
  );
}

type DetailedMuscleUsageItem = {
  id: string;
  name: string;
  sets: number;
  activationWeightedSets: number;
  exercises: Array<{ name: string; sets: number }>;
};

async function buildDetailedMuscleUsageSummary(
  ctx: any,
  sessions: Doc<"gymSessions">[],
): Promise<DetailedMuscleUsageItem[]> {
  type MuscleEntry = {
    name: string;
    sets: number;
    activationWeightedSets: number;
    exercises: Map<string, { name: string; sets: number }>;
  };

  const byMuscle = new Map<string, MuscleEntry>();
  const muscleCache = new Map<string, Doc<"muscleGroups"> | null>();
  const exerciseCache = new Map<string, Doc<"exercises"> | null>();
  const activationCache = new Map<string, Doc<"exerciseMuscleActivations">[]>();

  for (const session of sessions) {
    const sessionExercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session", (q: any) => q.eq("sessionId", session._id))
      .collect();

    for (const sessionExercise of sessionExercises) {
      const setCount = await countMeaningfulSetsForSessionExercise(ctx, sessionExercise._id);
      if (setCount === 0) continue;

      const exerciseKey = String(sessionExercise.exerciseId);
      if (!exerciseCache.has(exerciseKey)) {
        exerciseCache.set(exerciseKey, await ctx.db.get(sessionExercise.exerciseId));
      }
      const exercise = exerciseCache.get(exerciseKey);
      const exerciseName = exercise?.name ?? "Unknown";

      if (!activationCache.has(exerciseKey)) {
        activationCache.set(
          exerciseKey,
          await ctx.db
            .query("exerciseMuscleActivations")
            .withIndex("by_exercise", (q: any) =>
              q.eq("exerciseId", sessionExercise.exerciseId),
            )
            .collect(),
        );
      }
      const activations = activationCache.get(exerciseKey) ?? [];

      for (const activation of activations) {
        const muscleKey = String(activation.muscleGroupId);
        if (!muscleCache.has(muscleKey)) {
          muscleCache.set(muscleKey, await ctx.db.get(activation.muscleGroupId));
        }
        const muscle = muscleCache.get(muscleKey);
        if (!muscle) continue;

        const weightedSets =
          setCount * Math.max(0, Math.min(100, activation.activationPercent ?? 100)) / 100;
        let current = byMuscle.get(muscleKey);
        if (!current) {
          current = {
            name: muscle.name,
            sets: 0,
            activationWeightedSets: 0,
            exercises: new Map(),
          };
          byMuscle.set(muscleKey, current);
        }

        // A single set can activate multiple muscles. Keep raw sets separate
        // from activation-weighted activity so consumers do not mistake the
        // muscle total for the workout's set count.
        current.sets += setCount;
        current.activationWeightedSets += weightedSets;
        const exerciseUsage = current.exercises.get(exerciseKey) ?? {
          name: exerciseName,
          sets: 0,
        };
        exerciseUsage.sets += weightedSets;
        current.exercises.set(exerciseKey, exerciseUsage);
      }
    }
  }

  return Array.from(byMuscle.entries())
    .map(([id, value]) => ({
      id,
      name: value.name,
      sets: value.sets,
      activationWeightedSets: value.activationWeightedSets,
      exercises: Array.from(value.exercises.values()).sort((a, b) => b.sets - a.sets),
    }))
    .sort((a, b) => b.sets - a.sets);
}

/**
 * Finished workouts list only exercises with logged sets. Older ones may still
 * hold planned rows that never got a set; hide them, don't delete. A live
 * workout keeps its planned rows.
 */
function historyExercises<T extends { setCount: number }>(session: Doc<"gymSessions">, exercises: T[]): T[] {
  return session.status === "active" ? exercises : exercises.filter((exercise) => exercise.setCount > 0);
}

async function listSessionExercisesWithNames(ctx: any, sessionId: Id<"gymSessions">) {
  const rows = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_order", (q: any) => q.eq("sessionId", sessionId))
    .collect();

  return await Promise.all(
    rows.map(async (row: Doc<"sessionExercises">) => {
      const exercise = await ctx.db.get(row.exerciseId);
      const sets = await listMeaningfulSetsForSessionExercise(ctx, row._id);
      return {
        sessionExerciseId: row._id,
        exerciseId: row.exerciseId,
        exerciseName: exercise?.name ?? "Exercise",
        exerciseType: exercise?.exerciseType,
        icon: exercise?.icon ?? null,
        setCount: sets.length,
        sets,
      };
    }),
  );
}

async function resolveCategoryForExercise(
  ctx: any,
  exerciseId: Id<"exercises">,
  muscleCache: Map<string, Doc<"muscleGroups"> | null>,
  categoryCache: Map<string, Doc<"muscleGroupCategories"> | null>,
  activationCache?: Map<string, Doc<"exerciseMuscleActivations">[]>,
) {
  const exerciseKey = String(exerciseId);
  let activations: Doc<"exerciseMuscleActivations">[];
  if (activationCache?.has(exerciseKey)) {
    activations = activationCache.get(exerciseKey) ?? [];
  } else {
    activations = await ctx.db
      .query("exerciseMuscleActivations")
      .withIndex("by_exercise", (q: any) => q.eq("exerciseId", exerciseId))
      .collect();
    activationCache?.set(exerciseKey, activations);
  }

  if (activations.length === 0) {
    return null;
  }

  // Primary attribution is the highest-activation muscle's category. Some
  // legacy/imported activation rows point to muscles whose category metadata
  // was removed. In that case, walk the remaining activation rows in the same
  // order and use the first valid category. The category is resolved once per
  // exercise, so secondary activations never duplicate weekly target credit.
  const sortedActivations = [...activations].sort(
    (a, b) => (b.activationPercent ?? 0) - (a.activationPercent ?? 0),
  );
  const seenCategoryKeys = new Set<string>();

  for (const activation of sortedActivations) {
    const muscleKey = String(activation.muscleGroupId);
    if (!muscleCache.has(muscleKey)) {
      muscleCache.set(muscleKey, await ctx.db.get(activation.muscleGroupId));
    }
    const muscle = muscleCache.get(muscleKey);
    if (!muscle?.categoryId) continue;

    const categoryKey = String(muscle.categoryId);
    if (seenCategoryKeys.has(categoryKey)) continue;
    seenCategoryKeys.add(categoryKey);

    if (!categoryCache.has(categoryKey)) {
      categoryCache.set(categoryKey, await ctx.db.get(muscle.categoryId));
    }
    const category = categoryCache.get(categoryKey);
    if (!category) continue;

    return {
      categoryId: category._id,
      categoryName: category.name,
      muscleName: muscle.name,
    };
  }

  return null;
}

async function getTopCategoriesForSessionExercises(
  ctx: any,
  exercises: Array<{ exerciseId: Id<"exercises">; setCount: number }>,
  muscleCache: Map<string, Doc<"muscleGroups"> | null>,
  categoryCache: Map<string, Doc<"muscleGroupCategories"> | null>,
  activationCache: Map<string, Doc<"exerciseMuscleActivations">[]>,
): Promise<string[]> {
  const categoryScores = new Map<string, { name: string; score: number }>();

  for (const exercise of exercises) {
    if (exercise.setCount <= 0) continue;

    const exerciseKey = String(exercise.exerciseId);
    if (!activationCache.has(exerciseKey)) {
      const activations = await ctx.db
        .query("exerciseMuscleActivations")
        .withIndex("by_exercise", (q: any) => q.eq("exerciseId", exercise.exerciseId))
        .collect();
      activationCache.set(exerciseKey, activations);
    }
    const activations = activationCache.get(exerciseKey) ?? [];
    if (activations.length === 0) continue;

    for (const activation of activations) {
      const muscleKey = String(activation.muscleGroupId);
      if (!muscleCache.has(muscleKey)) {
        muscleCache.set(muscleKey, await ctx.db.get(activation.muscleGroupId));
      }
      const muscle = muscleCache.get(muscleKey);
      if (!muscle?.categoryId) continue;

      const categoryKey = String(muscle.categoryId);
      if (!categoryCache.has(categoryKey)) {
        categoryCache.set(categoryKey, await ctx.db.get(muscle.categoryId));
      }
      const category = categoryCache.get(categoryKey);
      if (!category) continue;

      const weightedSets = exercise.setCount * ((activation.activationPercent ?? 100) / 100);
      if (weightedSets <= 0) continue;

      const current = categoryScores.get(categoryKey) ?? { name: category.name, score: 0 };
      current.score += weightedSets;
      categoryScores.set(categoryKey, current);
    }
  }

  return Array.from(categoryScores.values())
    .sort((a, b) => {
      if (b.score !== a.score) return b.score - a.score;
      return a.name.localeCompare(b.name);
    })
    .map((item) => item.name);
}

export const health = query({
  args: { refreshToken: v.optional(v.number()) },
  handler: async () => {
    return { ok: true, checkedAt: Date.now() };
  },
});

export const updateInfo = query({
  args: {},
  handler: async (ctx) => {
    const activeConfigs = await ctx.db
      .query("appUpdateConfigs")
      .withIndex("by_active", (q) => q.eq("isActive", true))
      .order("desc")
      .collect();

    const active = activeConfigs[0];
    if (!active) {
      return null;
    }
    return {
      latestVersion: active.latestVersion,
      minimumSupportedVersion: active.minimumSupportedVersion ?? null,
      message: active.message,
      updateLink: active.iosStoreUrl ?? active.androidStoreUrl ?? null,
    };
  },
});

export const weightProgress = query({
  args: { limit: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) {
      return {
        latestWeightLb: null,
        previousWeightLb: null,
        changeFromStartLb: null,
        entries: [],
      };
    }

    const limit = Math.max(1, Math.min(Math.floor(args.limit ?? 45), 180));
    const entries = await ctx.db
      .query("userWeightEntries")
      .withIndex("by_user_recorded_at", (q) => q.eq("userId", userId))
      .order("desc")
      .take(limit);
    const chronologicalEntries = [...entries].reverse();
    const latest =
      chronologicalEntries.length > 0
        ? chronologicalEntries[chronologicalEntries.length - 1]
        : null;
    const previous =
      chronologicalEntries.length > 1
        ? chronologicalEntries[chronologicalEntries.length - 2]
        : null;
    const first = chronologicalEntries[0] ?? null;

    return {
      latestWeightLb: latest?.weightLb ?? null,
      previousWeightLb: previous?.weightLb ?? null,
      changeFromStartLb:
        latest && first ? latest.weightLb - first.weightLb : null,
      entries: chronologicalEntries.map((entry) => ({
        id: entry._id,
        weightLb: entry.weightLb,
        recordedAt: entry.recordedAt,
      })),
    };
  },
});

export const MAX_WEIGHT_LB = 1_400;

/** Shared by the app's weigh-in mutation and the Coach/MCP body-weight tool. */
export async function recordWeightEntryForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: { weightLb: number; recordedAt?: number },
) {
  const normalizedWeightLb = Math.round(args.weightLb * 10) / 10;
  if (!Number.isFinite(normalizedWeightLb) || normalizedWeightLb <= 0) {
    throw new Error("Weight must be greater than 0.");
  }
  if (normalizedWeightLb > MAX_WEIGHT_LB) {
    throw new Error("Weight is outside the allowed range.");
  }

  const now = Date.now();
  const recordedAt =
    typeof args.recordedAt === "number" && Number.isFinite(args.recordedAt)
      ? args.recordedAt
      : now;
  const entryId = await ctx.db.insert("userWeightEntries", {
    userId,
    weightLb: normalizedWeightLb,
    recordedAt,
    createdAt: now,
    updatedAt: now,
  });

  return await ctx.db.get(entryId);
}

export const addWeightEntry = mutation({
  args: {
    weightLb: v.number(),
    recordedAt: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    return await recordWeightEntryForUser(ctx, userId, args);
  },
});

export const deleteWeightEntry = mutation({
  args: { entryId: v.id("userWeightEntries") },
  returns: v.object({ ok: v.boolean() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const entry = await ctx.db.get(args.entryId);
    if (!entry || entry.userId !== userId) throw new Error("Weight entry not found.");
    await ctx.db.delete(entry._id);
    return { ok: true };
  },
});

const linkedSessionSetValidator = v.object({
  id: v.string(),
  order: v.number(),
  reps: v.string(),
  weight: v.string(),
});

const linkedSessionExerciseValidator = v.object({
  sessionExerciseId: v.string(),
  exerciseId: v.string(),
  exerciseName: v.string(),
  exerciseType: v.optional(v.string()),
  icon: v.union(v.string(), v.null()),
  setCount: v.number(),
  sets: v.array(linkedSessionSetValidator),
});

const linkedMuscleExerciseValidator = v.object({
  name: v.string(),
  sets: v.number(),
});

const linkedMuscleUsageValidator = v.object({
  id: v.string(),
  name: v.string(),
  sets: v.number(),
  activationWeightedSets: v.number(),
  exercises: v.array(linkedMuscleExerciseValidator),
});

const linkedSessionValidator = v.object({
  id: v.string(),
  status: v.string(),
  startedAt: v.number(),
  endedAt: v.union(v.number(), v.null()),
  title: v.union(v.string(), v.null()),
  imageUrl: v.union(v.string(), v.null()),
  exercises: v.array(linkedSessionExerciseValidator),
  topCategoryNames: v.array(v.string()),
  muscleUsageSummary: v.array(linkedMuscleUsageValidator),
  totalSets: v.number(),
});

/** One owned session in the same shape as a home recent-session card. */
export const sessionForLink = query({
  args: { sessionId: v.id("gymSessions") },
  returns: v.union(linkedSessionValidator, v.null()),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) return null;

    const [linked] = await buildRecentSessionsFromList(ctx, [session], 1);
    return linked ?? null;
  },
});

export const recentSessions = query({
  args: { limit: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return [];

    const limit = Math.max(1, Math.min(args.limit ?? 8, 100));
    const sessions = await listCompletedUserSessions(ctx, userId, { limit });

    return await buildRecentSessionsFromList(ctx, sessions, limit);
  },
});

/** MCP gateway helper: auth is supplied by the caller's JWT subject, not ctx.auth. */
export const recentSessionsForUser = internalQuery({
  args: { userId: v.id("users"), limit: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const limit = Math.max(1, Math.min(args.limit ?? 8, 100));
    const sessions = await listCompletedUserSessions(ctx, args.userId, { limit });
    return await buildRecentSessionsFromList(ctx, sessions, limit);
  },
});

/** One indexed document read; the session list is maintained at workout completion. */
export const recommendationHistory = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return [];

    const cache = await ctx.db
      .query("exerciseRecommendationCaches")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .unique();

    return cache?.sessions ?? [];
  },
});

export const calendarSummary = query({
  args: { days: v.optional(v.number()), timeZone: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return { sessions: [], streak: 0, totalSessions: 0 };

    const days = clampCalendarDays(args.days);
    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const sessions = await listCompletedUserSessions(ctx, userId, {
      startedAt: calendarWindowStart(days, timeZone),
    });

    return buildCalendarSummaryFromSessions(sessions, days, timeZone);
  },
});

/** MCP gateway helper: auth is supplied by the caller's JWT subject, not ctx.auth. */
export const calendarSummaryForUser = internalQuery({
  args: {
    userId: v.id("users"),
    days: v.optional(v.number()),
    timeZone: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const days = clampCalendarDays(args.days);
    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const sessions = await listCompletedUserSessions(ctx, args.userId, {
      startedAt: calendarWindowStart(days, timeZone),
    });
    return buildCalendarSummaryFromSessions(sessions, days, timeZone);
  },
});

export const userProfileOverview = query({
  args: {
    userId: v.id("users"),
    days: v.optional(v.number()),
    recentSessionsLimit: v.optional(v.number()),
    timeZone: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const authUserId = await getAuthUserId(ctx);
    if (!authUserId) {
      return null;
    }

    const isSelf = authUserId === args.userId;
    const blockRelationship = isSelf
      ? { isBlockedByCurrentUser: false, isBlockedByOtherUser: false }
      : await getBlockRelationship(ctx, authUserId, args.userId);
    if (blockRelationship.isBlockedByOtherUser) {
      return null;
    }

    const targetUser = await ctx.db.get(args.userId);
    if (!targetUser) {
      return null;
    }

    const targetProfile = await ctx.db
      .query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", args.userId))
      .first();
    const gender = targetProfile?.gender ?? targetProfile?.sex ?? null;

    const isPrivate = targetProfile?.isPrivate ?? false;
    if (blockRelationship.isBlockedByCurrentUser || (isPrivate && !isSelf)) {
      const userSummary = await resolveUserSummary(ctx, args.userId);
      const following = blockRelationship.isBlockedByCurrentUser ? null : await ctx.db.query("userFriends")
        .withIndex("by_user_friend", (q) => q.eq("userId", authUserId).eq("friendUserId", args.userId)).first();
      return {
        userId: userSummary.userId,
        isSelf,
        isBlocked: blockRelationship.isBlockedByCurrentUser,
        isPrivate,
        isFollowing: Boolean(following),
        isFollowedBy: false,
        isFriend: false,
        name: userSummary.userName,
        email: null,
        imageUrl: userSummary.userImageUrl,
        gender: null,
        weeklySummary: {
          sessions: [],
          streak: 0,
          totalSessions: 0,
        },
        weeklyMuscleUsage: [],
        recentSessions: [],
      };
    }

    const days = clampCalendarDays(args.days);
    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const recentLimit = Math.max(1, Math.min(args.recentSessionsLimit ?? 5, 10));
    const [userSummary, sessions] = await Promise.all([
      resolveUserSummary(ctx, args.userId),
      listCompletedUserSessions(ctx, args.userId),
    ]);
    const [following, followedBy] = isSelf
      ? [null, null]
      : await Promise.all([
          ctx.db
            .query("userFriends")
            .withIndex("by_user_friend", (q) =>
              q.eq("userId", authUserId).eq("friendUserId", args.userId),
            )
            .first(),
          ctx.db
            .query("userFriends")
            .withIndex("by_user_friend", (q) =>
              q.eq("userId", args.userId).eq("friendUserId", authUserId),
            )
            .first(),
        ]);
    const currentWeekStart = weekStart(Date.now(), timeZone);
    const nextWeekStart = weekStart(currentWeekStart + 8 * DAY_MS, timeZone);
    const currentWeekSessions = sessions.filter(
      (session: Doc<"gymSessions">) =>
        session.startedAt >= currentWeekStart && session.startedAt < nextWeekStart,
    );
    const [recentSessions, weeklyMuscleUsage] = await Promise.all([
      buildRecentSessionsFromList(ctx, sessions, recentLimit),
      buildDetailedMuscleUsageSummary(ctx, currentWeekSessions),
    ]);
    const weeklySummary = buildCalendarSummaryFromSessions(sessions, days, timeZone);

    return {
      userId: userSummary.userId,
      isSelf,
      isBlocked: false,
      isPrivate,
      isFollowing: Boolean(following),
      isFollowedBy: Boolean(followedBy),
      isFriend: Boolean(following && followedBy),
      name: userSummary.userName,
      email: userSummary.userEmail,
      imageUrl: userSummary.userImageUrl,
      gender,
      weeklySummary,
      weeklyMuscleUsage,
      recentSessions,
    };
  },
});

export const recommendedToTrain = query({
  args: { timeZone: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return [];

    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const start = weekStart(Date.now(), timeZone);
    const recentWindowStart = start - RECENT_RECOMMENDATION_LOOKBACK_WEEKS * 7 * DAY_MS;
    const [recentSessions, goals, categories] = await Promise.all([
      ctx.db
        .query("gymSessions")
        .withIndex("by_user_status_started_at", (q: any) =>
          q.eq("userId", userId).eq("status", "completed").gte("startedAt", recentWindowStart),
        )
        .order("desc")
        .collect(),
      ctx.db
        .query("userGoals")
        .withIndex("by_user_active", (q) => q.eq("userId", userId).eq("isActive", true))
        .collect(),
      ctx.db.query("muscleGroupCategories").collect(),
    ]);
    categories.sort((a, b) => {
      const aOrder = typeof a.order === "number" ? a.order : Number.MAX_SAFE_INTEGER;
      const bOrder = typeof b.order === "number" ? b.order : Number.MAX_SAFE_INTEGER;
      if (aOrder !== bOrder) return aOrder - bOrder;
      return a.name.localeCompare(b.name);
    });

    const setCountByCategory = new Map<string, number>();
    const lastTrainedByCategory = new Map<string, number>();
    let chestFallbackCurrentSets = 0;
    let chestFallbackLastTrainedAt: number | null = null;
    const muscleCache = new Map<string, Doc<"muscleGroups"> | null>();
    const categoryCache = new Map<string, Doc<"muscleGroupCategories"> | null>();
    const activationCache = new Map<string, Doc<"exerciseMuscleActivations">[]>();
    const goalByCategory = new Map<string, number>();

    for (const goal of goals) {
      if (goal.goalType !== "muscle" || !goal.categoryId) continue;
      goalByCategory.set(String(goal.categoryId), goal.targetValue);
    }

    const targetCategoryKeys = new Set<string>();
    for (const category of categories) {
      const key = String(category._id);
      const targetSets = goalByCategory.get(key) ?? category.goalSetsPerWeek;
      if (targetSets > 0) {
        targetCategoryKeys.add(key);
      }
    }
    const unresolvedLastTrained = new Set(targetCategoryKeys);

    for (const session of recentSessions) {
      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();
      for (const sessionExercise of sessionExercises) {
        const setCount = await countMeaningfulSetsForSessionExercise(ctx, sessionExercise._id);
        if (setCount === 0) continue;

        const category = await resolveCategoryForExercise(
          ctx,
          sessionExercise.exerciseId,
          muscleCache,
          categoryCache,
          activationCache,
        );
        if (!category) continue;
        const key = String(category.categoryId);
        const isChestExercise =
          category.categoryName.toLowerCase() === "chest" ||
          CHEST_MUSCLE_NAMES.has(category.muscleName.toLowerCase());
        if (session.startedAt >= start) {
          setCountByCategory.set(key, (setCountByCategory.get(key) ?? 0) + setCount);
          if (isChestExercise) {
            chestFallbackCurrentSets += setCount;
          }
        }
        if (isChestExercise) {
          chestFallbackLastTrainedAt =
            chestFallbackLastTrainedAt === null
              ? session.startedAt
              : Math.max(chestFallbackLastTrainedAt, session.startedAt);
        }
        if (unresolvedLastTrained.has(key)) {
          lastTrainedByCategory.set(key, session.startedAt);
          unresolvedLastTrained.delete(key);
        }
      }
      if (session.startedAt < start && unresolvedLastTrained.size === 0) {
        break;
      }
    }

    // Muscles not trained in the lookback window still get a "last trained"
    // date from a bounded number of older sessions, so Home can say "40d ago".
    if (unresolvedLastTrained.size > 0) {
      const olderSessions = await ctx.db
        .query("gymSessions")
        .withIndex("by_user_status_started_at", (q: any) =>
          q.eq("userId", userId).eq("status", "completed").lt("startedAt", recentWindowStart),
        )
        .order("desc")
        .take(OLDER_LAST_TRAINED_SESSION_LIMIT);
      for (const session of olderSessions) {
        const sessionExercises = await ctx.db
          .query("sessionExercises")
          .withIndex("by_session", (q) => q.eq("sessionId", session._id))
          .collect();
        for (const sessionExercise of sessionExercises) {
          const category = await resolveCategoryForExercise(
            ctx,
            sessionExercise.exerciseId,
            muscleCache,
            categoryCache,
            activationCache,
          );
          if (!category) continue;
          const key = String(category.categoryId);
          const isChestExercise =
            category.categoryName.toLowerCase() === "chest" ||
            CHEST_MUSCLE_NAMES.has(category.muscleName.toLowerCase());
          const wanted = unresolvedLastTrained.has(key) || (isChestExercise && chestFallbackLastTrainedAt === null);
          if (!wanted) continue;
          if ((await countMeaningfulSetsForSessionExercise(ctx, sessionExercise._id)) === 0) continue;
          if (isChestExercise && chestFallbackLastTrainedAt === null) chestFallbackLastTrainedAt = session.startedAt;
          if (unresolvedLastTrained.has(key)) {
            lastTrainedByCategory.set(key, session.startedAt);
            unresolvedLastTrained.delete(key);
          }
        }
        if (unresolvedLastTrained.size === 0) break;
      }
    }

    const recommendedCategories = categories
      .map((category) => {
        const key = String(category._id);
        const currentSets = setCountByCategory.get(key) ?? 0;
        const targetSets = goalByCategory.get(key) ?? category.goalSetsPerWeek;
        const lastTrainedAt = lastTrainedByCategory.get(key) ?? null;
        return {
          id: category._id,
          name: category.name,
          currentSets,
          targetSets,
          lastTrainedAt,
        };
      })
      .filter((item) => item.targetSets > 0);

    const chestCategory = categories.find((category) => category.name.toLowerCase() === "chest");
    const chestCategoryKey = chestCategory ? String(chestCategory._id) : null;
    const chestCategoryTargetSets =
      chestCategoryKey !== null
        ? goalByCategory.get(chestCategoryKey) ?? chestCategory?.goalSetsPerWeek ?? 0
        : 0;
    const shouldAddChestFallback =
      !recommendedCategories.some((item) => item.name.toLowerCase() === "chest") &&
      (chestFallbackCurrentSets > 0 || chestFallbackLastTrainedAt !== null || chestCategoryTargetSets <= 0);

    if (shouldAddChestFallback) {
      recommendedCategories.push({
        id: chestCategory?._id ?? ("chest" as any),
        name: "Chest",
        currentSets: chestFallbackCurrentSets,
        targetSets: chestCategoryTargetSets > 0 ? chestCategoryTargetSets : CHEST_FALLBACK_TARGET_SETS,
        lastTrainedAt: chestFallbackLastTrainedAt,
      });
    }

    recommendedCategories
      .sort((a, b) => {
        const aRatio =
          a.targetSets > 0 ? a.currentSets / a.targetSets : a.currentSets > 0 ? 1 : 0;
        const bRatio =
          b.targetSets > 0 ? b.currentSets / b.targetSets : b.currentSets > 0 ? 1 : 0;
        return aRatio - bRatio;
      });

    const overallSummary = recommendedCategories.reduce(
      (summary, item) => ({
        id: "all" as const,
        name: "All",
        currentSets: summary.currentSets + item.currentSets,
        targetSets: summary.targetSets + item.targetSets,
        lastTrainedAt:
          item.lastTrainedAt === null
            ? summary.lastTrainedAt
            : summary.lastTrainedAt === null
              ? item.lastTrainedAt
              : Math.max(summary.lastTrainedAt, item.lastTrainedAt),
      }),
      {
        id: "all" as const,
        name: "All",
        currentSets: 0,
        targetSets: 0,
        lastTrainedAt: null as number | null,
      },
    );

    return overallSummary.targetSets > 0
      ? [overallSummary, ...recommendedCategories]
      : recommendedCategories;
  },
});

type WeeklyCategorySetSummary = {
  kind: string;
  reps?: number;
  weightLb?: number;
  durationMinutes?: number;
  durationSeconds?: number;
  distanceMiles?: number;
  effort?: number;
  quality?: number;
};

const weeklyCategoryExerciseValidator = v.object({
  exerciseName: v.string(),
  exerciseType: v.union(v.string(), v.null()),
  icon: v.union(v.string(), v.null()),
  setCount: v.number(),
  sets: v.array(v.object({
    kind: v.string(),
    reps: v.optional(v.number()),
    weightLb: v.optional(v.number()),
    durationMinutes: v.optional(v.number()),
    durationSeconds: v.optional(v.number()),
    distanceMiles: v.optional(v.number()),
    effort: v.optional(v.number()),
    quality: v.optional(v.number()),
  })),
});

const weeklyCategorySessionValidator = v.object({
  sessionId: v.id("gymSessions"),
  startedAt: v.number(),
  endedAt: v.union(v.number(), v.null()),
  title: v.union(v.string(), v.null()),
  exercises: v.array(weeklyCategoryExerciseValidator),
});

const weeklyCategoryLastExerciseValidator = v.object({
  exerciseName: v.string(),
  trainedAt: v.number(),
  setCount: v.number(),
});

export const weeklyCategoryActivity = query({
  args: {
    categoryId: v.id("muscleGroupCategories"),
    timeZone: v.optional(v.string()),
  },
  returns: v.union(
    v.object({
      categoryName: v.string(),
      sessions: v.array(weeklyCategorySessionValidator),
      lastExercise: v.union(weeklyCategoryLastExerciseValidator, v.null()),
    }),
    v.null(),
  ),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;

    const category = await ctx.db.get(args.categoryId);
    if (!category) return null;

    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const start = weekStart(Date.now(), timeZone);
    const allSessions = await listCompletedUserSessions(ctx, userId);
    const sessions = allSessions.filter((s: Doc<"gymSessions">) => s.startedAt >= start);

    const muscleCache = new Map<string, Doc<"muscleGroups"> | null>();
    const categoryCache = new Map<string, Doc<"muscleGroupCategories"> | null>();
    const activationCache = new Map<string, Doc<"exerciseMuscleActivations">[]>();
    const result: Array<{
      sessionId: Id<"gymSessions">;
      startedAt: number;
      endedAt: number | null;
      title: string | null;
      exercises: Array<{
        exerciseName: string;
        exerciseType: string | null;
        icon: string | null;
        setCount: number;
        sets: WeeklyCategorySetSummary[];
      }>;
    }> = [];

    let lastExercise: {
      exerciseName: string;
      trainedAt: number;
      setCount: number;
    } | null = null;

    for (const session of sessions) {
      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();
      const exercisesInCategory: Array<{
        exerciseName: string;
        exerciseType: string | null;
        icon: string | null;
        setCount: number;
        sets: WeeklyCategorySetSummary[];
      }> = [];

      for (const se of sessionExercises) {
        const setDocs = (await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise", (q: any) => q.eq("sessionExerciseId", se._id))
          .collect()).sort((a: Doc<"exerciseSets">, b: Doc<"exerciseSets">) => a.order - b.order);
        const sets = setDocs.filter((set: Doc<"exerciseSets">) => hasMeaningfulSetMetrics(set.metrics));
        if (sets.length === 0) continue;

        const categoryInfo = await resolveCategoryForExercise(
          ctx,
          se.exerciseId,
          muscleCache,
          categoryCache,
          activationCache,
        );
        if (!categoryInfo || String(categoryInfo.categoryId) !== String(args.categoryId)) continue;

        const exercise = await ctx.db.get(se.exerciseId);
        exercisesInCategory.push({
          exerciseName: exercise?.name ?? "Exercise",
          exerciseType: exercise?.exerciseType ?? null,
          icon: exercise?.icon ?? null,
          setCount: sets.length,
          sets: sets.map((set: Doc<"exerciseSets">): WeeklyCategorySetSummary => ({ ...set.metrics, kind: set.metrics.kind })),
        });
      }

      if (exercisesInCategory.length > 0) {
        result.push({
          sessionId: session._id,
          startedAt: session.startedAt,
          endedAt: session.endedAt ?? null,
          title: session.title ?? null,
          exercises: exercisesInCategory,
        });
      }
    }

    result.sort((a, b) => b.startedAt - a.startedAt);

    if (result.length === 0) {
      for (const session of allSessions) {
        const sessionExercises = await ctx.db
          .query("sessionExercises")
          .withIndex("by_session", (q) => q.eq("sessionId", session._id))
          .collect();

        for (const se of sessionExercises) {
          const setCount = await countMeaningfulSetsForSessionExercise(ctx, se._id);
          if (setCount === 0) continue;

          const categoryInfo = await resolveCategoryForExercise(
            ctx,
            se.exerciseId,
            muscleCache,
            categoryCache,
            activationCache,
          );
          if (!categoryInfo || String(categoryInfo.categoryId) !== String(args.categoryId)) continue;

          const exercise = await ctx.db.get(se.exerciseId);
          lastExercise = {
            exerciseName: exercise?.name ?? "Exercise",
            trainedAt: session.startedAt,
            setCount,
          };
          break;
        }

        if (lastExercise) break;
      }
    }

    return {
      categoryName: category.name,
      sessions: result,
      lastExercise,
    };
  },
});

export const muscleUsageSummary = query({
  args: {
    timeZone: v.optional(v.string()),
    weekAnchor: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return [];

    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const anchor =
      typeof args.weekAnchor === "number" && Number.isFinite(args.weekAnchor)
        ? args.weekAnchor
        : Date.now();
    const start = weekStart(anchor, timeZone);
    const end = weekStart(start + 8 * DAY_MS, timeZone);
    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "completed").gte("startedAt", start).lt("startedAt", end),
      )
      .collect();

    return await buildDetailedMuscleUsageSummary(ctx, sessions);
  },
});

export const userMuscleUsageSummary = query({
  args: {
    userId: v.id("users"),
    timeZone: v.optional(v.string()),
    weekAnchor: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const authUserId = await getAuthUserId(ctx);
    if (!authUserId) return [];

    if (authUserId !== args.userId) {
      const hidden = await usersAreHiddenFromEachOther(ctx, authUserId, args.userId);
      if (hidden || !(await canViewProfileTraining(ctx, authUserId, args.userId))) return [];
    }

    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const anchor =
      typeof args.weekAnchor === "number" && Number.isFinite(args.weekAnchor)
        ? args.weekAnchor
        : Date.now();
    const start = weekStart(anchor, timeZone);
    const end = weekStart(start + 8 * DAY_MS, timeZone);
    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", args.userId).eq("status", "completed").gte("startedAt", start).lt("startedAt", end),
      )
      .collect();

    return await buildDetailedMuscleUsageSummary(ctx, sessions);
  },
});

export const recentExercises = query({
  args: { limit: v.optional(v.number()), days: v.optional(v.number()) },
  returns: v.array(v.object({
    id: v.id("exercises"),
    name: v.string(),
    icon: v.optional(v.string()),
    exerciseType: v.string(),
    lastUsedAt: v.number(),
  })),
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return [];
    // Dashboard previews keep their small existing limit. Catalogs can request
    // a time window so their date badges aren't limited to the latest 20 IDs.
    const days = args.days === undefined ? undefined : Math.max(1, Math.min(Math.floor(args.days), 90));
    const limit = days === undefined
      ? Math.max(3, Math.min(args.limit ?? 10, 20))
      : Math.max(1, Math.min(args.limit ?? 1000, 1000));
    const sessions = await listCompletedUserSessions(ctx, userId, days === undefined
      ? { limit: 40 }
      : { startedAt: Date.now() - days * DAY_MS, limit: 400 });
    const exerciseMap = new Map<string, {
      id: Id<"exercises">;
      name: string;
      icon?: string;
      exerciseType: string;
      lastUsedAt: number;
    }>();

    for (const session of sessions) {
      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();
      for (const sessionExercise of sessionExercises) {
        const key = String(sessionExercise.exerciseId);
        const existing = exerciseMap.get(key);
        // Sessions are newest first; fetch each exercise document only once.
        if (existing && existing.lastUsedAt >= session.startedAt) continue;
        const exercise = await ctx.db.get(sessionExercise.exerciseId);
        if (!exercise) continue;
        if (!existing || session.startedAt > existing.lastUsedAt) {
          exerciseMap.set(key, {
            id: exercise._id,
            name: exercise.name,
            icon: exercise.icon,
            exerciseType: exercise.exerciseType,
            lastUsedAt: session.startedAt,
          });
        }
      }
    }

    return Array.from(exerciseMap.values())
      .sort((a, b) => b.lastUsedAt - a.lastUsedAt)
      .slice(0, limit);
  },
});

export const activityFeed = query({
  args: { limit: v.optional(v.number()), timeZone: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return [];
    const limit = Math.max(3, Math.min(args.limit ?? 8, 20));
    const timeZone = resolveCalendarTimeZone(args.timeZone);
    const hiddenUserIds = await getHiddenUserIdsForUser(ctx, userId);
    const [followingRecords, followerRecords] = await Promise.all([
      ctx.db
        .query("userFriends")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .collect(),
      ctx.db
        .query("userFriends")
        .withIndex("by_friend", (q) => q.eq("friendUserId", userId))
        .collect(),
    ]);
    const followingUserIds = new Set(
      followingRecords.map((follow) => String(follow.friendUserId)),
    );
    const followerUserIds = new Set(
      followerRecords.map((follow) => String(follow.userId)),
    );
    const allSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_status_started_at", (q) => q.eq("status", "completed"))
      .order("desc")
      .take(Math.max(limit * 8, 40));

    const visibleUserIds = await visibleTrainingUserIds(ctx, userId, allSessions.map((session) => session.userId));
    const sessions = allSessions
      .filter(
        (session: Doc<"gymSessions">) =>
          String(session.userId) !== String(userId) &&
          !hiddenUserIds.has(String(session.userId)) && visibleUserIds.has(String(session.userId)),
      );

    const feed = await Promise.all(
      sessions.map(async (session: Doc<"gymSessions">) => {
        const userKey = String(session.userId);
        const [sessionExercises, sets] = await Promise.all([
          ctx.db.query("sessionExercises")
            .withIndex("by_session", (q) => q.eq("sessionId", session._id))
            .collect(),
          ctx.db.query("exerciseSets")
            .withIndex("by_session", (q) => q.eq("sessionId", session._id))
            .collect(),
        ]);
        const exerciseIds = new Set(sessionExercises.map((exercise) => String(exercise._id)));
        const totalSets = sets.filter((set) =>
          exerciseIds.has(String(set.sessionExerciseId)) && hasMeaningfulSetMetrics(set.metrics),
        ).length;
        return {
          id: session._id,
          userId: session.userId,
          startedAt: session.startedAt,
          durationMinutes:
            session.totalDurationMinutes ??
            Math.max(1, Math.round(((session.endedAt ?? Date.now()) - session.startedAt) / 60000)),
          exercisesCount: sessionExercises.length,
          setsCount: totalSets,
          isFollowing: followingUserIds.has(userKey),
          isFollowedBy: followerUserIds.has(userKey),
          isFriend:
            followingUserIds.has(userKey) && followerUserIds.has(userKey),
        };
      }),
    );

    const selectedFeed = feed
      .sort((a, b) => {
        const getActivityScore = (item: (typeof feed)[number]) => {
          const ageHours = Math.max(0, (Date.now() - item.startedAt) / (60 * 60 * 1000));
          const recencyScore = Math.max(0, 96 - ageHours);
          const relationshipBoost = item.isFriend
            ? 18
            : item.isFollowing
              ? 10
              : item.isFollowedBy
                ? 6
                : 0;
          const setQualityBoost = Math.min(item.setsCount, 12) * 0.75;
          const tinyWorkoutPenalty = item.setsCount <= 2 ? 18 : 0;
          return recencyScore + relationshipBoost + setQualityBoost - tinyWorkoutPenalty;
        };

        const scoreDelta = getActivityScore(b) - getActivityScore(a);
        if (scoreDelta !== 0) return scoreDelta;
        return b.startedAt - a.startedAt;
      })
      .slice(0, limit);

    // Names, avatars and streaks do not affect ranking. Hydrate only the
    // displayed rows, and share in-flight reads for repeat authors.
    const summaries = new Map<string, Promise<UserSummary>>();
    const streaks = new Map<string, Promise<number>>();
    return await Promise.all(selectedFeed.map(async (item) => {
      const key = String(item.userId);
      if (!summaries.has(key)) summaries.set(key, resolveUserSummary(ctx, item.userId));
      if (!streaks.has(key)) streaks.set(key, currentWorkoutStreak(ctx, item.userId, timeZone));
      const [summary, streak] = await Promise.all([summaries.get(key)!, streaks.get(key)!]);
      return {
        ...item,
        streak,
        userName: summary.userName,
        userEmail: summary.userEmail,
        userImageUrl: summary.userImageUrl,
      };
    }));
  },
});

const LEADERBOARD_CACHE_KEY = "last_60_days";
const LEADERBOARD_WINDOW_DAYS = 60;
const LEADERBOARD_SESSION_WEIGHT = 20;

function recordedActivityDurationMinutes(
  sets: Array<{ metrics: any }>,
): number | null {
  const minutes = sets.reduce((total, set) => {
    const metrics = set.metrics;
    if (
      metrics?.kind !== "activity" ||
      typeof metrics.durationMinutes !== "number" ||
      !Number.isFinite(metrics.durationMinutes) ||
      metrics.durationMinutes <= 0
    ) {
      return total;
    }
    return total + metrics.durationMinutes;
  }, 0);
  return minutes > 0 ? minutes : null;
}

function sessionDurationMinutes(
  startedAt: number,
  endedAt: number,
  sets: Array<{ metrics: any }>,
): number {
  return Math.max(
    1,
    Math.round(
      recordedActivityDurationMinutes(sets) ?? ((endedAt - startedAt) / 60000),
    ),
  );
}

async function buildLeaderboardEntries(
  ctx: any,
  periodStart: number,
  loadedSessions?: Doc<"gymSessions">[],
): Promise<LeaderboardEntry[]> {
  const sessionsInRange = loadedSessions ?? await ctx.db
    .query("gymSessions")
    .withIndex("by_status_started_at", (q: any) =>
      q.eq("status", "completed").gte("startedAt", periodStart),
    )
    .order("desc")
    .collect();

  type UserStats = { userId: Id<"users">; sessionsCount: number; setsCount: number };
  const byUser = new Map<string, UserStats>();

  for (const session of sessionsInRange) {
    const userKey = String(session.userId);
    const prev = byUser.get(userKey) ?? {
      userId: session.userId,
      sessionsCount: 0,
      setsCount: 0,
    };
    prev.sessionsCount += 1;
    prev.setsCount += session.totalSets ?? 0;
    byUser.set(userKey, prev);
  }

  const entries: LeaderboardEntry[] = [];

  for (const stats of byUser.values()) {
    const [summary, streak] = await Promise.all([
      resolveUserSummary(ctx, stats.userId),
      currentWorkoutStreak(ctx, stats.userId, DEFAULT_CALENDAR_TIME_ZONE),
    ]);
    const score = stats.sessionsCount * LEADERBOARD_SESSION_WEIGHT + stats.setsCount;
    entries.push({
      userId: stats.userId,
      userName: summary.userName,
      userEmail: summary.userEmail,
      userImageUrl: summary.userImageUrl,
      sessionsCount: stats.sessionsCount,
      setsCount: stats.setsCount,
      streak,
      score,
      rank: null,
    });
  }

  entries.sort((a, b) => b.score - a.score);

  return entries.map((entry, index) => ({
    ...entry,
    rank: index < 5 ? index + 1 : null,
  }));
}

export const leaderboard = query({
  args: {},
  handler: async (ctx) => {
    const currentUserId = await getAuthUserId(ctx);
    if (!currentUserId) return [];
    const hiddenUserIds = await getHiddenUserIdsForUser(ctx, currentUserId);
    const [followingRecords, followerRecords] = await Promise.all([
      ctx.db
        .query("userFriends")
        .withIndex("by_user", (q) => q.eq("userId", currentUserId))
        .collect(),
      ctx.db
        .query("userFriends")
        .withIndex("by_friend", (q) => q.eq("friendUserId", currentUserId))
        .collect(),
    ]);
    const followingUserIds = new Set(
      followingRecords.map((follow) => String(follow.friendUserId)),
    );
    const followerUserIds = new Set(
      followerRecords.map((follow) => String(follow.userId)),
    );

    const cache = await ctx.db
      .query("leaderboardCache")
      .withIndex("by_key", (q: any) => q.eq("key", LEADERBOARD_CACHE_KEY))
      .first();

    // Scheduled refresh owns rebuilding. Empty and older snapshots remain valid
    // reads; a missing snapshot is initialized by the scheduled refresh.
    const entries: LeaderboardEntry[] = cache?.entries.map(entry => ({ ...entry, streak: entry.streak ?? 0 })) ?? [];

    const visibleUserIds = await visibleTrainingUserIds(ctx, currentUserId, entries.map((entry: LeaderboardEntry) => entry.userId));
    const visibleEntries = entries.filter((entry: LeaderboardEntry) => {
      return !hiddenUserIds.has(String(entry.userId)) && visibleUserIds.has(String(entry.userId));
    });
    // The snapshot only rebuilds when sessions change, so names and photos
    // in it can be stale. Read them live, as the activity feed does.
    const summaries = await Promise.all(
      visibleEntries.map((entry: LeaderboardEntry) => resolveUserSummary(ctx, entry.userId)),
    );
    return visibleEntries
      .map((entry: LeaderboardEntry, index: number) => {
        const userKey = String(entry.userId);
        const isFollowing = followingUserIds.has(userKey);
        const isFollowedBy = followerUserIds.has(userKey);
        const summary = summaries[index];
        return {
          ...entry,
          userName: summary.userName,
          userEmail: summary.userEmail,
          userImageUrl: summary.userImageUrl,
          rank: index < 5 ? index + 1 : null,
          isSelf: userKey === String(currentUserId),
          isFollowing,
          isFollowedBy,
          isFriend: isFollowing && isFollowedBy,
        };
      });
  },
});

export const refreshLeaderboardCache = internalMutation({
  args: {},
  handler: async (ctx) => {
    const now = Date.now();
    // Rolling window: only sessions started in the last 60 days count.
    const periodStart = now - LEADERBOARD_WINDOW_DAYS * DAY_MS;
    const existing = await ctx.db
      .query("leaderboardCache")
      .withIndex("by_key", (q: any) => q.eq("key", LEADERBOARD_CACHE_KEY))
      .first();

    const sessions = await ctx.db.query("gymSessions")
      .withIndex("by_status_started_at", q => q.eq("status", "completed").gte("startedAt", periodStart))
      .order("desc").collect();
    // Identity/time/count changes include completion, reopening, deletion and
    // historical date edits. Daily rebuilding also refreshes older streaks and
    // cached profile display data. Compare exact inputs rather than a lossy hash.
    const sourceKey = JSON.stringify([
      toCalendarDateKey(getCalendarDateParts(now, new Intl.DateTimeFormat("en-US", {
        timeZone: DEFAULT_CALENDAR_TIME_ZONE, year: "numeric", month: "2-digit", day: "2-digit",
      }))),
      sessions.map(session => [session._id, session.userId, session.startedAt, session.totalSets ?? 0]),
    ]);
    if (existing?.sourceKey === sourceKey) {
      return { updatedAt: existing.generatedAt, entriesCount: existing.entries.length, rebuilt: false };
    }
    const entries = await buildLeaderboardEntries(ctx, periodStart, sessions);

    const value = {
      sourceKey,
      key: LEADERBOARD_CACHE_KEY,
      periodStart,
      periodEnd: now,
      generatedAt: now,
      entries,
    };

    if (existing) {
      await ctx.db.patch(existing._id, value);
    } else {
      await ctx.db.insert("leaderboardCache", value);
    }

    return { updatedAt: now, entriesCount: entries.length, rebuilt: true };
  },
});

export const unfinishedSession = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) return { hasUnfinished: false };

    const session = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) => q.eq("userId", userId).eq("status", "active"))
      .order("desc")
      .first();

    if (!session) return { hasUnfinished: false };

    const durationMinutes = Math.max(1, Math.floor((Date.now() - session.startedAt) / 60000));
    return {
      hasUnfinished: true,
      session: {
        id: session._id,
        startedAt: session.startedAt,
        durationMinutes,
        status: session.status,
      },
    };
  },
});

function metricNumber(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function byStoredOrder<T extends { order: number; _id: string }>(rows: T[]): T[] {
  return [...rows].sort((a, b) => a.order - b.order || String(a._id).localeCompare(String(b._id)));
}

export function describeWorkoutSet(
  set: { _id: Id<"exerciseSets">; metrics: unknown; notes?: string },
  position: number,
) {
  const metrics = (set.metrics ?? {}) as {
    kind?: string;
    reps?: number;
    weightLb?: number;
    durationMinutes?: number;
    durationSeconds?: number;
    distanceMiles?: number;
    calories?: number;
    effort?: number;
    quality?: number;
  };
  const notes = typeof set.notes === "string" && set.notes.length > 0 ? set.notes : null;
  return {
    setId: set._id,
    order: position,
    kind: typeof metrics.kind === "string" ? metrics.kind : "unknown",
    reps: metricNumber(metrics.reps),
    weightLb: metricNumber(metrics.weightLb),
    durationMinutes: metricNumber(metrics.durationMinutes),
    durationSeconds: metricNumber(metrics.durationSeconds),
    distanceMiles: metricNumber(metrics.distanceMiles),
    calories: metricNumber(metrics.calories),
    effort: metricNumber(metrics.effort),
    quality: metricNumber(metrics.quality),
    completed: setHasLoggedWork(metrics),
    notes,
  };
}

export const activeSetDetailsValidator = v.object({
  setId: v.id("exerciseSets"),
  order: v.number(),
  kind: v.string(),
  reps: v.union(v.number(), v.null()),
  weightLb: v.union(v.number(), v.null()),
  durationMinutes: v.union(v.number(), v.null()),
  durationSeconds: v.union(v.number(), v.null()),
  distanceMiles: v.union(v.number(), v.null()),
  calories: v.union(v.number(), v.null()),
  effort: v.union(v.number(), v.null()),
  quality: v.union(v.number(), v.null()),
  completed: v.boolean(),
  notes: v.union(v.string(), v.null()),
});

export const unfinishedSessionDetailsValidator = v.union(
  v.object({ hasUnfinished: v.literal(false) }),
  v.object({
    hasUnfinished: v.literal(true),
    session: v.object({
      id: v.id("gymSessions"),
      startedAt: v.number(),
      durationMinutes: v.number(),
      status: v.literal("active"),
      title: v.union(v.string(), v.null()),
      notes: v.union(v.string(), v.null()),
      exercises: v.array(v.object({
        sessionExerciseId: v.id("sessionExercises"),
        exerciseId: v.id("exercises"),
        name: v.string(),
        exerciseType: v.union(v.string(), v.null()),
        order: v.number(),
        notes: v.union(v.string(), v.null()),
        sets: v.array(activeSetDetailsValidator),
        setSuggestions: v.optional(v.array(sessionSetSuggestion)),
      })),
    }),
  }),
);

/** Full active workout for the MCP caller. Auth is the JWT subject, not ctx.auth. */
export async function loadUnfinishedSessionForUser(
  ctx: QueryCtx,
  userId: Id<"users">,
  now: number = Date.now(),
) {
  const session = await ctx.db
    .query("gymSessions")
    .withIndex("by_user_status_started_at", (q) =>
      q.eq("userId", userId).eq("status", "active"),
    )
    .order("desc")
    .first();

  if (!session) return { hasUnfinished: false as const };
  const [sessionExercises, allSets] = await Promise.all([
    ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", session._id)).collect(),
    ctx.db.query("exerciseSets").withIndex("by_session_order", (q) => q.eq("sessionId", session._id)).collect(),
  ]);
  const setsByExercise = new Map<string, typeof allSets>();
  for (const set of allSets) {
    const key = String(set.sessionExerciseId);
    const group = setsByExercise.get(key);
    if (group) group.push(set);
    else setsByExercise.set(key, [set]);
  }
  const exercises = [];
  for (const [index, sessionExercise] of byStoredOrder(sessionExercises).entries()) {
    const exercise = await ctx.db.get(sessionExercise.exerciseId);
    const sets = byStoredOrder(setsByExercise.get(String(sessionExercise._id)) ?? []).map((set, setIndex) =>
      describeWorkoutSet(set, setIndex + 1),
    );
    exercises.push({
      sessionExerciseId: sessionExercise._id,
      exerciseId: sessionExercise.exerciseId,
      name: exercise?.name ?? "Unknown exercise",
      exerciseType: exercise?.exerciseType ?? null,
      order: index + 1,
      notes: sessionExercise.notes && sessionExercise.notes.length > 0 ? sessionExercise.notes : null,
      sets,
      setSuggestions: sessionExercise.setSuggestions?.length ? sessionExercise.setSuggestions : undefined,
    });
  }
  return {
    hasUnfinished: true as const,
    session: {
      id: session._id,
      startedAt: session.startedAt,
      durationMinutes: Math.max(1, Math.floor((now - session.startedAt) / 60000)),
      status: "active" as const,
      title: session.title ?? null,
      notes: session.notes ?? null,
      exercises,
    },
  };
}

/** MCP gateway helper: auth is supplied by the caller's JWT subject, not ctx.auth. */
export const unfinishedSessionForUser = internalQuery({
  args: { userId: v.id("users") },
  returns: unfinishedSessionDetailsValidator,
  handler: async (ctx, args) => {
    return await loadUnfinishedSessionForUser(ctx, args.userId);
  },
});

export const activeSessionContributions = query({
  args: {
    sessionId: v.id("gymSessions"),
    timeZone: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId || session.status !== "active") {
      return null;
    }

    const timeZone = resolveCalendarTimeZone(args.timeZone);
    if (session.startedAt < weekStart(Date.now(), timeZone)) {
      return null;
    }

    const sessionExercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session", (q) => q.eq("sessionId", session._id))
      .collect();
    const categories = new Map<string, { categoryId: string; name: string; setCount: number }>();

    for (const sessionExercise of sessionExercises) {
      const setCount = await countMeaningfulSetsForSessionExercise(ctx, sessionExercise._id);
      if (setCount === 0) continue;
      const category = await resolveCategoryForExercise(
        ctx,
        sessionExercise.exerciseId,
        new Map(),
        new Map(),
        new Map(),
      );
      if (!category) continue;
      const key = String(category.categoryId);
      const current = categories.get(key) ?? {
        categoryId: key,
        name: category.categoryName,
        setCount: 0,
      };
      current.setCount += setCount;
      categories.set(key, current);
    }

    return {
      sessionId: String(session._id),
      categories: Array.from(categories.values()),
      muscles: await buildDetailedMuscleUsageSummary(ctx, [session]),
    };
  },
});

const SESSION_TITLE_LIMIT = 120;
const SESSION_NOTES_LIMIT = 2000;

function clipOptionalText(value: string | undefined, limit: number): string | undefined {
  const trimmed = value?.trim();
  if (!trimmed) return undefined;
  return trimmed.slice(0, limit);
}

/** Latest active workout for this user, or a new one. An existing workout is returned unchanged. */
export async function createActiveSessionForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  args: { startedAt?: number; title?: string; notes?: string } = {},
): Promise<{ session: Doc<"gymSessions">; created: boolean }> {
  const existing = await ctx.db
    .query("gymSessions")
    .withIndex("by_user_status_started_at", (q) =>
      q.eq("userId", userId).eq("status", "active"),
    )
    .order("desc")
    .first();
  if (existing) return { session: existing, created: false };

  const now = Date.now();
  const startedAt =
    typeof args.startedAt === "number" && Number.isFinite(args.startedAt)
      ? args.startedAt
      : now;
  const title = clipOptionalText(args.title, SESSION_TITLE_LIMIT);
  const notes = clipOptionalText(args.notes, SESSION_NOTES_LIMIT);
  const id = await ctx.db.insert("gymSessions", {
    userId,
    status: "active",
    startedAt,
    createdAt: now,
    updatedAt: now,
    totalSets: 0,
    totalVolumeLb: 0,
    totalDurationMinutes: 0,
    ...(title !== undefined ? { title } : {}),
    ...(notes !== undefined ? { notes } : {}),
  });
  const session = await ctx.db.get(id);
  if (!session) throw new Error("Failed to create session");
  return { session, created: true };
}

export const createSession = mutation({
  args: { startedAt: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const { session } = await createActiveSessionForUser(ctx, userId, args);
    return session;
  },
});

export async function completeSessionForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionId: Id<"gymSessions">,
) {
  const session = await ctx.db.get(sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  if (session.status === "completed") {
    return session;
  }
  if (session.status !== "active") {
    throw new Error("Only active sessions can be completed");
  }

  // Clean up empty sets before completing
  const [allSets, sessionExercises] = await Promise.all([
    ctx.db
      .query("exerciseSets")
      .withIndex("by_session_order", (q) => q.eq("sessionId", sessionId))
      .collect(),
    ctx.db
      .query("sessionExercises")
      .withIndex("by_session_order", (q) => q.eq("sessionId", sessionId))
      .collect(),
  ]);

  let deletedCount = 0;
  const meaningfulSets: Array<{ metrics: any }> = [];
  const meaningfulSessionExerciseIds = new Set<string>();
  for (const set of allSets) {
    const m = set.metrics as any;
    let isMeaningless = false;
    if (m.kind === "strength") {
      isMeaningless = (m.reps ?? 0) <= 0 && (m.weightLb ?? 0) <= 0;
    } else if (m.kind === "holds") {
      isMeaningless = (m.durationSeconds ?? 0) <= 0;
    } else if (m.kind === "cardio") {
      isMeaningless =
        (m.durationMinutes ?? 0) <= 0 &&
        (m.distanceMiles ?? 0) <= 0 &&
        (m.calories ?? 0) <= 0 &&
        (m.effort ?? 0) <= 0;
    } else if (m.kind === "activity") {
      isMeaningless = (m.durationMinutes ?? 0) <= 0 && (m.effort ?? 0) <= 0;
    }

    if (isMeaningless) {
      await ctx.db.delete(set._id);
      deletedCount++;
    } else {
      meaningfulSets.push(set);
      meaningfulSessionExerciseIds.add(String(set.sessionExerciseId));
    }
  }

  // Planned exercises that never got a logged set don't belong in history.
  await dropExercisesWithoutLoggedSets(ctx, sessionId);

  const now = Date.now();
  const durationMinutes = sessionDurationMinutes(session.startedAt, now, meaningfulSets);
  const actualTotalSets = allSets.length - deletedCount;
  await ctx.db.patch(sessionId, {
    status: "completed",
    endedAt: now,
    totalDurationMinutes: durationMinutes,
    totalSets: actualTotalSets,
    updatedAt: now,
  });
  await cacheCompletedSessionForRecommendations(
    ctx,
    userId,
    sessionId,
    session.startedAt,
    sessionExercises
      .filter((item) => meaningfulSessionExerciseIds.has(String(item._id)))
      .sort((a, b) => a.order - b.order)
      .map((item) => item.exerciseId),
  );
  await finishSessionInvites(ctx, sessionId);
  await evaluateBadgesForUser(ctx, userId);
  return await ctx.db.get(sessionId);
}

export const endSession = mutation({
  args: { sessionId: v.id("gymSessions") },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    return await completeSessionForUser(ctx, userId, args.sessionId);
  },
});

const FIVE_HOURS_MS = 5 * 60 * 60 * 1000;

/** Auto-end active sessions started over 5 hours ago; set endedAt to last exercise time. */
export const autoEndStaleSessions = internalMutation({
  args: {},
  handler: async (ctx) => {
    const now = Date.now();
    const cutoff = now - FIVE_HOURS_MS;
    const staleSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_status_started_at", (q) =>
        q.eq("status", "active").lt("startedAt", cutoff),
      )
      .collect();

    for (const session of staleSessions) {
      const sets = await ctx.db
        .query("exerciseSets")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();

      let deletedCount = 0;
      const validSets = [];
      for (const set of sets) {
        const m = set.metrics as any;
        let isMeaningless = false;
        if (m.kind === "strength") {
          isMeaningless = (m.reps ?? 0) <= 0 && (m.weightLb ?? 0) <= 0;
        } else if (m.kind === "holds") {
          isMeaningless = (m.durationSeconds ?? 0) <= 0;
        } else if (m.kind === "cardio") {
          isMeaningless =
            (m.durationMinutes ?? 0) <= 0 &&
            (m.distanceMiles ?? 0) <= 0 &&
            (m.calories ?? 0) <= 0 &&
            (m.effort ?? 0) <= 0;
        } else if (m.kind === "activity") {
          isMeaningless = (m.durationMinutes ?? 0) <= 0 && (m.effort ?? 0) <= 0;
        }
  
        if (isMeaningless) {
          await ctx.db.delete(set._id);
          deletedCount++;
        } else {
          validSets.push(set);
        }
      }

      const sessionExs = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();

      const setTimes = validSets.map((s) => s.updatedAt);
      const sessionExTimes = sessionExs.map((se) => se.updatedAt);
      const lastActivity =
        setTimes.length > 0
          ? Math.max(...setTimes)
          : sessionExTimes.length > 0
            ? Math.max(...sessionExTimes)
            : session.startedAt;
      const endedAt = Math.min(lastActivity, now);
      const durationMinutes = sessionDurationMinutes(session.startedAt, endedAt, validSets);
      await ctx.db.patch(session._id, {
        status: "completed",
        endedAt,
        totalDurationMinutes: durationMinutes,
        updatedAt: now,
      });
      await dropExercisesWithoutLoggedSets(ctx, session._id);
      await finishSessionInvites(ctx, session._id);
      const meaningfulSessionExerciseIds = new Set(
        validSets.map((set) => String(set.sessionExerciseId)),
      );
      await cacheCompletedSessionForRecommendations(
        ctx,
        session.userId,
        session._id,
        session.startedAt,
        sessionExs
          .filter((item) => meaningfulSessionExerciseIds.has(String(item._id)))
          .sort((a, b) => a.order - b.order)
          .map((item) => item.exerciseId),
      );
      await evaluateBadgesForUser(ctx, session.userId);
    }

    return { ended: staleSessions.length };
  },
});
