import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import { internalQuery, type QueryCtx } from "./_generated/server";
import { loadUnfinishedSessionForUser, unfinishedSessionDetailsValidator } from "./home";
import { loadMuscleOverviewForUser } from "./muscleOverviewLoad";
import type { MuscleOverviewMuscle } from "./muscleOverview";

const GYM_DAYS = 7;

const muscleValidator = v.object({
  id: v.id("muscleGroups"),
  name: v.string(),
  categoryName: v.union(v.string(), v.null()),
  directSets: v.number(),
  weightedSets: v.number(),
  lastTrainedAt: v.union(v.string(), v.null()),
});

const muscleGroupValidator = v.object({
  id: v.id("muscleGroupCategories"),
  name: v.string(),
  currentSets: v.number(),
  targetSets: v.union(v.number(), v.null()),
  remainingSets: v.union(v.number(), v.null()),
});

const gymSnapshotValidator = v.object({
  updatedAt: v.union(v.number(), v.null()),
  ownerConfigured: v.boolean(),
  days: v.number(),
  since: v.union(v.string(), v.null()),
  latestSessionAt: v.union(v.string(), v.null()),
  muscles: v.array(muscleValidator),
  muscleGroups: v.array(muscleGroupValidator),
  unfinished: unfinishedSessionDetailsValidator,
});

const emptyGym = {
  updatedAt: null,
  ownerConfigured: false,
  days: GYM_DAYS,
  since: null,
  latestSessionAt: null,
  muscles: [],
  muscleGroups: [],
  unfinished: { hasUnfinished: false as const },
};

function newestStamp(...stamps: Array<number | null>): number | null {
  let best: number | null = null;
  for (const stamp of stamps) {
    if (stamp === null) continue;
    if (best === null || stamp > best) best = stamp;
  }
  return best;
}

function sessionStamp(session: { updatedAt?: number; startedAt: number } | null): number | null {
  if (!session) return null;
  return typeof session.updatedAt === "number" ? session.updatedAt : session.startedAt;
}

function muscleGroupsFromOverview(
  muscles: Array<MuscleOverviewMuscle<Id<"muscleGroups">, Id<"muscleGroupCategories">, Id<"exercises">>>,
) {
  const groups: Array<{
    id: Id<"muscleGroupCategories">;
    name: string;
    currentSets: number;
    targetSets: number | null;
    remainingSets: number | null;
  }> = [];
  const seen = new Set<string>();
  for (const muscle of muscles) {
    if (muscle.categoryId === null || muscle.categoryName === null || muscle.categoryCurrentSets === null) continue;
    const key = String(muscle.categoryId);
    if (seen.has(key)) continue;
    seen.add(key);
    groups.push({
      id: muscle.categoryId,
      name: muscle.categoryName,
      currentSets: muscle.categoryCurrentSets,
      targetSets: muscle.categoryTargetSets,
      remainingSets: muscle.categoryRemainingSets,
    });
  }
  return groups;
}

async function resolveOwner(ctx: QueryCtx): Promise<Id<"users"> | null> {
  const raw = process.env.DASHBOARD_OWNER_ID?.trim();
  if (!raw) return null;
  const userId = ctx.db.normalizeId("users", raw);
  if (!userId) return null;
  const user = await ctx.db.get(userId);
  if (!user) return null;
  return userId;
}

/**
 * Read-only gym snapshot for GET /dashboard/gym.
 * Weekly sets are completed sessions only. The active workout is returned separately.
 */
export const gym = internalQuery({
  args: { now: v.number() },
  returns: gymSnapshotValidator,
  handler: async (ctx, args) => {
    const userId = await resolveOwner(ctx);
    if (!userId) return emptyGym;

    const [loaded, latest, active, unfinished] = await Promise.all([
      loadMuscleOverviewForUser(ctx, {
        userId,
        now: args.now,
        days: GYM_DAYS,
        includeUnfinishedSession: false,
      }),
      ctx.db
        .query("gymSessions")
        .withIndex("by_user_status_started_at", (q) =>
          q.eq("userId", userId).eq("status", "completed"),
        )
        .order("desc")
        .first(),
      ctx.db
        .query("gymSessions")
        .withIndex("by_user_status_started_at", (q) =>
          q.eq("userId", userId).eq("status", "active"),
        )
        .order("desc")
        .first(),
      loadUnfinishedSessionForUser(ctx, userId, args.now),
    ]);

    return {
      updatedAt: newestStamp(loaded.updatedAt, sessionStamp(latest), sessionStamp(active)),
      ownerConfigured: true,
      days: loaded.overview.days,
      since: loaded.overview.since,
      latestSessionAt: latest ? new Date(latest.startedAt).toISOString() : null,
      muscles: loaded.overview.muscles.map((muscle) => ({
        id: muscle.id,
        name: muscle.name,
        categoryName: muscle.categoryName,
        directSets: muscle.directSets,
        weightedSets: muscle.weightedSets,
        lastTrainedAt: muscle.lastTrainedAt,
      })),
      muscleGroups: muscleGroupsFromOverview(loaded.overview.muscles),
      unfinished,
    };
  },
});
