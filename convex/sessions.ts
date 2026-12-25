import { internal } from "./_generated/api";
import { mergeWorkoutSnapshot } from "./workoutSnapshotMerge";
import { applyLinkedExerciseReorder, deleteSessionInvites, finishSessionInvites, linkedCommitShouldSkipExercise, linkedPartner, mergeMetricFields, mergeNotes, mirrorInvitedExercise, propagateLinkedExerciseRemoval, sessionHasActiveLink } from "./sessionInvites";
import { getAuthUserId } from "@convex-dev/auth/server";
import { evaluateBadgesForUser } from "./badges";
import { v } from "convex/values";
import { paginationOptsValidator, paginationResultValidator } from "convex/server";
import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";

import { canViewProfileTraining, visibleTrainingUserIds } from "./profilePrivacy";
import { buildSessionListRows } from "./home";

const USER_IMAGE_FIELD_CANDIDATES = [
  "image",
  "picture",
  "avatarUrl",
  "imageUrl",
  "profileImageUrl",
] as const;

const EXERCISE_TYPE_DISPLAY: Record<string, string> = {
  machine: "Machine",
  dumbbell: "Dumbbell",
  barbell: "Barbell",
  smith: "Smith Machine",
  cable: "Cable",
  calisthenics: "Calisthenics",
  holds: "Holds",
  general: "General",
  cardio: "Cardio",
  activity: "Activity",
};

type CategoryExercise = {
  id: string;
  name: string;
  description: string | null;
  icon?: string | null;
  exercise_type: string;
  exercise_type_display: string;
  last_used: string | null;
  recent_session_count: number;
  never_done: boolean;
  primary_muscle: {
    muscle: {
      id: string;
      name: string;
      category: {
        id: string;
        name: string;
      } | null;
    };
    activation_level: number;
  } | null;
  activations: Array<{
    muscle: {
      id: string;
      name: string;
      category: {
        id: string;
        name: string;
      } | null;
    };
    activation_level: number;
  }>;
};

function sortExercisesByLastUsed(exercises: CategoryExercise[]) {
  exercises.sort((a, b) => {
    if (a.never_done !== b.never_done) {
      return Number(a.never_done) - Number(b.never_done);
    }

    const aLastUsed = a.last_used ? Date.parse(a.last_used) : 0;
    const bLastUsed = b.last_used ? Date.parse(b.last_used) : 0;
    if (aLastUsed !== bLastUsed) {
      return bLastUsed - aLastUsed;
    }

    return a.name.localeCompare(b.name);
  });
}

function resolveProfileImageFromUser(userRecord: Record<string, unknown>): string | null {
  const profileImageFromUser = USER_IMAGE_FIELD_CANDIDATES
    .map((key) => userRecord[key])
    .find((value): value is string => typeof value === "string" && value.trim().length > 0);

  return profileImageFromUser ?? null;
}

async function getHiddenUserIdsForUser(
  ctx: any,
  userId: Id<"users">,
): Promise<Set<string>> {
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
  return new Set([
    ...blockedByUser.map((block: any) => String(block.blockedUserId)),
    ...usersWhoBlockedUser.map((block: any) => String(block.userId)),
  ]);
}

function toCardioPerformanceLabel(
  durationMinutes?: number,
  distanceMiles?: number,
  calories?: number,
): string {
  const parts: string[] = [];
  if (typeof distanceMiles === "number" && Number.isFinite(distanceMiles) && distanceMiles > 0) {
    parts.push(`${Math.round(distanceMiles * 100) / 100} mi`);
  }
  if (typeof durationMinutes === "number" && Number.isFinite(durationMinutes) && durationMinutes > 0) {
    parts.push(`${Math.round(durationMinutes * 10) / 10} min`);
  }
  if (typeof calories === "number" && Number.isFinite(calories) && calories > 0) {
    parts.push(`${Math.round(calories)} cal`);
  }
  return parts.length > 0 ? parts.join(" • ") : "Cardio set";
}

function scoreSetPerformance(
  metrics:
    | { kind: "strength"; reps: number; weightLb?: number }
    | {
        kind: "cardio";
        durationMinutes?: number;
        distanceMiles?: number;
        calories?: number;
      }
    | {
        kind: "activity";
        durationMinutes?: number;
        effort?: number;
      }
    | { kind: "holds"; durationSeconds: number; quality?: number; weightLb?: number },
): {
  score: number;
  kind: "strength" | "cardio" | "holds" | "activity";
  label: string;
  weightLb?: number;
  reps?: number;
} | null {
  if (metrics.kind === "strength") {
    const reps = Number.isFinite(metrics.reps) ? Math.max(0, metrics.reps) : 0;
    const weightLb =
      typeof metrics.weightLb === "number" && Number.isFinite(metrics.weightLb)
        ? Math.max(0, metrics.weightLb)
        : 0;
    const score = weightLb > 0 && reps > 0 ? weightLb * reps : Math.max(weightLb, reps);
    if (score <= 0) return null;
    const roundedWeight = Math.round(weightLb * 10) / 10;
    return {
      score,
      kind: "strength",
      label: `${roundedWeight} lb x ${Math.round(reps)}`,
      weightLb,
      reps,
    };
  }

  if (metrics.kind === "holds") {
    const durationSeconds = Number.isFinite(metrics.durationSeconds)
      ? Math.max(0, metrics.durationSeconds)
      : 0;
    const quality =
      typeof metrics.quality === "number" && Number.isFinite(metrics.quality)
        ? Math.max(0, Math.min(100, metrics.quality))
        : 100;
    if (durationSeconds <= 0) return null;
    const score = durationSeconds * (quality / 100);
    const mins = Math.floor(durationSeconds / 60);
    const secs = Math.round(durationSeconds % 60);
    const timeLabel =
      mins > 0 ? `${mins}:${String(secs).padStart(2, "0")}` : `${secs}s`;
    const addedLb =
      typeof metrics.weightLb === "number" && Number.isFinite(metrics.weightLb)
        ? Math.max(0, metrics.weightLb)
        : 0;
    const addedLabel = addedLb > 0 ? ` +${Math.round(addedLb * 10) / 10} lb` : "";
    return {
      score,
      kind: "holds",
      label: `${timeLabel}${addedLabel} • ${quality}%`,
      ...(addedLb > 0 ? { weightLb: addedLb } : {}),
    };
  }

  if (metrics.kind === "activity") {
    const duration =
      typeof metrics.durationMinutes === "number" && Number.isFinite(metrics.durationMinutes)
        ? Math.max(0, metrics.durationMinutes)
        : 0;
    const effort =
      typeof metrics.effort === "number" && Number.isFinite(metrics.effort)
        ? Math.max(0, metrics.effort)
        : 0;
    const score = duration * 10 + effort;
    if (score <= 0) return null;
    const parts: string[] = [];
    if (duration > 0) parts.push(`${Math.round(duration * 10) / 10} min`);
    if (effort > 0) parts.push(`Effort: ${Math.round(effort)}%`);
    return {
      score,
      kind: "activity",
      label: parts.length > 0 ? parts.join(" • ") : "Activity set",
    };
  }

  const duration =
    typeof metrics.durationMinutes === "number" && Number.isFinite(metrics.durationMinutes)
      ? Math.max(0, metrics.durationMinutes)
      : 0;
  const distance =
    typeof metrics.distanceMiles === "number" && Number.isFinite(metrics.distanceMiles)
      ? Math.max(0, metrics.distanceMiles)
      : 0;
  const calories =
    typeof metrics.calories === "number" && Number.isFinite(metrics.calories)
      ? Math.max(0, metrics.calories)
      : 0;
  const score = distance * 1000 + duration * 10 + calories;
  if (score <= 0) return null;
  return {
    score,
    kind: "cardio",
    label: toCardioPerformanceLabel(duration, distance, calories),
  };
}

function compareSetPerformance(
  a: { kind: "strength" | "cardio" | "holds" | "activity"; score: number; weightLb?: number; reps?: number },
  b: { kind: "strength" | "cardio" | "holds" | "activity"; score: number; weightLb?: number; reps?: number },
): number {
  if (a.kind === "strength" && b.kind === "strength") {
    const aWeight = a.weightLb ?? 0;
    const bWeight = b.weightLb ?? 0;
    if (aWeight !== bWeight) return aWeight - bWeight;

    const aReps = a.reps ?? 0;
    const bReps = b.reps ?? 0;
    if (aReps !== bReps) return aReps - bReps;
  }

  return a.score - b.score;
}

export const listMineWithSets = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return [];
    }

    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_started_at", (q) => q.eq("userId", userId))
      .order("desc")
      .collect();

    return await Promise.all(
      sessions.map(async (session) => {
        const sessionExercises = await ctx.db
          .query("sessionExercises")
          .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
          .collect();

        const exercisesWithSets = await Promise.all(
          sessionExercises.map(async (sessionExercise) => {
            const exercise = await ctx.db.get(sessionExercise.exerciseId);
            const sets = await ctx.db
              .query("exerciseSets")
              .withIndex("by_session_exercise_order", (q) =>
                q.eq("sessionExerciseId", sessionExercise._id),
              )
              .collect();

            return {
              ...sessionExercise,
              exerciseName: exercise?.name ?? "Unknown exercise",
              icon: exercise?.icon ?? null,
              sets,
            };
          }),
        );

        return {
          ...session,
          imageUrl: session.imageStorageId
            ? await ctx.storage.getUrl(session.imageStorageId)
            : null,
          exercises: exercisesWithSets,
        };
      }),
    );
  },
});

function exerciseProgressSets(sets: Doc<"exerciseSets">[]) {
  return sets.map((s) => {
          const m = s.metrics;
          let reps = 0, weight = 0;
          if (m.kind === "strength") {
            reps = m.reps ?? 0;
            weight = m.weightLb ?? 0;
          } else if (m.kind === "holds") {
            reps = m.durationSeconds ?? 0;
            weight = m.quality ?? 0;
          } else if (m.kind === "activity") {
            reps = Math.round((m.durationMinutes ?? 0) * 60);
            weight = m.effort ?? 0;
          } else if (m.kind === "cardio") {
            reps = Math.round((m.durationMinutes ?? 0) * 60);
            weight = m.effort ?? 0;
          }

          return {
            id: s._id,
            reps,
            weight,
            metrics: m,
            comments: s.notes ?? null,
            start_time: s.startedAt != null ? new Date(s.startedAt).toISOString() : new Date(s.createdAt).toISOString(),
          };
        }).filter((s) => {
          if (s.metrics.kind === "strength") return s.reps > 0 || s.weight > 0;
          if (s.metrics.kind === "holds") return (s.metrics.durationSeconds ?? 0) > 0;
          if (s.metrics.kind === "cardio") return (s.metrics.durationMinutes ?? 0) > 0 || (s.metrics.distanceMiles ?? 0) > 0;
          if (s.metrics.kind === "activity") return (s.metrics.durationMinutes ?? 0) > 0;
          return true;
        });
}

async function exerciseProgressOwner(ctx: QueryCtx, args: { exerciseId: Id<"exercises">; linkedSessionId?: Id<"gymSessions">; linkedUserId?: Id<"users"> }) {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;

    const exercise = await ctx.db.get(args.exerciseId);
    if (!exercise || exercise.isArchived) return null;

    let historyUserId = userId;
    if (args.linkedUserId && !args.linkedSessionId) return null;
    if (args.linkedSessionId) {
      const ownSession = await ctx.db.get(args.linkedSessionId);
      if (!ownSession || ownSession.userId !== userId || ownSession.status !== "active") return null;
      // Any partner in the shared workout; without `linkedUserId`, the first one training.
      const partner = await linkedPartner(ctx, ownSession._id, userId, args.linkedUserId);
      if (!partner) return null;
      const friendId = partner.userId;
      const otherSession = await ctx.db.get(partner.sessionId);
      if (!otherSession || otherSession.status !== "active" || otherSession.userId !== friendId) return null;
      const [blockedByMe, blockedByFriend, followsForward, followsBack] = await Promise.all([
        ctx.db.query("userBlocks").withIndex("by_user_blocked", q => q.eq("userId", userId).eq("blockedUserId", friendId)).first(),
        ctx.db.query("userBlocks").withIndex("by_user_blocked", q => q.eq("userId", friendId).eq("blockedUserId", userId)).first(),
        ctx.db.query("userFriends").withIndex("by_user_friend", q => q.eq("userId", userId).eq("friendUserId", friendId)).first(),
        ctx.db.query("userFriends").withIndex("by_user_friend", q => q.eq("userId", friendId).eq("friendUserId", userId)).first(),
      ]);
      if (blockedByMe || blockedByFriend || !followsForward || !followsBack) return null;
      const linkedExercise = await ctx.db.query("sessionExercises").withIndex("by_session_exercise", q => q.eq("sessionId", otherSession._id).eq("exerciseId", args.exerciseId)).first();
      if (!linkedExercise) return null;
      historyUserId = friendId;
    }

    return { exercise, historyUserId };
}

/** Progress/previous records for one exercise (for ExerciseCard history). */
export const getExerciseProgress = query({
  args: {
    exerciseId: v.id("exercises"),
    historyOffset: v.optional(v.number()),
    historyLimit: v.optional(v.number()),
    includeHistory: v.optional(v.boolean()),
    linkedSessionId: v.optional(v.id("gymSessions")),
    linkedUserId: v.optional(v.id("users")),
  },
  handler: async (ctx, args) => {
    const owner = await exerciseProgressOwner(ctx, args);
    if (!owner) return null;
    const { exercise, historyUserId } = owner;

    // Start with this user's completed sessions. The old by_exercise scan read
    // every user's records before checking ownership, making popular exercises
    // progressively slower for everyone.
    const completedSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", historyUserId).eq("status", "completed"),
      )
      .order("desc")
      .collect();

    const repHistory: Array<{
      session_id: string;
      date: string;
      sets: Array<{
        id: string;
        reps: number;
        weight: number;
        comments: string | null;
        start_time: string;
      }>;
    }> = [];
    let totalSessions = 0;
    let totalSets = 0;
    let totalReps = 0;
    let totalVolume = 0;
    let highestWeight: {
      weight: number;
      reps: number;
      date: string;
      session_id: string;
      metrics?: any;
    } | null = null;
    let lastSession: { id: string; date: string; sets_done: number } | null = null;

    for (const session of completedSessions) {
      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session_exercise", (q) =>
          q.eq("sessionId", session._id).eq("exerciseId", args.exerciseId),
        )
        .collect();
      for (const se of sessionExercises) {
        const sets = await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise_order", (q) =>
            q.eq("sessionExerciseId", se._id),
          )
          .collect();

        const applicableSets = exerciseProgressSets(sets);

        if (applicableSets.length === 0) continue;

        totalSessions += 1;
        totalSets += applicableSets.length;
        for (const s of applicableSets) {
          if (s.metrics.kind === "strength") {
            totalReps += s.reps;
            totalVolume += s.reps * s.weight;
            if (
              highestWeight == null ||
              s.weight > highestWeight.weight ||
              (s.weight === highestWeight.weight && s.reps > highestWeight.reps)
            ) {
              highestWeight = {
                weight: s.weight,
                reps: s.reps,
                date: new Date(session.startedAt).toISOString(),
                session_id: session._id,
                metrics: s.metrics,
              };
            }
          } else {
            // For non-strength types, we use scoreSetPerformance to determine the best
            const scored = scoreSetPerformance(s.metrics);
            if (scored) {
              // Add a dummy highestWeight entry for non-strength types to display PR
              // We attach full metrics so UI can render it.
              // Since PR comparison isn't straightforward between session loops without storing score,
              // let's compute it.
              const currentScore = scored.score;
              const prevScore = highestWeight && highestWeight.metrics && highestWeight.metrics.kind !== "strength"
                ? scoreSetPerformance(highestWeight.metrics as any)?.score ?? 0
                : 0;

              if (highestWeight == null || currentScore > prevScore) {
                highestWeight = {
                  weight: s.weight,
                  reps: s.reps,
                  date: new Date(session.startedAt).toISOString(),
                  session_id: session._id,
                  metrics: s.metrics,
                };
              }
            }
          }
        }

        const dateStr = new Date(session.startedAt).toISOString();
        if (
          !lastSession ||
          new Date(session.startedAt).getTime() > new Date(lastSession.date).getTime()
        ) {
          lastSession = {
            id: session._id,
            date: dateStr,
            sets_done: applicableSets.length,
          };
        }

        if (args.includeHistory !== false) repHistory.push({
          session_id: session._id,
          date: dateStr,
          sets: applicableSets.map((s) => ({
            ...s,
            id: s.id,
          })),
        });
      }
    }

    // Sort rep_history newest first
    repHistory.sort(
      (a, b) => new Date(b.date).getTime() - new Date(a.date).getTime(),
    );

    const historyOffset = Math.max(0, Math.floor(args.historyOffset ?? 0));
    const historyLimit = args.historyLimit == null
      ? null
      : Math.max(1, Math.floor(args.historyLimit));
    const pagedRepHistory = historyLimit == null
      ? repHistory
      : repHistory.slice(historyOffset, historyOffset + historyLimit);

    const averageWeight =
      totalReps > 0 ? Math.round((totalVolume / totalReps) * 10) / 10 : 0;

    return {
      exercise: {
        id: args.exerciseId,
        name: exercise.name,
      },
      last_session: lastSession,
      highest_weight: highestWeight,
      stats: {
        total_sessions: totalSessions,
        total_sets: totalSets,
        total_reps: totalReps,
        average_weight: averageWeight,
      },
      rep_history: pagedRepHistory,
      has_more_history: historyLimit == null
        ? false
        : historyOffset + pagedRepHistory.length < repHistory.length,
    };
  },
});

/** Database pages of completed sessions; sparse pages are expected for uncommon exercises. */
export const getExerciseHistoryPage = query({
  args: {
    exerciseId: v.id("exercises"),
    linkedSessionId: v.optional(v.id("gymSessions")),
    linkedUserId: v.optional(v.id("users")),
    paginationOpts: paginationOptsValidator,
  },
  returns: paginationResultValidator(v.object({
    session_id: v.id("gymSessions"),
    date: v.string(),
    sets: v.array(v.object({
      id: v.id("exerciseSets"), reps: v.number(), weight: v.number(),
      metrics: v.any(), comments: v.union(v.string(), v.null()), start_time: v.string(),
    })),
  })),
  handler: async (ctx, args) => {
    const owner = await exerciseProgressOwner(ctx, args);
    if (!owner) return { page: [], isDone: true, continueCursor: "" };
    const result = await ctx.db.query("gymSessions")
      .withIndex("by_user_status_started_at", q =>
        q.eq("userId", owner.historyUserId).eq("status", "completed"))
      .order("desc")
      .paginate({ ...args.paginationOpts, numItems: Math.max(1, Math.min(args.paginationOpts.numItems, 30)),
        maximumRowsRead: 30, maximumBytesRead: 256 * 1024 });
    const rows = await Promise.all(result.page.map(async session => {
      const exercises = await ctx.db.query("sessionExercises")
        .withIndex("by_session_exercise", q => q.eq("sessionId", session._id).eq("exerciseId", args.exerciseId))
        .collect();
      const histories = await Promise.all(exercises.map(async exercise => {
        const sets = exerciseProgressSets(await ctx.db.query("exerciseSets")
          .withIndex("by_session_exercise_order", q => q.eq("sessionExerciseId", exercise._id)).collect());
        return sets.length ? [{ session_id: session._id, date: new Date(session.startedAt).toISOString(), sets }] : [];
      }));
      return histories.flat();
    }));
    return { ...result, page: rows.flat() };
  },
});

export const getExerciseOverview = query({
  args: {
    exerciseId: v.id("exercises"),
  },
  handler: async (ctx, args) => {
    const authUserId = await getAuthUserId(ctx);
    if (!authUserId) return null;
    const hiddenUserIds = await getHiddenUserIdsForUser(ctx, authUserId);

    const exercise = await ctx.db.get(args.exerciseId);
    if (!exercise || exercise.isArchived) {
      return null;
    }

    const [activations, muscles, categories, sessionExercises] = await Promise.all([
      ctx.db
        .query("exerciseMuscleActivations")
        .withIndex("by_exercise", (q) => q.eq("exerciseId", args.exerciseId))
        .collect(),
      ctx.db.query("muscleGroups").collect(),
      ctx.db.query("muscleGroupCategories").collect(),
      ctx.db
        .query("sessionExercises")
        .withIndex("by_exercise", (q) => q.eq("exerciseId", args.exerciseId))
        .collect(),
    ]);

    const musclesById = new Map(muscles.map((muscle) => [String(muscle._id), muscle]));
    const categoriesById = new Map(categories.map((category) => [String(category._id), category]));
    // Only displayed performers and attribution need profiles. Reading the
    // entire table makes every profile edit invalidate this exercise query.
    const profileByUserId = new Map<string, Promise<Doc<"profiles"> | null>>();
    const getProfile = (userId: Id<"users">) => {
      const key = String(userId);
      let profile = profileByUserId.get(key);
      if (!profile) {
        profile = ctx.db.query("profiles")
          .withIndex("by_user", (q) => q.eq("userId", userId))
          .first();
        profileByUserId.set(key, profile);
      }
      return profile;
    };

    const activationRows = activations
      .map((activation) => {
        const muscle = musclesById.get(String(activation.muscleGroupId));
        if (!muscle) return null;
        const category = muscle.categoryId
          ? categoriesById.get(String(muscle.categoryId))
          : null;
        return {
          muscleGroupId: activation.muscleGroupId,
          muscleName: muscle.name,
          categoryId: category?._id ?? null,
          categoryName: category?.name ?? null,
          activationPercent: Number(activation.activationPercent ?? 0),
        };
      })
      .filter((item): item is NonNullable<typeof item> => item !== null)
      .sort((a, b) => b.activationPercent - a.activationPercent);

    const primaryActivation = activationRows[0] ?? null;
    const topCategory = primaryActivation?.categoryId
      ? {
          id: primaryActivation.categoryId,
          name: primaryActivation.categoryName ?? "Uncategorized",
        }
      : null;

    const bestByUser = new Map<
      string,
      {
        userId: typeof authUserId;
        sessionId: typeof sessionExercises[number]["sessionId"];
        score: number;
        kind: "strength" | "cardio" | "holds" | "activity";
        label: string;
        weightLb?: number;
        reps?: number;
        performedAt: number;
      }
    >();
    const completedSessionKeysByUser = new Map<string, Set<string>>();
    const completedSetsByUser = new Map<string, number>();

    const myRecordsRaw: Array<{
      label: string;
      performedAt: number;
      sessionId: (typeof sessionExercises)[number]["sessionId"];
    }> = [];

    for (const sessionExercise of sessionExercises) {
      const session = await ctx.db.get(sessionExercise.sessionId);
      if (!session || session.status !== "completed") continue;
      if (hiddenUserIds.has(String(session.userId))) continue;
      if (session.userId !== authUserId && (await getProfile(session.userId))?.isPrivate) continue;

      const sets = await ctx.db
        .query("exerciseSets")
        .withIndex("by_session_exercise", (q) => q.eq("sessionExerciseId", sessionExercise._id))
        .collect();

      let bestInSession: {
        score: number;
        kind: "strength" | "cardio" | "holds" | "activity";
        label: string;
        weightLb?: number;
        reps?: number;
        performedAt: number;
      } | null = null;

      for (const set of sets) {
        const scored = scoreSetPerformance(set.metrics);
        if (!scored) continue;
        const userKey = String(session.userId);
        const sessionKeys =
          completedSessionKeysByUser.get(userKey) ?? new Set<string>();
        sessionKeys.add(String(session._id));
        completedSessionKeysByUser.set(userKey, sessionKeys);
        completedSetsByUser.set(
          userKey,
          (completedSetsByUser.get(userKey) ?? 0) + 1,
        );
        const previous = bestByUser.get(userKey);
        if (
          !previous ||
          compareSetPerformance(scored, previous) > 0 ||
          (compareSetPerformance(scored, previous) === 0 &&
            session.startedAt > previous.performedAt)
        ) {
          bestByUser.set(userKey, {
            userId: session.userId,
            sessionId: session._id,
            score: scored.score,
            kind: scored.kind,
            label: scored.label,
            weightLb: scored.weightLb,
            reps: scored.reps,
            performedAt: session.startedAt,
          });
        }
        if (session.userId === authUserId) {
          if (
            !bestInSession ||
            compareSetPerformance(scored, bestInSession) > 0 ||
            (compareSetPerformance(scored, bestInSession) === 0 &&
              session.startedAt > bestInSession.performedAt)
          ) {
            bestInSession = {
              score: scored.score,
              kind: scored.kind,
              label: scored.label,
              weightLb: scored.weightLb,
              reps: scored.reps,
              performedAt: session.startedAt,
            };
          }
        }
      }
      if (session.userId === authUserId && bestInSession) {
        myRecordsRaw.push({
          label: bestInSession.label,
          performedAt: bestInSession.performedAt,
          sessionId: session._id,
        });
      }
    }

    const myRecords = myRecordsRaw
      .sort((a, b) => b.performedAt - a.performedAt)
      .slice(0, 20);

    const topPerformers = await Promise.all(
      Array.from(bestByUser.values())
        .sort((a, b) => {
          const performanceComparison = compareSetPerformance(b, a);
          if (performanceComparison !== 0) return performanceComparison;
          return b.performedAt - a.performedAt;
        })
        .slice(0, 10)
        .map(async (entry, index) => {
          const user = await ctx.db.get(entry.userId);
          const profile = await getProfile(entry.userId);
          const profileStorageImage = profile?.imageStorageId
            ? await ctx.storage.getUrl(profile.imageStorageId)
            : null;
          const userRecord = (user ?? {}) as Record<string, unknown>;

          return {
            rank: index + 1,
            userId: entry.userId,
            sessionId: entry.sessionId,
            userName: user?.name ?? user?.email ?? "Member",
            userImageUrl:
              profileStorageImage ?? resolveProfileImageFromUser(userRecord),
            kind: entry.kind,
            score: Math.round(entry.score * 10) / 10,
            label: entry.label,
            weightLb: entry.weightLb,
            reps: entry.reps,
            performedAt: entry.performedAt,
            sessionsCount:
              completedSessionKeysByUser.get(String(entry.userId))?.size ?? 0,
            setsCount: completedSetsByUser.get(String(entry.userId)) ?? 0,
            isSelf: entry.userId === authUserId,
          };
        }),
    );

    let authorName = null;
    let authorImageUrl = null;
    if (
      exercise.createdById &&
      !hiddenUserIds.has(String(exercise.createdById))
    ) {
      const user = await ctx.db.get(exercise.createdById);
      if (user) {
        authorName = user.name ?? user.email ?? "Member";
        const profile = await getProfile(exercise.createdById);
        const profileStorageImage = profile?.imageStorageId
          ? await ctx.storage.getUrl(profile.imageStorageId)
          : null;
        const userRecord = (user ?? {}) as Record<string, unknown>;
        authorImageUrl = profileStorageImage ?? resolveProfileImageFromUser(userRecord);
      }
    }

    let updaterName = null;
    let updaterImageUrl = null;
    if (
      exercise.updatedById &&
      !hiddenUserIds.has(String(exercise.updatedById))
    ) {
      const user = await ctx.db.get(exercise.updatedById);
      if (user) {
        updaterName = user.name ?? user.email ?? "Member";
        const profile = await getProfile(exercise.updatedById);
        const profileStorageImage = profile?.imageStorageId
          ? await ctx.storage.getUrl(profile.imageStorageId)
          : null;
        const userRecord = (user ?? {}) as Record<string, unknown>;
        updaterImageUrl = profileStorageImage ?? resolveProfileImageFromUser(userRecord);
      }
    }

    return {
      exercise: {
        id: exercise._id,
        name: exercise.name,
        description: exercise.description ?? null,
        icon: exercise.icon ?? null,
        exerciseType: exercise.exerciseType,
        exerciseTypeDisplay:
          EXERCISE_TYPE_DISPLAY[exercise.exerciseType] ?? "General",
        authorId: exercise.createdById ?? null,
        authorName,
        authorImageUrl,
        updaterId: exercise.updatedById ?? null,
        updaterName,
        updaterImageUrl,
      },
      topCategory,
      activations: activationRows,
      myRecords,
      totalPerformers: bestByUser.size,
      topPerformers,
    };
  },
});

export const getMineByIdWithSets = query({
  args: {
    sessionId: v.id("gymSessions"),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return null;
    }

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      return null;
    }

    const sessionExercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
      .collect();

    // Batch: fetch all sets for the session in one query instead of N per-exercise queries.
    const allSets = await ctx.db
      .query("exerciseSets")
      .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
      .collect();
    const setsByExercise = new Map<string, typeof allSets>();
    for (const set of allSets) {
      const key = String(set.sessionExerciseId);
      const arr = setsByExercise.get(key);
      if (arr) arr.push(set);
      else setsByExercise.set(key, [set]);
    }

    const exercisesWithSets = await Promise.all(
      sessionExercises.map(async (sessionExercise) => {
        const exercise = await ctx.db.get(sessionExercise.exerciseId);
        const sets = (setsByExercise.get(String(sessionExercise._id)) ?? [])
          .sort((a, b) => a.order - b.order);

        return {
          ...sessionExercise,
          exerciseName: exercise?.name ?? "Unknown exercise",
          exerciseType: exercise?.exerciseType,
          icon: exercise?.icon ?? null,
          sets,
        };
      }),
    );

    const imageUrl = session.imageStorageId
      ? await ctx.storage.getUrl(session.imageStorageId)
      : null;

    return {
      ...session,
      imageUrl,
      exercises: exercisesWithSets,
    };
  },
});

export const getByIdWithSets = query({
  args: {
    sessionId: v.id("gymSessions"),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return null;
    }

    const session = await ctx.db.get(args.sessionId);
    if (!session) {
      return null;
    }

    const isOwner = session.userId === userId;
    if (!isOwner) {
      if (session.status !== "completed") return null;
      if (!(await canViewProfileTraining(ctx, userId, session.userId))) return null;
      const hiddenUserIds = await getHiddenUserIdsForUser(ctx, userId);
      if (hiddenUserIds.has(String(session.userId))) return null;
    }

    const sessionExercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
      .collect();

    // Batch: fetch all sets for the session in one query instead of N per-exercise queries.
    const allSets = await ctx.db
      .query("exerciseSets")
      .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
      .collect();
    const setsByExercise = new Map<string, typeof allSets>();
    for (const set of allSets) {
      const key = String(set.sessionExerciseId);
      const arr = setsByExercise.get(key);
      if (arr) arr.push(set);
      else setsByExercise.set(key, [set]);
    }

    const exercisesWithSets = await Promise.all(
      sessionExercises.map(async (sessionExercise) => {
        const exercise = await ctx.db.get(sessionExercise.exerciseId);
        const sets = (setsByExercise.get(String(sessionExercise._id)) ?? [])
          .sort((a, b) => a.order - b.order);

        return {
          ...sessionExercise,
          exerciseName: exercise?.name ?? "Unknown exercise",
          exerciseType: exercise?.exerciseType,
          icon: exercise?.icon ?? null,
          sets,
        };
      }),
    );

    const imageUrl = session.imageStorageId
      ? await ctx.storage.getUrl(session.imageStorageId)
      : null;

    return {
      ...session,
      imageUrl,
      isOwner,
      // Finished workouts older than the finish-time cleanup may still carry
      // planned exercises with no sets. Hide them without deleting anything.
      exercises: session.status === "completed"
        ? exercisesWithSets.filter((exercise) => exercise.sets.some((set) => setHasLoggedWork(set.metrics)))
        : exercisesWithSets,
    };
  },
});

export const searchExercises = query({
  args: {
    search: v.optional(v.string()),
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return [];
    }

    const search = args.search?.trim().toLowerCase() ?? "";
    const limit = Math.max(10, Math.min(args.limit ?? 80, 200));
    const exercises = await ctx.db.query("exercises").collect();

    const filtered = exercises
      .filter((exercise) => !exercise.isArchived)
      .filter((exercise) =>
        search.length === 0
          ? true
          : exercise.name.toLowerCase().includes(search),
      )
      .sort((a, b) => a.name.localeCompare(b.name))
      .slice(0, limit);

    return filtered.map((exercise) => ({
      id: exercise._id,
      name: exercise.name,
      exerciseType: exercise.exerciseType,
    }));
  },
});

/**
 * Ranks exercises by usage in completed workouts. The ranking favors the
 * number of distinct people who performed an exercise, then the number of
 * completed sessions that included it.
 */
export const getPopularExercises = query({
  args: {
    limit: v.optional(v.number()),
    days: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const limit = Math.max(1, Math.min(args.limit ?? 10, 50));
    const days = args.days === undefined
      ? undefined
      : Math.max(1, Math.min(args.days, 3650));
    const startedAfter = days === undefined
      ? undefined
      : Date.now() - days * 24 * 60 * 60 * 1000;

    const completedSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_status_started_at", (q) => {
        const completed = q.eq("status", "completed");
        return startedAfter === undefined
          ? completed
          : completed.gte("startedAt", startedAfter);
      })
      .collect();

    const popularityByExercise = new Map<
      string,
      {
        exerciseId: Id<"exercises">;
        sessionCount: number;
        userIds: Set<string>;
      }
    >();

    for (const session of completedSessions) {
      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();

      for (const sessionExercise of sessionExercises) {
        const key = String(sessionExercise.exerciseId);
        const popularity = popularityByExercise.get(key) ?? {
          exerciseId: sessionExercise.exerciseId,
          sessionCount: 0,
          userIds: new Set<string>(),
        };

        popularity.sessionCount += 1;
        popularity.userIds.add(String(session.userId));
        popularityByExercise.set(key, popularity);
      }
    }

    const rankedExercises = Array.from(popularityByExercise.values())
      .sort((first, second) => {
        const userDifference = second.userIds.size - first.userIds.size;
        if (userDifference !== 0) return userDifference;

        return second.sessionCount - first.sessionCount;
      })
      .slice(0, limit);

    return (
      await Promise.all(
        rankedExercises.map(async (popularity) => {
          const exercise = await ctx.db.get(popularity.exerciseId);
          if (!exercise || exercise.isArchived) return null;

          return {
            id: exercise._id,
            name: exercise.name,
            exerciseType: exercise.exerciseType,
            uniqueUsers: popularity.userIds.size,
            sessionCount: popularity.sessionCount,
          };
        }),
      )
    ).filter((exercise): exercise is NonNullable<typeof exercise> => exercise !== null);
  },
});

export const getExercisesByCategory = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return [];
    }

    const [categories, allExercises, allMuscles, allActivations, userSessions] =
      await Promise.all([
        ctx.db.query("muscleGroupCategories").withIndex("by_order").collect(),
        ctx.db.query("exercises").collect(),
        ctx.db.query("muscleGroups").collect(),
        ctx.db.query("exerciseMuscleActivations").collect(),
        ctx.db
          .query("gymSessions")
          .withIndex("by_user_started_at", (q) => q.eq("userId", userId))
          .collect(),
      ]);

    const exercises = allExercises
      .filter((exercise) => !exercise.isArchived)
      .sort((a, b) => a.name.localeCompare(b.name));

    const exercisesById = new Map(exercises.map((exercise) => [String(exercise._id), exercise]));
    const categoryById = new Map(categories.map((category) => [String(category._id), category]));
    const muscleById = new Map(allMuscles.map((muscle) => [String(muscle._id), muscle]));

    const activationRowsByExercise = new Map<
      string,
      Array<(typeof allActivations)[number]>
    >();

    for (const activation of allActivations) {
      if ((activation.activationPercent ?? 0) <= 0) continue;
      if (!exercisesById.has(String(activation.exerciseId))) continue;
      const key = String(activation.exerciseId);
      const current = activationRowsByExercise.get(key) ?? [];
      current.push(activation);
      activationRowsByExercise.set(key, current);
    }

    for (const rows of activationRowsByExercise.values()) {
      rows.sort(
        (a, b) => (b.activationPercent ?? 0) - (a.activationPercent ?? 0),
      );
    }

    const lastUsedByExercise = new Map<string, number>();
    const recentCountByExercise = new Map<string, number>();
    const recentCutoff = Date.now() - 90 * 24 * 60 * 60 * 1000;
    for (const session of userSessions) {
      const [sessionExercises, sessionSets] = await Promise.all([
        ctx.db
          .query("sessionExercises")
          .withIndex("by_session", (q) => q.eq("sessionId", session._id))
          .collect(),
        ctx.db
          .query("exerciseSets")
          .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
          .collect(),
      ]);

      if (sessionExercises.length === 0 || sessionSets.length === 0) continue;

      const latestBySessionExercise = new Map<string, number>();
      for (const set of sessionSets) {
        const key = String(set.sessionExerciseId);
        const timestamp =
          set.startedAt ?? set.endedAt ?? set.updatedAt ?? set.createdAt;
        if (timestamp > (latestBySessionExercise.get(key) ?? 0)) {
          latestBySessionExercise.set(key, timestamp);
        }
      }

      const countedExercises = new Set<string>();
      for (const sessionExercise of sessionExercises) {
        const timestamp = latestBySessionExercise.get(String(sessionExercise._id));
        if (!timestamp) continue;
        const exerciseKey = String(sessionExercise.exerciseId);
        if (session.status === "completed" && session.startedAt >= recentCutoff && !countedExercises.has(exerciseKey)) {
          recentCountByExercise.set(exerciseKey, (recentCountByExercise.get(exerciseKey) ?? 0) + 1);
          countedExercises.add(exerciseKey);
        }
        if (timestamp > (lastUsedByExercise.get(exerciseKey) ?? 0)) {
          lastUsedByExercise.set(exerciseKey, timestamp);
        }
      }
    }

    const categorized = new Map<string, CategoryExercise[]>();
    const uncategorized: CategoryExercise[] = [];

    for (const exercise of exercises) {
      const exerciseKey = String(exercise._id);
      const activationRows = activationRowsByExercise.get(exerciseKey) ?? [];

      const activations: CategoryExercise["activations"] = activationRows
        .map((activation) => {
          const muscle = muscleById.get(String(activation.muscleGroupId));
          if (!muscle) return null;

          const category = muscle.categoryId
            ? categoryById.get(String(muscle.categoryId))
            : null;

          return {
            muscle: {
              id: muscle._id,
              name: muscle.name,
              category: category
                ? { id: category._id, name: category.name }
                : null,
            },
            activation_level: Number(activation.activationPercent ?? 0),
          };
        })
        .filter((entry): entry is NonNullable<typeof entry> => entry !== null);

      const primary_muscle = activations[0] ?? null;
      const categoryId = primary_muscle?.muscle.category?.id ?? null;
      const lastUsedTimestamp = lastUsedByExercise.get(exerciseKey) ?? null;

      const exercisePayload: CategoryExercise = {
        id: exercise._id,
        name: exercise.name,
        description: exercise.description ?? null,
        icon: exercise.icon ?? null,
        exercise_type: exercise.exerciseType,
        exercise_type_display:
          EXERCISE_TYPE_DISPLAY[exercise.exerciseType] ?? "General",
        last_used: lastUsedTimestamp ? new Date(lastUsedTimestamp).toISOString() : null,
        recent_session_count: recentCountByExercise.get(exerciseKey) ?? 0,
        never_done: !lastUsedTimestamp,
        primary_muscle,
        activations,
      };

      if (categoryId) {
        const key = String(categoryId);
        const list = categorized.get(key) ?? [];
        list.push(exercisePayload);
        categorized.set(key, list);
      } else {
        uncategorized.push(exercisePayload);
      }
    }

    const result: Array<{
      id: string | null;
      name: string;
      description: string;
      order: number;
      exercises: CategoryExercise[];
    }> = categories.map((category) => {
      const list = categorized.get(String(category._id)) ?? [];
      sortExercisesByLastUsed(list);
      return {
        id: category._id,
        name: category.name,
        description: category.description ?? "",
        order: category.order,
        exercises: list,
      };
    });

    if (uncategorized.length > 0) {
      sortExercisesByLastUsed(uncategorized);
      result.push({
        id: null,
        name: "Uncategorized",
        description: "Exercises without muscle activation data",
        order: 999,
        exercises: uncategorized,
      });
    }

    return result;
  },
});

export const recentExercisesFromOthers = query({
  args: {
    hours: v.optional(v.number()),
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return [];
    }

    const hours = Math.max(1, Math.min(args.hours ?? 12, 48));
    const limit = Math.max(1, Math.min(args.limit ?? 12, 40));
    const startedAfter = Date.now() - hours * 60 * 60 * 1000;
    const hiddenUserIds = await getHiddenUserIdsForUser(ctx, userId);

    const activeSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_status_started_at", (q) => q.eq("status", "active"))
      .order("desc")
      .take(250);

    const visibleUserIds = await visibleTrainingUserIds(ctx, userId, activeSessions.filter((session) => session.startedAt >= startedAfter).map((session) => session.userId));
    const exerciseCache = new Map<string, any>();
    const userSummaryCache = new Map<
      string,
      {
        name: string;
        email: string | null;
        imageUrl: string | null;
      }
    >();
    const resolveUserSummary = async (targetUserId: Id<"users">) => {
      const targetUserKey = String(targetUserId);
      const cached = userSummaryCache.get(targetUserKey);
      if (cached) {
        return cached;
      }

      const user = await ctx.db.get(targetUserId);
      const profile = await ctx.db
        .query("profiles")
        .withIndex("by_user", (q) => q.eq("userId", targetUserId))
        .first();
      const storageImageUrl = profile?.imageStorageId
        ? await ctx.storage.getUrl(profile.imageStorageId)
        : null;
      const summary = {
        name: user?.name ?? user?.email ?? "Member",
        email: user?.email ?? null,
        imageUrl: storageImageUrl ?? resolveProfileImageFromUser((user ?? {}) as Record<string, unknown>),
      };
      userSummaryCache.set(targetUserKey, summary);
      return summary;
    };
    const recentByExercise = new Map<
      string,
      {
        id: string;
        name: string;
        exerciseType: string;
        exerciseTypeDisplay: string;
        lastStartedAt: number;
        activeUserIds: Set<string>;
        activeUsersInOrder: Id<"users">[];
        representativeUserId: Id<"users">;
      }
    >();

    for (const session of activeSessions) {
      if (session.startedAt < startedAfter) {
        break;
      }

      if (session.userId === userId) {
        continue;
      }
      if (hiddenUserIds.has(String(session.userId)) || !visibleUserIds.has(String(session.userId))) {
        continue;
      }

      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();

      for (const sessionExercise of sessionExercises) {
        const exerciseKey = String(sessionExercise.exerciseId);
        if (!exerciseCache.has(exerciseKey)) {
          exerciseCache.set(exerciseKey, await ctx.db.get(sessionExercise.exerciseId));
        }

        const exercise = exerciseCache.get(exerciseKey);
        if (!exercise || exercise.isArchived) {
          continue;
        }

        const existing = recentByExercise.get(exerciseKey);
        if (!existing) {
          recentByExercise.set(exerciseKey, {
            id: exercise._id,
            name: exercise.name,
            exerciseType: exercise.exerciseType,
            exerciseTypeDisplay:
              EXERCISE_TYPE_DISPLAY[exercise.exerciseType] ?? "General",
            lastStartedAt: session.startedAt,
            activeUserIds: new Set([String(session.userId)]),
            activeUsersInOrder: [session.userId],
            representativeUserId: session.userId,
          });
          continue;
        }

        if (session.startedAt > existing.lastStartedAt) {
          existing.lastStartedAt = session.startedAt;
          existing.representativeUserId = session.userId;
        }
        if (!existing.activeUserIds.has(String(session.userId))) {
          existing.activeUserIds.add(String(session.userId));
          existing.activeUsersInOrder.push(session.userId);
        }
      }
    }

    const sortedExercises = Array.from(recentByExercise.values())
      .sort((a, b) => {
        if (b.lastStartedAt !== a.lastStartedAt) {
          return b.lastStartedAt - a.lastStartedAt;
        }
        if (b.activeUserIds.size !== a.activeUserIds.size) {
          return b.activeUserIds.size - a.activeUserIds.size;
        }
        return a.name.localeCompare(b.name);
      })
      .slice(0, limit);

    return await Promise.all(
      sortedExercises.map(async (exercise) => {
        const representativeUser = await resolveUserSummary(exercise.representativeUserId);
        const activeUsers = await Promise.all(
          exercise.activeUsersInOrder.slice(0, 4).map(async (activeUserId) => {
            const summary = await resolveUserSummary(activeUserId);
            return {
              userId: activeUserId,
              name: summary.name,
              email: summary.email,
              imageUrl: summary.imageUrl,
            };
          }),
        );
        return {
          id: exercise.id,
          name: exercise.name,
          exerciseType: exercise.exerciseType,
          exerciseTypeDisplay: exercise.exerciseTypeDisplay,
          lastStartedAt: exercise.lastStartedAt,
          activeUserCount: exercise.activeUserIds.size,
          activeUsers,
          representativeUserName: representativeUser.name,
          representativeUserEmail: representativeUser.email,
          representativeUserImageUrl: representativeUser.imageUrl,
        };
      }),
    );
  },
});

export async function addExerciseToSessionForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionId: Id<"gymSessions">,
  exerciseId: Id<"exercises">,
): Promise<{ sessionExerciseId: Id<"sessionExercises">; inserted: boolean }> {
  const session = await ctx.db.get(sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  assertSessionCanEditEntries(session);

  const existing = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_exercise", (q) =>
      q.eq("sessionId", sessionId).eq("exerciseId", exerciseId),
    )
    .first();
  if (existing) {
    // A retry can still be the call that reaches the partner. Do not recreate
    // an exercise that participant already removed.
    await mirrorInvitedExercise(ctx, session, exerciseId, "backfill");
    return { sessionExerciseId: existing._id, inserted: false };
  }

  const exercise = await ctx.db.get(exerciseId);
  if (!exercise || exercise.isArchived) {
    throw new Error("Exercise not found");
  }

  const latestSessionExercise = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_order", (q) => q.eq("sessionId", sessionId))
    .order("desc")
    .first();

  const now = Date.now();
  const sessionExerciseId = await ctx.db.insert("sessionExercises", {
    sessionId,
    exerciseId,
    order: (latestSessionExercise?.order ?? 0) + 1,
    createdAt: now,
    updatedAt: now,
  });

  const initialMetrics =
    exercise.exerciseType === "cardio"
      ? { kind: "cardio" as const, durationMinutes: 0, distanceMiles: 0 }
      : exercise.exerciseType === "activity"
        ? { kind: "activity" as const, durationMinutes: 0, effort: 0 }
        : exercise.exerciseType === "holds"
          ? { kind: "holds" as const, durationSeconds: 0, quality: 100 }
          : { kind: "strength" as const, reps: 0, weightLb: 0 };

  await ctx.db.insert("exerciseSets", {
    sessionId,
    sessionExerciseId,
    order: 1,
    metrics: initialMetrics,
    createdAt: now,
    updatedAt: now,
  });

  await ctx.db.patch(sessionId, {
    updatedAt: now,
    totalSets: (session.totalSets ?? 0) + 1,
  });

  await mirrorInvitedExercise(ctx, session, exerciseId);
  return { sessionExerciseId, inserted: true };
}

export const addExerciseToSession = mutation({
  args: {
    sessionId: v.id("gymSessions"),
    exerciseId: v.id("exercises"),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }
    return addExerciseToSessionForUser(ctx, userId, args.sessionId, args.exerciseId);
  },
});

/** Import one completed workout from a user's structured training history. */
export const importHistoryWorkout = mutation({
  args: {
    title: v.optional(v.string()),
    notes: v.optional(v.string()),
    startedAt: v.number(),
    durationMinutes: v.optional(v.number()),
    exercises: v.array(v.object({
      exerciseId: v.id("exercises"),
      sets: v.array(v.object({ reps: v.number(), weightLb: v.number(), notes: v.optional(v.string()) })),
    })),
  },
  returns: v.object({ sessionId: v.id("gymSessions"), totalSets: v.number(), totalVolumeLb: v.number() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    if (!Number.isFinite(args.startedAt) || args.startedAt > Date.now()) throw new Error("Choose a valid workout date.");
    if (args.exercises.length === 0 || args.exercises.length > 50) throw new Error("A workout must contain 1–50 exercises.");
    const now = Date.now();
    const startedAt = args.startedAt;
    const duration = Math.max(1, Math.min(Math.round(args.durationMinutes ?? 45), 600));
    const endedAt = Math.max(startedAt + 60_000, startedAt + duration * 60_000);
    let totalSets = 0;
    let totalVolumeLb = 0;
    const validated: Array<{ exercise: Doc<"exercises">; sets: typeof args.exercises[number]["sets"] }> = [];
    for (const item of args.exercises) {
      const exercise = await ctx.db.get(item.exerciseId);
      if (!exercise || exercise.isArchived) throw new Error("An exercise in this import is no longer available.");
      if (item.sets.length === 0 || item.sets.length > 50) throw new Error(`Add 1–50 sets for ${exercise.name}.`);
      validated.push({ exercise, sets: item.sets });
      totalSets += item.sets.length;
      if (!["cardio", "activity", "holds"].includes(exercise.exerciseType)) {
        totalVolumeLb += item.sets.reduce((sum, set) => sum + Math.max(0, set.reps) * Math.max(0, set.weightLb), 0);
      }
    }
    const sessionId = await ctx.db.insert("gymSessions", {
      userId, status: "completed", startedAt, endedAt,
      title: args.title?.trim().slice(0, 120) || "Imported workout",
      notes: args.notes?.trim().slice(0, 2000), totalSets,
      totalVolumeLb: Math.round(totalVolumeLb * 10) / 10, totalDurationMinutes: duration,
      createdAt: now, updatedAt: now,
    });
    for (const [index, item] of validated.entries()) {
      const sessionExerciseId = await ctx.db.insert("sessionExercises", {
        sessionId, exerciseId: item.exercise._id, order: index + 1, completedAt: endedAt, createdAt: now, updatedAt: now,
      });
      for (const [setIndex, set] of item.sets.entries()) {
        await ctx.db.insert("exerciseSets", {
          sessionId, sessionExerciseId, order: setIndex + 1, startedAt, endedAt,
          metrics: { kind: "strength", reps: Math.max(0, Math.round(set.reps)), weightLb: Math.max(0, set.weightLb) },
          notes: set.notes?.trim() || undefined, createdAt: now, updatedAt: now,
        });
      }
    }
    await evaluateBadgesForUser(ctx, userId);
    return { sessionId, totalSets, totalVolumeLb: Math.round(totalVolumeLb * 10) / 10 };
  },
});

export async function insertEmptySetForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionExerciseId: Id<"sessionExercises">,
  clientSetId?: string,
): Promise<{ setId: Id<"exerciseSets">; order: number }> {
  const sessionExercise = await ctx.db.get(sessionExerciseId);
  if (!sessionExercise) throw new Error("Session exercise not found");

  const session = await ctx.db.get(sessionExercise.sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  assertSessionCanEditEntries(session);

  const exercise = await ctx.db.get(sessionExercise.exerciseId);
  if (!exercise) throw new Error("Exercise not found");

  // Transactional identity lookup makes retries return the original row.
  if (clientSetId !== undefined) {
    const existing = await ctx.db.query("exerciseSets")
      .withIndex("by_session_exercise_client_set", (q) =>
        q.eq("sessionExerciseId", sessionExerciseId).eq("clientSetId", clientSetId))
      .first();
    if (existing) return { setId: existing._id, order: existing.order };
  }
  const lastSet = await ctx.db.query("exerciseSets")
    .withIndex("by_session_exercise_order", (q) => q.eq("sessionExerciseId", sessionExerciseId))
    .order("desc").first();
  const order = (lastSet?.order ?? 0) + 1;

  const now = Date.now();
  const setId = await ctx.db.insert("exerciseSets", {
    sessionId: session._id,
    sessionExerciseId,
    order,
    clientSetId,
    metrics: createEmptyMetrics(commitMetricsKind(exercise.exerciseType)),
    createdAt: now,
    updatedAt: now,
  });

  await ctx.db.patch(session._id, {
    updatedAt: now,
    totalSets: (session.totalSets ?? 0) + 1,
  });

  return { setId, order };
}

export const insertEmptySet = mutation({
  args: {
    sessionExerciseId: v.id("sessionExercises"),
    clientSetId: v.optional(v.string()),
  },
  returns: v.object({ setId: v.id("exerciseSets"), order: v.number() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    return await insertEmptySetForUser(ctx, userId, args.sessionExerciseId, args.clientSetId);
  },
});

const setMetricsArg = v.union(
  v.object({
    kind: v.literal("strength"),
    reps: v.number(),
    weightLb: v.optional(v.number()),
  }),
  v.object({
    kind: v.literal("cardio"),
    durationMinutes: v.optional(v.number()),
    distanceMiles: v.optional(v.number()),
    calories: v.optional(v.number()),
    effort: v.optional(v.number()),
  }),
  v.object({
    kind: v.literal("activity"),
    durationMinutes: v.optional(v.number()),
    effort: v.optional(v.number()),
  }),
  v.object({
    kind: v.literal("holds"),
    durationSeconds: v.number(),
    quality: v.optional(v.number()),
    weightLb: v.optional(v.number()),
  }),
);

function hasPositiveNumber(value: number | undefined) {
  return typeof value === "number" && Number.isFinite(value) && value > 0;
}

/** Completed history can be edited in place; cancelled sessions stay locked. */
function assertSessionCanEditEntries(session: {
  status: string;
}) {
  if (session.status !== "active" && session.status !== "completed") {
    throw new Error("Only active or completed sessions can be edited");
  }
}

function hasMeaningfulMetrics(
  metrics:
    | { kind: "strength"; reps: number; weightLb?: number }
    | {
        kind: "cardio";
        durationMinutes?: number;
        distanceMiles?: number;
        calories?: number;
        effort?: number;
      }
    | {
        kind: "activity";
        durationMinutes?: number;
        effort?: number;
      }
    | { kind: "holds"; durationSeconds: number; quality?: number; weightLb?: number },
) {
  if (metrics.kind === "strength") {
    return hasPositiveNumber(metrics.reps) || hasPositiveNumber(metrics.weightLb);
  }
  if (metrics.kind === "holds") {
    return hasPositiveNumber(metrics.durationSeconds);
  }
  if (metrics.kind === "activity") {
    return (
      hasPositiveNumber(metrics.durationMinutes) ||
      hasPositiveNumber(metrics.effort)
    );
  }
  return (
    hasPositiveNumber(metrics.durationMinutes) ||
    hasPositiveNumber(metrics.distanceMiles) ||
    hasPositiveNumber(metrics.calories) ||
    hasPositiveNumber(metrics.effort)
  );
}

/**
 * A finished workout keeps only exercises with logged work. Planned or opened
 * exercises that never got a real set are dropped along with any blank sets
 * under them. Each participant of a shared workout has their own session, so
 * this only ever looks at the finishing session; sets a partner logged into
 * one of its rows count as logged work and keep the row.
 */
export async function dropExercisesWithoutLoggedSets(
  ctx: MutationCtx,
  sessionId: Id<"gymSessions">,
): Promise<{ droppedExerciseIds: Id<"exercises">[] }> {
  const [rows, sets] = await Promise.all([
    ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).collect(),
    ctx.db.query("exerciseSets").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).collect(),
  ]);
  const worked = new Set<string>();
  for (const set of sets) {
    if (setHasLoggedWork(set.metrics)) worked.add(String(set.sessionExerciseId));
  }
  const empty = new Set(rows.filter((row) => !worked.has(String(row._id))).map((row) => String(row._id)));
  for (const row of rows) {
    if (!empty.has(String(row._id)) && row.setSuggestions !== undefined) {
      await ctx.db.patch(row._id, { setSuggestions: undefined });
    }
  }
  if (empty.size === 0) return { droppedExerciseIds: [] };
  for (const set of sets) {
    if (empty.has(String(set.sessionExerciseId))) await ctx.db.delete(set._id);
  }
  const droppedExerciseIds: Id<"exercises">[] = [];
  for (const row of rows) {
    if (!empty.has(String(row._id))) continue;
    await ctx.db.delete(row._id);
    droppedExerciseIds.push(row.exerciseId);
  }
  return { droppedExerciseIds };
}

export function setHasLoggedWork(metrics: {
  kind?: string;
  reps?: number;
  weightLb?: number;
  durationMinutes?: number;
  durationSeconds?: number;
  distanceMiles?: number;
  calories?: number;
  effort?: number;
}): boolean {
  if (metrics.kind === "strength") {
    return hasMeaningfulMetrics({
      kind: "strength",
      reps: metrics.reps ?? 0,
      weightLb: metrics.weightLb,
    });
  }
  if (metrics.kind === "cardio") {
    return hasMeaningfulMetrics({
      kind: "cardio",
      durationMinutes: metrics.durationMinutes,
      distanceMiles: metrics.distanceMiles,
      calories: metrics.calories,
      effort: metrics.effort,
    });
  }
  if (metrics.kind === "activity") {
    return hasMeaningfulMetrics({
      kind: "activity",
      durationMinutes: metrics.durationMinutes,
      effort: metrics.effort,
    });
  }
  if (metrics.kind === "holds") {
    return hasMeaningfulMetrics({
      kind: "holds",
      durationSeconds: metrics.durationSeconds ?? 0,
    });
  }
  return false;
}

export function createEmptyMetrics(
  kind: "strength" | "cardio" | "activity" | "holds",
):
  | { kind: "strength"; reps: number; weightLb: number }
  | { kind: "cardio"; durationMinutes: number; distanceMiles: number }
  | { kind: "activity"; durationMinutes: number; effort: number }
  | { kind: "holds"; durationSeconds: number; quality: number } {
  if (kind === "cardio") {
    return { kind: "cardio", durationMinutes: 0, distanceMiles: 0 };
  }
  if (kind === "holds") {
    return { kind: "holds", durationSeconds: 0, quality: 100 };
  }
  if (kind === "activity") {
    return { kind: "activity", durationMinutes: 0, effort: 0 };
  }
  return { kind: "strength", reps: 0, weightLb: 0 };
}

export async function updateSetForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  setId: Id<"exerciseSets">,
  metrics: {
    kind: "strength";
    reps: number;
    weightLb?: number;
  } | {
    kind: "cardio";
    durationMinutes?: number;
    distanceMiles?: number;
    calories?: number;
    effort?: number;
  } | {
    kind: "activity";
    durationMinutes?: number;
    effort?: number;
  } | {
    kind: "holds";
    durationSeconds: number;
    quality?: number;
    weightLb?: number;
  },
  notes: string | undefined,
  base?: {
    metrics: Record<string, unknown>;
    notes?: string;
  },
  editedAt?: number,
) {
  const set = await ctx.db.get(setId);
  if (!set) throw new Error("Set not found");

  const session = await ctx.db.get(set.sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  assertSessionCanEditEntries(session);

  // Per-set last edit wins, by device time. An edit made before the one already
  // applied (for example, a queued offline edit replayed late) is dropped.
  if (editedAt !== undefined && set.metricsEditedAt !== undefined && editedAt < set.metricsEditedAt) {
    return set;
  }

  const now = Date.now();
  // With a device time the whole set takes the newer edit, so no field-level merge.
  const mergedMetrics = base && editedAt === undefined
    ? mergeMetricFields(
        set.metrics as unknown as Record<string, unknown>,
        base.metrics,
        metrics as unknown as Record<string, unknown>,
      ) as typeof metrics
    : metrics;
  // Metrics can merge while notes stay untouched. An omitted note is not an edit.
  const mergedNotes = base && editedAt === undefined
    ? notes === undefined
      ? set.notes
      : mergeNotes(set.notes, base.notes, notes)
    : notes ?? set.notes;
  await ctx.db.patch(setId, {
    metrics: mergedMetrics,
    notes: mergedNotes,
    updatedAt: now,
    ...(editedAt !== undefined ? { metricsEditedAt: editedAt } : {}),
  });

  const siblingSets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session_exercise_order", (q) =>
      q.eq("sessionExerciseId", set.sessionExerciseId),
    )
    .collect();

  const lastSet =
    siblingSets.length > 0
      ? siblingSets.reduce((latest, current) =>
          current.order > latest.order ? current : latest,
        )
      : null;
  // Ghost trailing sets are only for live workouts — keep history edits exact.
  const shouldAppendGhostSet =
    session.status === "active" &&
    lastSet != null &&
    lastSet._id === setId &&
    hasMeaningfulMetrics(metrics) &&
    metrics.kind !== "holds" &&
    metrics.kind !== "cardio" &&
    metrics.kind !== "activity";

  if (shouldAppendGhostSet) {
    await ctx.db.insert("exerciseSets", {
      sessionId: set.sessionId,
      sessionExerciseId: set.sessionExerciseId,
      order: lastSet.order + 1,
      metrics: createEmptyMetrics(metrics.kind),
      createdAt: now,
      updatedAt: now,
    });

    await ctx.db.patch(set.sessionId, {
      updatedAt: now,
      totalSets: (session.totalSets ?? 0) + 1,
    });
  }

  return await ctx.db.get(setId);
}

export const updateSet = mutation({
  args: {
    setId: v.id("exerciseSets"),
    metrics: setMetricsArg,
    notes: v.optional(v.string()),
    baseMetrics: v.optional(setMetricsArg),
    baseNotes: v.optional(v.string()),
    /** Device time of this edit. The newest edit per set wins; older ones are dropped. */
    editedAt: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    return await updateSetForUser(
      ctx,
      userId,
      args.setId,
      args.metrics,
      args.notes,
      args.baseMetrics
        ? { metrics: args.baseMetrics as unknown as Record<string, unknown>, notes: args.baseNotes }
        : undefined,
      args.editedAt,
    );
  },
});

export const resolveSetSuggestion = mutation({
  args: {
    sessionExerciseId: v.id("sessionExercises"),
    suggestionId: v.string(),
    accept: v.optional(v.object({ clientSetId: v.string(), metrics: setMetricsArg })),
  },
  returns: v.object({ setId: v.optional(v.id("exerciseSets")) }),
  handler: async (ctx, { sessionExerciseId, suggestionId, accept }) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const row = await ctx.db.get(sessionExerciseId);
    if (!row && !accept) return {};
    const session = row && await ctx.db.get(row.sessionId);
    if (!row || !session || session.userId !== userId) throw new Error("Exercise not found");

    if (accept) {
      if (!accept.clientSetId || accept.clientSetId.length > 100) throw new Error("Invalid set ID");
      const previous = await ctx.db.query("exerciseSets")
        .withIndex("by_session_exercise_client_set", (q) =>
          q.eq("sessionExerciseId", sessionExerciseId).eq("clientSetId", accept.clientSetId))
        .first();
      if (previous) return { setId: previous._id };
    }

    const pending = row.setSuggestions ?? [];
    const remaining = pending.filter((suggestion) => suggestion.suggestionId !== suggestionId);
    if (session.status !== "active" || remaining.length === pending.length) {
      if (!accept) return {};
      throw new Error("This set suggestion is no longer pending.");
    }
    await ctx.db.patch(row._id, { setSuggestions: remaining });
    if (!accept) return {};

    const exercise = await ctx.db.get(row.exerciseId);
    if (!exercise) throw new Error("Exercise not found");
    assertCommitSetMetrics(accept.metrics, commitMetricsKind(exercise.exerciseType));
    if (!setHasLoggedWork(accept.metrics)) throw new Error("Enter set values before accepting.");
    const last = await ctx.db.query("exerciseSets")
      .withIndex("by_session_exercise_order", (q) => q.eq("sessionExerciseId", row._id))
      .order("desc").first();
    let setId: Id<"exerciseSets">;
    if (last && !last.clientSetId && !last.notes && !setHasLoggedWork(last.metrics)) {
      setId = last._id;
      await ctx.db.patch(setId, { clientSetId: accept.clientSetId });
    } else {
      ({ setId } = await insertEmptySetForUser(ctx, userId, row._id, accept.clientSetId));
    }
    await updateSetForUser(ctx, userId, setId, accept.metrics, undefined);
    return { setId };
  },
});

export async function removeSetForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  setId: Id<"exerciseSets">,
): Promise<{ ok: true }> {
  const set = await ctx.db.get(setId);
  if (!set) return { ok: true };

  const session = await ctx.db.get(set.sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  assertSessionCanEditEntries(session);

  await ctx.db.delete(setId);
  const now = Date.now();
  await ctx.db.patch(set.sessionId, {
    updatedAt: now,
    totalSets: Math.max(0, (session.totalSets ?? 0) - 1),
  });
  return { ok: true };
}

export const removeSet = mutation({
  args: { setId: v.id("exerciseSets") },
  returns: v.object({ ok: v.boolean() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    return await removeSetForUser(ctx, userId, args.setId);
  },
});

/** Reorders existing sets without rewriting their metrics, notes or identities. */
export const reorderSets = mutation({
  args: {
    sessionExerciseId: v.id("sessionExercises"),
    sets: v.array(v.object({ setId: v.id("exerciseSets") })),
  },
  returns: v.object({ ok: v.boolean() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const exercise = await ctx.db.get(args.sessionExerciseId);
    const session = exercise ? await ctx.db.get(exercise.sessionId) : null;
    if (!exercise || !session || session.userId !== userId) throw new Error("Session not found");
    assertSessionCanEditEntries(session);
    if (args.sets.length > 1000) throw new Error("Too many sets to reorder");
    const current = await ctx.db.query("exerciseSets")
      .withIndex("by_session_exercise_order", q => q.eq("sessionExerciseId", exercise._id))
      .take(1001);
    if (current.length > 1000) throw new Error("Too many sets to reorder");
    const byId = new Map(current.map(set => [String(set._id), set]));
    const seen = new Set<string>();
    for (const { setId } of args.sets) {
      if (!byId.has(setId) || seen.has(setId)) throw new Error("Sets do not match this exercise");
      seen.add(setId);
    }
    // A set added on another device since the drag started stays at the end.
    const ordered = [...args.sets.map(({ setId }) => byId.get(setId)!), ...current.filter(set => !seen.has(set._id))];
    const now = Date.now();
    for (const [index, set] of ordered.entries()) {
      if (set.order !== index + 1) await ctx.db.patch(set._id, { order: index + 1, updatedAt: now });
    }
    await ctx.db.patch(session._id, { updatedAt: now });
    return { ok: true };
  },
});

export async function removeExerciseFromSessionForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionExerciseId: Id<"sessionExercises">,
): Promise<{ ok: true }> {
  const sessionExercise = await ctx.db.get(sessionExerciseId);
  if (!sessionExercise) throw new Error("Session exercise not found");

  const session = await ctx.db.get(sessionExercise.sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  assertSessionCanEditEntries(session);

  const exerciseSets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session_exercise", (q) =>
      q.eq("sessionExerciseId", sessionExerciseId),
    )
    .collect();

  for (const exerciseSet of exerciseSets) {
    await ctx.db.delete(exerciseSet._id);
  }
  await ctx.db.delete(sessionExerciseId);

  const now = Date.now();
  await ctx.db.patch(sessionExercise.sessionId, {
    updatedAt: now,
    totalSets: Math.max(0, (session.totalSets ?? 0) - exerciseSets.length),
  });
  await propagateLinkedExerciseRemoval(ctx, session, sessionExercise.exerciseId);

  return { ok: true };
}

export async function updateSessionExerciseNotesForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionExerciseId: Id<"sessionExercises">,
  notes: string,
): Promise<{ notes: string | null }> {
  const sessionExercise = await ctx.db.get(sessionExerciseId);
  if (!sessionExercise) throw new Error("Session exercise not found");

  const session = await ctx.db.get(sessionExercise.sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  assertSessionCanEditEntries(session);
  if (notes.length > 2000) throw new Error("Exercise note must be 2000 characters or fewer");

  const trimmed = notes.trim();
  const now = Date.now();
  await ctx.db.patch(sessionExerciseId, {
    notes: trimmed.length > 0 ? trimmed : undefined,
    updatedAt: now,
  });
  await ctx.db.patch(session._id, { updatedAt: now });
  return { notes: trimmed.length > 0 ? trimmed : null };
}

export async function reorderSessionExercisesForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionId: Id<"gymSessions">,
  orderedIds: Id<"sessionExercises">[],
): Promise<Array<{ sessionExerciseId: Id<"sessionExercises">; order: number }>> {
  const session = await ctx.db.get(sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  assertSessionCanEditEntries(session);

  const rows = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_order", (q) => q.eq("sessionId", sessionId))
    .collect();
  const current = new Set(rows.map((row) => row._id as string));
  const seen = new Set<string>();
  for (const id of orderedIds) {
    if (!current.has(id) || seen.has(id)) {
      throw new Error("Reorder must list every exercise in the active workout exactly once.");
    }
    seen.add(id);
  }
  const missing = rows.filter((row) => !seen.has(row._id as string));
  const desiredExerciseIds = orderedIds.flatMap((id) => {
    const exerciseId = rows.find((row) => row._id === id)?.exerciseId;
    return exerciseId ? [exerciseId] : [];
  });
  if (missing.length > 0 || orderedIds.length !== rows.length) {
    const linked = orderedIds.length > 0 && await applyLinkedExerciseReorder(ctx, session, desiredExerciseIds);
    if (!linked) {
      throw new Error("Reorder must list every exercise in the active workout exactly once.");
    }
  } else if (!(await applyLinkedExerciseReorder(ctx, session, desiredExerciseIds))) {
    const now = Date.now();
    const ordered = [];
    for (let index = 0; index < orderedIds.length; index += 1) {
      const sessionExerciseId = orderedIds[index]!;
      const order = index + 1;
      await ctx.db.patch(sessionExerciseId, { order, updatedAt: now });
      ordered.push({ sessionExerciseId, order });
    }
    await ctx.db.patch(sessionId, { updatedAt: now });
    return ordered;
  }

  const refreshed = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_order", (q) => q.eq("sessionId", sessionId))
    .collect();
  const orderById = new Map(refreshed.map((row) => [row._id as string, row.order]));
  return orderedIds.map((sessionExerciseId) => ({
    sessionExerciseId,
    order: orderById.get(sessionExerciseId) ?? 0,
  }));
}

export const removeExerciseFromSession = mutation({
  args: { sessionExerciseId: v.id("sessionExercises") },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    return await removeExerciseFromSessionForUser(ctx, userId, args.sessionExerciseId);
  },
});

export const duplicateSet = mutation({
  args: { setId: v.id("exerciseSets") },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");

    const set = await ctx.db.get(args.setId);
    if (!set) throw new Error("Set not found");

    const session = await ctx.db.get(set.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }
    assertSessionCanEditEntries(session);

    const siblingSets = await ctx.db
      .query("exerciseSets")
      .withIndex("by_session_exercise_order", (q) =>
        q.eq("sessionExerciseId", set.sessionExerciseId),
      )
      .collect();

    const now = Date.now();
    const orderedSets = [...siblingSets].sort((a, b) => a.order - b.order);
    const currentIndex = orderedSets.findIndex((s) => s._id === set._id);
    if (currentIndex === -1) throw new Error("Set not found");

    const nextSet = orderedSets[currentIndex + 1];

    let newOrder = set.order + 1;
    if (nextSet) {
      newOrder = (set.order + nextSet.order) / 2;
    }

    const hasUsableGap =
      nextSet == null || newOrder > set.order + 1e-9;

    if (!hasUsableGap) {
      // Rare path: if ordering space is exhausted, re-space orders once.
      for (let index = 0; index < orderedSets.length; index += 1) {
        const current = orderedSets[index];
        await ctx.db.patch(current._id, {
          order: (index + 1) * 1024,
          updatedAt: now,
        });
      }
      newOrder = (currentIndex + 1) * 1024 + 512;
    }

    await ctx.db.insert("exerciseSets", {
      sessionId: set.sessionId,
      sessionExerciseId: set.sessionExerciseId,
      order: newOrder,
      startedAt: set.startedAt,
      endedAt: set.endedAt,
      metrics: set.metrics,
      restSeconds: set.restSeconds,
      notes: set.notes,
      createdAt: now,
      updatedAt: now,
    });

    await ctx.db.patch(set.sessionId, {
      updatedAt: now,
      totalSets: (session.totalSets ?? 0) + 1,
    });
    return { ok: true };
  },
});

export const reopenSession = mutation({
  args: { sessionId: v.id("gymSessions") },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }
    if (session.status === "active") {
      throw new Error("Session is already active");
    }

    const now = Date.now();
    await ctx.db.patch(args.sessionId, {
      status: "active",
      endedAt: undefined,
      updatedAt: now,
    });
    const recommendationCache = await ctx.db
      .query("exerciseRecommendationCaches")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .unique();
    if (recommendationCache) {
      await ctx.db.patch(recommendationCache._id, {
        sessions: recommendationCache.sessions.filter(
          (item) => item.sessionId !== args.sessionId,
        ),
        updatedAt: now,
      });
    }
    return await ctx.db.get(args.sessionId);
  },
});

/** Create a fresh active draft from a completed workout without changing history. */
export const restartCompletedSession = mutation({
  args: { sessionId: v.id("gymSessions") },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");

    const source = await ctx.db.get(args.sessionId);
    if (!source || source.userId !== userId) throw new Error("Session not found");
    if (source.status !== "completed") {
      throw new Error("Only completed sessions can be restarted");
    }

    // A restart is safe to retry: an existing active draft always wins over
    // creating a second active session for the same owner. The client can
    // continue that draft and the completed source remains immutable.
    const existingActive = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "active"),
      )
      .order("desc")
      .first();
    if (existingActive) return existingActive;

    const now = Date.now();
    const newSessionId = await ctx.db.insert("gymSessions", {
      userId,
      status: "active",
      startedAt: now,
      createdAt: now,
      updatedAt: now,
      title: source.title,
      totalSets: 0,
      totalVolumeLb: 0,
      totalDurationMinutes: 0,
    });

    const sourceExercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session_order", (q) => q.eq("sessionId", source._id))
      .collect();
    for (const sourceExercise of sourceExercises) {
      const exercise = await ctx.db.get(sourceExercise.exerciseId);
      if (!exercise || exercise.isArchived) continue;
      const sessionExerciseId = await ctx.db.insert("sessionExercises", {
        sessionId: newSessionId,
        exerciseId: sourceExercise.exerciseId,
        order: sourceExercise.order,
        createdAt: now,
        updatedAt: now,
      });
      await ctx.db.insert("exerciseSets", {
        sessionId: newSessionId,
        sessionExerciseId,
        order: 1,
        metrics: createEmptyMetrics(
          exercise.exerciseType === "cardio" ||
            exercise.exerciseType === "activity" ||
            exercise.exerciseType === "holds"
            ? exercise.exerciseType
            : "strength",
        ),
        createdAt: now,
        updatedAt: now,
      });
    }

    return await ctx.db.get(newSessionId);
  },
});

export const generateSessionImageUploadUrl = mutation({
  args: {
    sessionId: v.id("gymSessions"),
  },
  returns: v.string(),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }

    return await ctx.storage.generateUploadUrl();
  },
});

export const saveSessionImage = mutation({
  args: {
    sessionId: v.id("gymSessions"),
    storageId: v.id("_storage"),
  },
  returns: v.string(),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }

    if (
      session.imageStorageId &&
      session.imageStorageId !== args.storageId
    ) {
      try {
        await ctx.storage.delete(session.imageStorageId);
      } catch {
        // Continue even if the old image was already missing.
      }
    }

    await ctx.db.patch(args.sessionId, {
      imageStorageId: args.storageId,
      updatedAt: Date.now(),
    });

    const imageUrl = await ctx.storage.getUrl(args.storageId);
    if (!imageUrl) {
      throw new Error("Uploaded image is unavailable");
    }
    return imageUrl;
  },
});

export const removeSessionImage = mutation({
  args: {
    sessionId: v.id("gymSessions"),
  },
  returns: v.object({ ok: v.boolean() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }

    if (session.imageStorageId) {
      try {
        await ctx.storage.delete(session.imageStorageId);
      } catch {
        // Ignore missing files.
      }
    }

    await ctx.db.patch(args.sessionId, {
      imageStorageId: undefined,
      updatedAt: Date.now(),
    });

    return { ok: true };
  },
});

/** Back up and remove one owned workout in the same transaction. */
export async function deleteSessionForUser(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionId: Id<"gymSessions">,
): Promise<{ ok: true; sessionId: Id<"gymSessions">; backupId: Id<"recentlyDeletedSessions"> }> {
  const session = await ctx.db.get(sessionId);
  if (!session || session.userId !== userId) throw new Error("Session not found");

  const [sessionExercises, exerciseSets] = await Promise.all([
    ctx.db.query("sessionExercises").withIndex("by_session", q => q.eq("sessionId", sessionId)).take(501),
    ctx.db.query("exerciseSets").withIndex("by_session", q => q.eq("sessionId", sessionId)).take(5001),
  ]);
  if (sessionExercises.length > 500 || exerciseSets.length > 5000) {
    throw new Error("Session is too large to back up and delete at once. No changes were made.");
  }

  // Keep original IDs, timestamps, and photo storage. A failed backup aborts deletion.
  const { reactionCounts, ...workout } = session;
  const backupId = await ctx.db.insert("recentlyDeletedSessions", {
    userId, originalSessionId: sessionId, deletedAt: Date.now(),
    session: workout, sessionExercises, exerciseSets,
  });
  for (const set of exerciseSets) await ctx.db.delete(set._id);
  for (const exercise of sessionExercises) await ctx.db.delete(exercise._id);
  await deleteSessionInvites(ctx, sessionId);
  await ctx.db.delete(sessionId);
  if (reactionCounts) {
    await ctx.scheduler.runAfter(0, internal.communityFeed.purgeReactions, { target: { sessionId } });
  }

  const recommendationCache = await ctx.db.query("exerciseRecommendationCaches")
    .withIndex("by_user", q => q.eq("userId", userId)).unique();
  if (recommendationCache) {
    await ctx.db.patch(recommendationCache._id, {
      sessions: recommendationCache.sessions.filter(item => item.sessionId !== sessionId),
      updatedAt: Date.now(),
    });
  }
  return { ok: true, sessionId, backupId };
}

export const deleteSession = mutation({
  args: { sessionId: v.id("gymSessions") },
  returns: v.object({ ok: v.literal(true) }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    await deleteSessionForUser(ctx, userId, args.sessionId);
    return { ok: true as const };
  },
});

/** Discard an active workout draft that never received an exercise. */
export const cancelEmptySession = mutation({
  args: { sessionId: v.id("gymSessions") },
  returns: v.object({ ok: v.literal(true) }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const session = await ctx.db.get(args.sessionId);
    // A retry after a successful cancellation is safe.
    if (!session) return { ok: true as const };
    if (session.userId !== userId) throw new Error("Session not found");
    if (session.status !== "active") throw new Error("Only active workouts can be canceled.");

    const [exercise, set] = await Promise.all([
      ctx.db.query("sessionExercises").withIndex("by_session", q => q.eq("sessionId", args.sessionId)).first(),
      ctx.db.query("exerciseSets").withIndex("by_session", q => q.eq("sessionId", args.sessionId)).first(),
    ]);
    if (exercise || set) throw new Error("A workout with added exercises cannot be canceled.");

    await deleteSessionInvites(ctx, args.sessionId);
    await ctx.db.delete(args.sessionId);
    return { ok: true as const };
  },
});

export const setSessionRestTimer = mutation({
  args: {
    sessionId: v.id("gymSessions"),
    activeTimerStartedAt: v.union(v.number(), v.null()),
    activeTimerDurationSeconds: v.optional(v.union(v.number(), v.null())),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }
    if (session.status !== "active") {
      if (args.activeTimerStartedAt === null) {
        return;
      }
      throw new Error("Cannot set rest timer on a completed session");
    }

    const now = Date.now();
    const isStopping = args.activeTimerStartedAt === null;
    const durationSeconds = isStopping
      ? undefined
      : args.activeTimerDurationSeconds === null ||
          args.activeTimerDurationSeconds === undefined
        ? session.activeTimerDurationSeconds
        : args.activeTimerDurationSeconds;

    await ctx.db.patch(args.sessionId, {
      activeTimerStartedAt: args.activeTimerStartedAt ?? undefined,
      activeTimerDurationSeconds: isStopping ? undefined : durationSeconds,
      updatedAt: now,
    });
    return await ctx.db.get(args.sessionId);
  },
});

export const updateSessionEndTime = mutation({
  args: {
    sessionId: v.id("gymSessions"),
    endedAt: v.number(),
  },
  handler: async (ctx, args) => {
    return await patchCompletedSessionTimes(ctx, {
      sessionId: args.sessionId,
      endedAt: args.endedAt,
    });
  },
});

export const updateActiveSessionStartTime = mutation({
  args: {
    sessionId: v.id("gymSessions"),
    startedAt: v.number(),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }
    if (session.status !== "active") {
      throw new Error("Only active sessions can update their start time");
    }
    if (!Number.isFinite(args.startedAt)) {
      throw new Error("Start time must be a valid timestamp");
    }

    await ctx.db.patch(args.sessionId, {
      startedAt: args.startedAt,
      updatedAt: Date.now(),
    });
    return await ctx.db.get(args.sessionId);
  },
});

const COMMIT_EXERCISE_LIMIT = 100;
const COMMIT_SET_LIMIT = 1000;

function assertSavableTimestamp(value: number, label: "Start time" | "End time") {
  if (!Number.isFinite(value)) {
    throw new Error(label === "Start time" ? "Invalid start time" : "Invalid end time");
  }
  if (value > Date.now() + 5 * 60 * 1000) {
    throw new Error(`${label} cannot be in the future`);
  }
}

export function commitMetricsKind(exerciseType: string): "strength" | "cardio" | "activity" | "holds" {
  if (exerciseType === "cardio" || exerciseType === "activity" || exerciseType === "holds") {
    return exerciseType;
  }
  return "strength";
}

export function assertCommitSetMetrics(
  metrics: { kind: string },
  expectedKind: string,
) {
  if (metrics.kind !== expectedKind) {
    throw new Error("Incorrect metrics for this exercise");
  }
  for (const [key, value] of Object.entries(metrics)) {
    if (key === "kind") continue;
    if (typeof value !== "number" || !Number.isFinite(value) || value < 0) {
      throw new Error("Set values must be nonnegative numbers");
    }
    if ((key === "reps" || key === "durationSeconds") && !Number.isInteger(value)) {
      throw new Error("Reps and seconds must be whole numbers");
    }
    if ((key === "quality" || key === "effort") && value > 100) {
      throw new Error("Effort and quality must be between 0 and 100");
    }
  }
}

/** Logged work that should survive a partner's removal or a stale snapshot. Effort alone does not count. */
function commitSetsHaveLoggedWork(
  sets: ReadonlyArray<{
    metrics: {
      kind?: string;
      reps?: number;
      weightLb?: number;
      durationSeconds?: number;
      durationMinutes?: number;
      distanceMiles?: number;
      calories?: number;
    };
  }>,
) {
  return sets.some((set) => {
    const metrics = set.metrics;
    if (metrics.kind === "holds") return (metrics.durationSeconds ?? 0) > 0;
    if (metrics.kind === "activity") return (metrics.durationMinutes ?? 0) > 0;
    if (metrics.kind === "cardio") {
      return (metrics.durationMinutes ?? 0) > 0 || (metrics.distanceMiles ?? 0) > 0 || (metrics.calories ?? 0) > 0;
    }
    return (metrics.reps ?? 0) > 0 || (metrics.weightLb ?? 0) > 0;
  });
}

function isMeaninglessCommitMetrics(metrics: {
  kind?: string;
  reps?: number;
  weightLb?: number;
  durationSeconds?: number;
  durationMinutes?: number;
  distanceMiles?: number;
  calories?: number;
  effort?: number;
}) {
  if (metrics.kind === "strength") {
    return (metrics.reps ?? 0) <= 0 && (metrics.weightLb ?? 0) <= 0;
  }
  if (metrics.kind === "holds") {
    return (metrics.durationSeconds ?? 0) <= 0;
  }
  if (metrics.kind === "activity") {
    return (metrics.durationMinutes ?? 0) <= 0 && (metrics.effort ?? 0) <= 0;
  }
  if (metrics.kind === "cardio") {
    return (
      (metrics.durationMinutes ?? 0) <= 0 &&
      (metrics.distanceMiles ?? 0) <= 0 &&
      (metrics.calories ?? 0) <= 0 &&
      (metrics.effort ?? 0) <= 0
    );
  }
  return false;
}

function commitSessionDurationMinutes(
  startedAt: number,
  endedAt: number,
  sets: Array<{ metrics: { kind?: string; durationMinutes?: number } }>,
) {
  const activityMinutes = sets.reduce((total, set) => {
    const duration = set.metrics.durationMinutes;
    return set.metrics.kind === "activity" &&
      typeof duration === "number" &&
      Number.isFinite(duration) &&
      duration > 0
      ? total + duration
      : total;
  }, 0);
  return Math.max(
    1,
    Math.round(activityMinutes > 0 ? activityMinutes : (endedAt - startedAt) / 60_000),
  );
}

export async function rememberCompletedSessionExercises(
  ctx: MutationCtx,
  userId: Id<"users">,
  sessionId: Id<"gymSessions">,
  startedAt: number,
  exerciseIds: Id<"exercises">[],
) {
  const existing = await ctx.db
    .query("exerciseRecommendationCaches")
    .withIndex("by_user", (q) => q.eq("userId", userId))
    .unique();
  if (exerciseIds.length === 0) {
    if (!existing) return;
    await ctx.db.patch(existing._id, {
      sessions: existing.sessions.filter((item) => item.sessionId !== sessionId),
      updatedAt: Date.now(),
    });
    return;
  }
  const session = { sessionId, startedAt, exerciseIds };
  const sessions = [session, ...(existing?.sessions ?? []).filter((item) => item.sessionId !== sessionId)]
    .sort((a, b) => b.startedAt - a.startedAt)
    .slice(0, 24);
  const updatedAt = Date.now();
  if (existing) {
    await ctx.db.patch(existing._id, { sessions, updatedAt });
  } else {
    await ctx.db.insert("exerciseRecommendationCaches", { userId, sessions, updatedAt });
  }
}

/**
 * Replace the live per-set save with one transactional snapshot.
 * Retries match exercises and sets by id, then by the device's clientSetId,
 * so a lost response cannot duplicate the workout or report a false failure.
 */
export const commitWorkoutSnapshot = mutation({
  args: {
    sessionId: v.optional(v.id("gymSessions")),
    clientWorkoutId: v.optional(v.string()),
    startedAt: v.optional(v.number()),
    endedAt: v.optional(v.number()),
    complete: v.boolean(),
    pruneMissingExercises: v.boolean(),
    removedSessionExerciseIds: v.array(v.id("sessionExercises")),
    exercises: v.array(
      v.object({
        exerciseId: v.id("exercises"),
        sessionExerciseId: v.optional(v.id("sessionExercises")),
        sets: v.array(
          v.object({
            clientSetId: v.string(),
            setId: v.optional(v.id("exerciseSets")),
            metrics: setMetricsArg,
            notes: v.optional(v.string()),
          }),
        ),
      }),
    ),
    baseExercises: v.optional(v.array(
      v.object({
        exerciseId: v.id("exercises"),
        sessionExerciseId: v.optional(v.id("sessionExercises")),
        sets: v.array(
          v.object({
            clientSetId: v.string(),
            setId: v.optional(v.id("exerciseSets")),
            metrics: setMetricsArg,
            notes: v.optional(v.string()),
          }),
        ),
      }),
    )),
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    status: v.string(),
  }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    if (args.exercises.length > COMMIT_EXERCISE_LIMIT) {
      throw new Error("Too many exercises to save at once");
    }
    if (args.removedSessionExerciseIds.length > COMMIT_EXERCISE_LIMIT) {
      throw new Error("Too many exercises to save at once");
    }
    const setCount = args.exercises.reduce((total, exercise) => total + exercise.sets.length, 0);
    if (setCount > COMMIT_SET_LIMIT) throw new Error("Too many sets to save at once");
    if (args.startedAt !== undefined) assertSavableTimestamp(args.startedAt, "Start time");
    if (args.endedAt !== undefined) assertSavableTimestamp(args.endedAt, "End time");
    if (
      args.startedAt !== undefined &&
      args.endedAt !== undefined &&
      args.endedAt < args.startedAt
    ) {
      throw new Error("End time cannot be before start time");
    }

    const seenExerciseIds = new Set<string>();
    for (const exercise of args.exercises) {
      if (seenExerciseIds.has(exercise.exerciseId)) {
        throw new Error("Each exercise can appear once in a workout");
      }
      seenExerciseIds.add(exercise.exerciseId);
      const clientIds = new Set<string>();
      for (const set of exercise.sets) {
        if (!set.clientSetId || set.clientSetId.length > 100 || clientIds.has(set.clientSetId)) {
          throw new Error("Invalid set key");
        }
        clientIds.add(set.clientSetId);
        if ((set.notes?.length ?? 0) > 2000) throw new Error("Set note is too long");
      }
    }

    if (args.clientWorkoutId !== undefined && (!args.clientWorkoutId || args.clientWorkoutId.length > 100)) {
      throw new Error("Invalid workout key");
    }
    let session: Doc<"gymSessions"> | null = null;
    if (args.sessionId) {
      session = await ctx.db.get(args.sessionId);
      if (!session || session.userId !== userId) throw new Error("Session not found");
    } else {
      if (args.clientWorkoutId) {
        session = await ctx.db.query("gymSessions")
          .withIndex("by_user_client_workout_id", (q) => q.eq("userId", userId).eq("clientWorkoutId", args.clientWorkoutId))
          .unique();
        // A retry of a completed first commit must not recreate it or overwrite later edits.
        if (session?.status === "completed" && args.complete) {
          return { sessionId: session._id, status: session.status };
        }
      }
      session ??= await ctx.db
        .query("gymSessions")
        .withIndex("by_user_status_started_at", (q) =>
          q.eq("userId", userId).eq("status", "active"),
        )
        .order("desc")
        .first();
      if (!session) {
        const now = Date.now();
        const startedAt = args.startedAt ?? now;
        const sessionId = await ctx.db.insert("gymSessions", {
          userId,
          status: "active",
          clientWorkoutId: args.clientWorkoutId,
          startedAt,
          createdAt: now,
          updatedAt: now,
          totalSets: 0,
          totalVolumeLb: 0,
          totalDurationMinutes: 0,
        });
        session = await ctx.db.get(sessionId);
      }
    }
    if (!session) throw new Error("Failed to save session");
    if (!args.sessionId && args.clientWorkoutId && session.clientWorkoutId !== args.clientWorkoutId) {
      if (session.clientWorkoutId) throw new Error("Another workout is already active");
      await ctx.db.patch(session._id, { clientWorkoutId: args.clientWorkoutId });
    }
    assertSessionCanEditEntries(session);

    const startedAt = args.startedAt ?? session.startedAt;
    const endedAt = args.endedAt ?? session.endedAt;
    if (endedAt !== undefined && endedAt < startedAt) {
      throw new Error("End time cannot be before start time");
    }

    const sessionExercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
      .take(COMMIT_EXERCISE_LIMIT + 1);
    if (sessionExercises.length > COMMIT_EXERCISE_LIMIT) {
      throw new Error("Too many exercises to save at once");
    }
    const existingSets = await ctx.db
      .query("exerciseSets")
      .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
      .take(COMMIT_SET_LIMIT + 1);
    if (existingSets.length > COMMIT_SET_LIMIT) {
      throw new Error("Too many sets in this session");
    }

    // A baseline is opt-in for Android; older clients retain their existing snapshot contract.
    const baseline = args.baseExercises;
    const locallyRemoved = baseline?.filter(row => !args.exercises.some(local => local.exerciseId === row.exerciseId)) ?? [];
    if (baseline) {
      if (baseline.length > COMMIT_EXERCISE_LIMIT || baseline.reduce((sum, row) => sum + row.sets.length, 0) > COMMIT_SET_LIMIT) {
        throw new Error("Snapshot baseline is too large");
      }
      const current = sessionExercises.map(row => ({
        exerciseId: row.exerciseId,
        sessionExerciseId: row._id,
        sets: existingSets.filter(set => set.sessionExerciseId === row._id).map(set => ({
          clientSetId: set.clientSetId ?? `server:${set._id}`,
          setId: set._id,
          metrics: set.metrics as Record<string, unknown>,
          notes: set.notes,
        })),
      }));
      args.exercises = mergeWorkoutSnapshot(args.exercises, baseline, current) as typeof args.exercises;
      if (args.exercises.length > COMMIT_EXERCISE_LIMIT || args.exercises.reduce((sum, row) => sum + row.sets.length, 0) > COMMIT_SET_LIMIT) {
        throw new Error("Merged workout is too large");
      }
    }

    const exercisesById = new Map(sessionExercises.map((row) => [row._id as string, row]));
    const exercisesByExerciseId = new Map(sessionExercises.map((row) => [row.exerciseId as string, row]));
    const removedExerciseIds = new Set<string>();
    const explicitRemovalExerciseIds: Id<"exercises">[] = [];
    for (const removed of locallyRemoved) {
      const row = exercisesByExerciseId.get(removed.exerciseId);
      if (row) {
        removedExerciseIds.add(row._id);
        explicitRemovalExerciseIds.push(row.exerciseId);
      }
    }
    for (const removedId of args.removedSessionExerciseIds) {
      const row = exercisesById.get(removedId) ?? (await ctx.db.get(removedId));
      if (!row) continue;
      if (row.sessionId !== session._id) throw new Error("Exercise does not match this session");
      removedExerciseIds.add(row._id);
      explicitRemovalExerciseIds.push(row.exerciseId);
    }

    const keptSetIds = new Set<string>();
    const plannedExerciseIds = new Set<string>();
    const plan: Array<{
      exerciseId: Id<"exercises">;
      order: number;
      row?: Doc<"sessionExercises">;
      sets: Array<{
        clientSetId: string;
        metrics: (typeof args.exercises)[number]["sets"][number]["metrics"];
        notes?: string;
        current?: Doc<"exerciseSets">;
      }>;
    }> = [];

    for (const [index, exerciseArg] of args.exercises.entries()) {
      const exercise = await ctx.db.get(exerciseArg.exerciseId);
      if (!exercise || exercise.isArchived) throw new Error("Exercise not found");
      let row = exerciseArg.sessionExerciseId
        ? exercisesById.get(exerciseArg.sessionExerciseId)
        : undefined;
      if (exerciseArg.sessionExerciseId && !row) {
        const other = await ctx.db.get(exerciseArg.sessionExerciseId);
        if (other) throw new Error("Exercise does not match this session");
      }
      if (row && row.exerciseId !== exerciseArg.exerciseId) {
        throw new Error("Exercise does not match this session");
      }
      if (!row) row = exercisesByExerciseId.get(exerciseArg.exerciseId);
      if (row && removedExerciseIds.has(row._id)) {
        throw new Error("Exercise does not match this session");
      }
      const matchedRow = row;
      if (!matchedRow) {
        const skipRemoved = await linkedCommitShouldSkipExercise(
          ctx,
          session,
          exerciseArg.exerciseId,
          commitSetsHaveLoggedWork(exerciseArg.sets),
          false,
        );
        if (skipRemoved) continue;
      }
      if (matchedRow) plannedExerciseIds.add(matchedRow._id);

      const setsForRow = matchedRow
        ? existingSets.filter((set) => set.sessionExerciseId === matchedRow._id)
        : [];
      const setsById = new Map(setsForRow.map((set) => [set._id as string, set]));
      const setsByClientId = new Map(
        setsForRow.flatMap((set) => (set.clientSetId ? [[set.clientSetId, set] as const] : [])),
      );
      const expectedKind = commitMetricsKind(exercise.exerciseType);
      const resolvedSets = [];
      for (const setArg of exerciseArg.sets) {
        assertCommitSetMetrics(setArg.metrics, expectedKind);
        let current = setArg.setId ? setsById.get(setArg.setId) : undefined;
        if (setArg.setId && !current) {
          const other = existingSets.find((set) => set._id === setArg.setId) ?? (await ctx.db.get(setArg.setId));
          if (other && other.sessionId !== session._id) throw new Error("Set not found");
          if (other && matchedRow && other.sessionExerciseId === matchedRow._id) current = other;
        }
        if (!current && setArg.clientSetId) current = setsByClientId.get(setArg.clientSetId);
        if (current && keptSetIds.has(current._id)) throw new Error("Duplicate set reference");
        if (current) keptSetIds.add(current._id);
        resolvedSets.push({
          clientSetId: setArg.clientSetId,
          metrics: setArg.metrics,
          notes: setArg.notes,
          current,
        });
      }
      plan.push({
        exerciseId: exerciseArg.exerciseId,
        order: index + 1,
        row: matchedRow,
        sets: resolvedSets,
      });
    }

    const deletedExerciseIds = new Set<string>(removedExerciseIds);
    if (args.pruneMissingExercises) {
      for (const row of sessionExercises) {
        if (!plannedExerciseIds.has(row._id)) deletedExerciseIds.add(row._id);
      }
    }

    for (const set of existingSets) {
      const onDeletedExercise = deletedExerciseIds.has(set.sessionExerciseId as string);
      const replacedOnSavedExercise =
        plannedExerciseIds.has(set.sessionExerciseId as string) && !keptSetIds.has(set._id);
      const emptyLeftover = args.complete && !keptSetIds.has(set._id) && isMeaninglessCommitMetrics(set.metrics);
      if (onDeletedExercise || replacedOnSavedExercise || emptyLeftover) {
        await ctx.db.delete(set._id);
      }
    }
    for (const exerciseId of deletedExerciseIds) {
      await ctx.db.delete(exerciseId as Id<"sessionExercises">);
    }

    const now = Date.now();
    const wasActive = session.status === "active";
    // A linked phone's array order is not the shared list. Explicit removals
    // still propagate; exercises dropped only because this snapshot is stale do not.
    const preserveSharedOrder = wasActive && await sessionHasActiveLink(ctx, session);
    if (wasActive) {
      for (const exerciseId of explicitRemovalExerciseIds) {
        await propagateLinkedExerciseRemoval(ctx, session, exerciseId);
      }
    }
    for (const item of plan) {
      let sessionExerciseId = item.row?._id;
      if (!sessionExerciseId) {
        sessionExerciseId = await ctx.db.insert("sessionExercises", {
          sessionId: session._id,
          exerciseId: item.exerciseId,
          order: item.order,
          createdAt: now,
          updatedAt: now,
        });
        if (wasActive) await mirrorInvitedExercise(ctx, session, item.exerciseId);
      } else if (!preserveSharedOrder && item.row && item.row.order !== item.order) {
        await ctx.db.patch(sessionExerciseId, { order: item.order, updatedAt: now });
      }

      for (const [setIndex, set] of item.sets.entries()) {
        const order = setIndex + 1;
        const notes = set.notes === undefined ? {} : { notes: set.notes };
        if (set.current) {
          await ctx.db.patch(set.current._id, {
            order,
            metrics: set.metrics,
            clientSetId: set.clientSetId,
            updatedAt: now,
            ...notes,
          });
        } else {
          await ctx.db.insert("exerciseSets", {
            sessionId: session._id,
            sessionExerciseId,
            order,
            clientSetId: set.clientSetId,
            metrics: set.metrics,
            createdAt: now,
            updatedAt: now,
            ...notes,
          });
        }
      }
    }

    // Planned exercises nobody logged a set on don't belong in a finished workout.
    if (args.complete) await dropExercisesWithoutLoggedSets(ctx, session._id);

    const remainingSets = await ctx.db
      .query("exerciseSets")
      .withIndex("by_session_order", (q) => q.eq("sessionId", session._id))
      .take(COMMIT_SET_LIMIT + 1);
    if (remainingSets.length > COMMIT_SET_LIMIT) {
      throw new Error("Too many sets in this session");
    }

    const completing = args.complete && session.status !== "completed";
    const status = args.complete ? "completed" : session.status;
    const resolvedEndedAt = args.complete ? (args.endedAt ?? session.endedAt ?? now) : endedAt;
    await ctx.db.patch(session._id, {
      status,
      startedAt,
      ...(resolvedEndedAt !== undefined ? { endedAt: resolvedEndedAt } : {}),
      totalSets: remainingSets.length,
      ...(resolvedEndedAt !== undefined
        ? { totalDurationMinutes: commitSessionDurationMinutes(startedAt, resolvedEndedAt, remainingSets) }
        : {}),
      updatedAt: now,
    });

    if (status === "completed") {
      const meaningfulExerciseIds = plan
        .filter((item) => item.sets.length > 0)
        .map((item) => item.exerciseId);
      await rememberCompletedSessionExercises(
        ctx,
        userId,
        session._id,
        startedAt,
        meaningfulExerciseIds,
      );
    }
    if (completing) await finishSessionInvites(ctx, session._id);

    return { sessionId: session._id, status };
  },
});

export const updateSessionTimes = mutation({
  args: {
    sessionId: v.id("gymSessions"),
    startedAt: v.optional(v.number()),
    endedAt: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    if (args.startedAt === undefined && args.endedAt === undefined) {
      throw new Error("Provide a start time, end time, or both");
    }
    return await patchCompletedSessionTimes(ctx, {
      sessionId: args.sessionId,
      startedAt: args.startedAt,
      endedAt: args.endedAt,
    });
  },
});

async function patchCompletedSessionTimes(
  ctx: MutationCtx,
  args: {
    sessionId: Id<"gymSessions">;
    startedAt?: number;
    endedAt?: number;
  },
) {
  const userId = await getAuthUserId(ctx);
  if (!userId) throw new Error("Unauthorized");

  const session = await ctx.db.get(args.sessionId);
  if (!session || session.userId !== userId) {
    throw new Error("Session not found");
  }
  if (session.status !== "completed") {
    throw new Error("Only completed sessions can update start or end time");
  }

  const startedAt =
    args.startedAt !== undefined ? args.startedAt : session.startedAt;
  const endedAt =
    args.endedAt !== undefined ? args.endedAt : session.endedAt;

  if (!Number.isFinite(startedAt)) {
    throw new Error("Invalid start time");
  }
  if (endedAt === undefined || !Number.isFinite(endedAt)) {
    throw new Error("Invalid end time");
  }
  if (endedAt < startedAt) {
    throw new Error("End time cannot be before start time");
  }

  const maxAllowedFutureMs = Date.now() + 5 * 60 * 1000;
  if (endedAt > maxAllowedFutureMs) {
    throw new Error("End time cannot be in the future");
  }
  if (startedAt > maxAllowedFutureMs) {
    throw new Error("Start time cannot be in the future");
  }

  const sets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session", (q) => q.eq("sessionId", args.sessionId))
    .collect();
  const activityMinutes = sets.reduce((total, set) => {
    const metrics = set.metrics as {
      kind?: string;
      durationMinutes?: number;
    };
    return metrics?.kind === "activity" &&
      typeof metrics.durationMinutes === "number" &&
      Number.isFinite(metrics.durationMinutes) &&
      metrics.durationMinutes > 0
      ? total + metrics.durationMinutes
      : total;
  }, 0);

  const now = Date.now();
  await ctx.db.patch(args.sessionId, {
    startedAt,
    endedAt,
    updatedAt: now,
    totalDurationMinutes: Math.max(
      1,
      Math.round(
        activityMinutes > 0 ? activityMinutes : (endedAt - startedAt) / 60000,
      ),
    ),
  });

  return await ctx.db.get(args.sessionId);
}

/** Lightweight, owned workout history for clients that page beyond the home preview. */
export const listMineSummaries = query({
  args: { paginationOpts: paginationOptsValidator },
  returns: paginationResultValidator(v.object({
    id: v.id("gymSessions"), title: v.union(v.string(), v.null()),
    startedAt: v.number(), endedAt: v.optional(v.number()), totalSets: v.number(),
    // Same exercise fields and muscle-group title as `home:recentSessions`.
    exercises: v.array(v.object({
      exerciseName: v.string(),
      exerciseType: v.optional(v.string()),
      icon: v.union(v.string(), v.null()),
      setCount: v.number(),
    })),
    topCategoryNames: v.array(v.string()),
  })),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return { page: [], isDone: true, continueCursor: "" };
    const result = await ctx.db.query("gymSessions")
      .withIndex("by_user_status_started_at", q => q.eq("userId", userId).eq("status", "completed"))
      .order("desc")
      .paginate(args.paginationOpts);
    const rows = await buildSessionListRows(ctx, result.page);
    const page = result.page.map((session, index) => ({
      id: session._id, title: session.title ?? null, startedAt: session.startedAt,
      ...(session.endedAt === undefined ? {} : { endedAt: session.endedAt }),
      totalSets: session.totalSets ?? 0, ...rows[index],
    }));
    return { ...result, page };
  },
});
