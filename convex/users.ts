import { internal } from "./_generated/api";
import { deleteUserSessionInvites, unlinkUsersSessions } from "./sessionInvites";
import { deleteMcpUsage } from "./mcpUsage";
import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";
import { paginationOptsValidator, paginationResultValidator } from "convex/server";

import type { Id } from "./_generated/dataModel";
import { getGuestAwareUserId } from "./guest";
import { internalMutation, internalQuery, mutation, query } from "./_generated/server";

function normalizeEmail(email: string): string {
  return email.trim().toLowerCase();
}

function normalizeName(name: string): string {
  return name.trim();
}

const userProfileImageFieldCandidates = [
  "image",
  "picture",
  "avatarUrl",
  "imageUrl",
  "profileImageUrl",
] as const;

function summarizeProviders(authProviders: string[]) {
  const uniqueProviders = Array.from(
    new Set(
      authProviders
        .map((provider) => provider.trim().toLowerCase())
        .filter((provider) => provider.length > 0),
    ),
  );

  const supportsPasswordSignIn = uniqueProviders.includes("password");
  const supportsAppleSignIn = uniqueProviders.includes("apple");
  const supportsGoogleSignIn = uniqueProviders.includes("google");

  return {
    authProviders: uniqueProviders,
    supportsPasswordSignIn,
    supportsAppleSignIn,
    supportsGoogleSignIn,
    requiresAppleSignIn: supportsAppleSignIn && !supportsPasswordSignIn,
    requiresGoogleSignIn: supportsGoogleSignIn && !supportsPasswordSignIn,
  };
}

type SignInProfileSummary = {
  _id: Id<"users">;
  name: string;
  email: string;
  imageUrl: string | null;
  rank: number | null;
  authProviders: string[];
  supportsPasswordSignIn: boolean;
  supportsAppleSignIn: boolean;
  supportsGoogleSignIn: boolean;
  requiresAppleSignIn: boolean;
  requiresGoogleSignIn: boolean;
};

function getSignInProfilePriority(summary: SignInProfileSummary): number {
  const providerScore =
    (summary.supportsPasswordSignIn ? 4 : 0) +
    (summary.supportsAppleSignIn ? 2 : 0) +
    (summary.supportsGoogleSignIn ? 2 : 0) +
    summary.authProviders.length;
  const imageScore = summary.imageUrl ? 2 : 0;
  return providerScore * 10 + imageScore;
}

async function hasBlockRecord(
  ctx: any,
  userId: Id<"users">,
  blockedUserId: Id<"users">,
) {
  return await ctx.db
    .query("userBlocks")
    .withIndex("by_user_blocked", (q: any) =>
      q.eq("userId", userId).eq("blockedUserId", blockedUserId),
    )
    .first();
}

async function hasFriendRecord(
  ctx: any,
  userId: Id<"users">,
  friendUserId: Id<"users">,
) {
  return await ctx.db
    .query("userFriends")
    .withIndex("by_user_friend", (q: any) =>
      q.eq("userId", userId).eq("friendUserId", friendUserId),
    )
    .first();
}

async function usersAreHiddenFromEachOther(
  ctx: any,
  currentUserId: Id<"users">,
  otherUserId: Id<"users">,
): Promise<boolean> {
  const [aToB, bToA] = await Promise.all([
    hasBlockRecord(ctx, currentUserId, otherUserId),
    hasBlockRecord(ctx, otherUserId, currentUserId),
  ]);

  return Boolean(aToB || bToA);
}

export const me = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getGuestAwareUserId(ctx);
    if (!userId) {
      return null;
    }

    const user = await ctx.db.get(userId);
    if (!user) {
      return null;
    }

    const profile = await ctx.db
      .query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .first();

    const profileImageUrl = profile?.imageStorageId
      ? await ctx.storage.getUrl(profile.imageStorageId)
      : null;

    return {
      ...user,
      profileImageUrl: profileImageUrl ?? undefined,
      gender: profile?.gender ?? profile?.sex ?? null,
      isPrivate: profile?.isPrivate ?? false,
    };
  },
});

export const list = internalQuery({
  args: {},
  handler: async (ctx) => {
    return await ctx.db.query("users").order("desc").collect();
  },
});

export const copyWorkoutDataForTestUser = internalMutation({
  args: {
    sourceEmail: v.string(),
    targetEmail: v.string(),
    replaceTargetData: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const sourceEmail = normalizeEmail(args.sourceEmail);
    const targetEmail = normalizeEmail(args.targetEmail);

    if (
      !process.env.SGYM_TEST_COPY_SOURCE_EMAIL?.trim() ||
      sourceEmail !== normalizeEmail(process.env.SGYM_TEST_COPY_SOURCE_EMAIL) ||
      targetEmail !== "test@gmail.com"
    ) {
      throw new Error("This copy helper is only enabled for the test user.");
    }

    const sourceUser = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", sourceEmail))
      .first();
    const targetUser = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", targetEmail))
      .first();

    if (!sourceUser || !targetUser) {
      throw new Error("Source or target user was not found.");
    }

    const replaceTargetData = args.replaceTargetData ?? true;
    let deletedSessions = 0;
    let deletedSessionExercises = 0;
    let deletedExerciseSets = 0;
    let deletedGoals = 0;
    let deletedWeightEntries = 0;
    let deletedLegacyGoals = 0;

    if (replaceTargetData) {
      const targetSessions = await ctx.db
        .query("gymSessions")
        .withIndex("by_user_started_at", (q) => q.eq("userId", targetUser._id))
        .collect();

      for (const session of targetSessions) {
        const [sessionExercises, exerciseSets] = await Promise.all([
          ctx.db
            .query("sessionExercises")
            .withIndex("by_session", (q) => q.eq("sessionId", session._id))
            .collect(),
          ctx.db
            .query("exerciseSets")
            .withIndex("by_session", (q) => q.eq("sessionId", session._id))
            .collect(),
        ]);

        for (const set of exerciseSets) {
          await ctx.db.delete(set._id);
          deletedExerciseSets += 1;
        }

        for (const sessionExercise of sessionExercises) {
          await ctx.db.delete(sessionExercise._id);
          deletedSessionExercises += 1;
        }

        await ctx.db.delete(session._id);
        if (session.reactionCounts) {
          await ctx.scheduler.runAfter(0, internal.communityFeed.purgeReactions, { target: { sessionId: session._id } });
        }
        deletedSessions += 1;
      }

      const [targetGoals, targetWeights, targetLegacyGoals] =
        await Promise.all([
          ctx.db
            .query("userGoals")
            .withIndex("by_user", (q) => q.eq("userId", targetUser._id))
            .collect(),
          ctx.db
            .query("userWeightEntries")
            .withIndex("by_user", (q) => q.eq("userId", targetUser._id))
            .collect(),
          ctx.db
            .query("userMuscleGoalsLegacy")
            .withIndex("by_user", (q) => q.eq("userId", targetUser._id))
            .collect(),
        ]);

      for (const goal of targetGoals) {
        await ctx.db.delete(goal._id);
        deletedGoals += 1;
      }

      for (const weightEntry of targetWeights) {
        await ctx.db.delete(weightEntry._id);
        deletedWeightEntries += 1;
      }

      for (const legacyGoal of targetLegacyGoals) {
        await ctx.db.delete(legacyGoal._id);
        deletedLegacyGoals += 1;
      }
    }

    const sourceSessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_started_at", (q) => q.eq("userId", sourceUser._id))
      .collect();
    const sessionExerciseIdMap = new Map<
      Id<"sessionExercises">,
      Id<"sessionExercises">
    >();
    let copiedExerciseSets = 0;

    for (const session of sourceSessions) {
      const { _id, _creationTime, userId, reactionCounts: _reactionCounts, ...sessionClone } = session;
      const newSessionId = await ctx.db.insert("gymSessions", {
        ...sessionClone,
        userId: targetUser._id,
      });

      const sourceSessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session_order", (q) => q.eq("sessionId", _id))
        .collect();

      for (const sessionExercise of sourceSessionExercises) {
        const {
          _id: sessionExerciseId,
          _creationTime: sessionExerciseCreationTime,
          sessionId,
          ...sessionExerciseClone
        } = sessionExercise;
        const newSessionExerciseId = await ctx.db.insert("sessionExercises", {
          ...sessionExerciseClone,
          sessionId: newSessionId,
        });
        sessionExerciseIdMap.set(sessionExerciseId, newSessionExerciseId);
        void sessionExerciseCreationTime;
        void sessionId;
      }

      const sourceExerciseSets = await ctx.db
        .query("exerciseSets")
        .withIndex("by_session_order", (q) => q.eq("sessionId", _id))
        .collect();

      for (const set of sourceExerciseSets) {
        const { _id: setId, _creationTime, sessionId, sessionExerciseId, ...setClone } =
          set;
        const newSessionExerciseId = sessionExerciseIdMap.get(sessionExerciseId);
        if (!newSessionExerciseId) {
          throw new Error("Failed to map copied session exercise.");
        }

        await ctx.db.insert("exerciseSets", {
          ...setClone,
          sessionId: newSessionId,
          sessionExerciseId: newSessionExerciseId,
        });
        copiedExerciseSets += 1;
        void setId;
        void _creationTime;
        void sessionId;
      }
    }

    const [sourceGoals, sourceWeights, sourceLegacyGoals] = await Promise.all([
      ctx.db
        .query("userGoals")
        .withIndex("by_user", (q) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("userWeightEntries")
        .withIndex("by_user", (q) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("userMuscleGoalsLegacy")
        .withIndex("by_user", (q) => q.eq("userId", sourceUser._id))
        .collect(),
    ]);

    for (const goal of sourceGoals) {
      const { _id, _creationTime, userId, ...goalClone } = goal;
      await ctx.db.insert("userGoals", {
        ...goalClone,
        userId: targetUser._id,
      });
    }

    for (const weightEntry of sourceWeights) {
      const { _id, _creationTime, userId, ...weightClone } = weightEntry;
      await ctx.db.insert("userWeightEntries", {
        ...weightClone,
        userId: targetUser._id,
      });
    }

    for (const legacyGoal of sourceLegacyGoals) {
      const { _id, _creationTime, userId, ...legacyGoalClone } = legacyGoal;
      await ctx.db.insert("userMuscleGoalsLegacy", {
        ...legacyGoalClone,
        userId: targetUser._id,
      });
    }

    return {
      sourceUserId: sourceUser._id,
      targetUserId: targetUser._id,
      replaceTargetData,
      deleted: {
        sessions: deletedSessions,
        sessionExercises: deletedSessionExercises,
        exerciseSets: deletedExerciseSets,
        goals: deletedGoals,
        weightEntries: deletedWeightEntries,
        legacyGoals: deletedLegacyGoals,
      },
      copied: {
        sessions: sourceSessions.length,
        sessionExercises: sessionExerciseIdMap.size,
        exerciseSets: copiedExerciseSets,
        goals: sourceGoals.length,
        weightEntries: sourceWeights.length,
        legacyGoals: sourceLegacyGoals.length,
      },
    };
  },
});

/** Copy one completed workout into the test account without replacing its data. */
export const copyWorkoutSessionToTestUser = internalMutation({
  args: {
    sourceEmail: v.string(),
    targetEmail: v.string(),
    sessionId: v.id("gymSessions"),
  },
  handler: async (ctx, args) => {
    const sourceEmail = normalizeEmail(args.sourceEmail);
    const targetEmail = normalizeEmail(args.targetEmail);
    if (
      !process.env.SGYM_TEST_COPY_SOURCE_EMAIL?.trim() ||
      sourceEmail !== normalizeEmail(process.env.SGYM_TEST_COPY_SOURCE_EMAIL) ||
      targetEmail !== "test@gmail.com"
    ) {
      throw new Error("This copy helper is only enabled for the test user.");
    }

    const [sourceUser, targetUser, sourceSession] = await Promise.all([
      ctx.db
        .query("users")
        .withIndex("email", (q) => q.eq("email", sourceEmail))
        .first(),
      ctx.db
        .query("users")
        .withIndex("email", (q) => q.eq("email", targetEmail))
        .first(),
      ctx.db.get(args.sessionId),
    ]);
    if (!sourceUser || !targetUser) {
      throw new Error("Source or target user was not found.");
    }
    if (!sourceSession || sourceSession.userId !== sourceUser._id) {
      throw new Error("Source workout was not found for the source user.");
    }
    if (sourceSession.status !== "completed") {
      throw new Error("Only completed workouts can be copied.");
    }

    const targetAtSameStart = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_started_at", (q) =>
        q.eq("userId", targetUser._id).eq("startedAt", sourceSession.startedAt),
      )
      .first();
    if (targetAtSameStart) {
      throw new Error("The test user already has a workout at this start time.");
    }

    const { _id, _creationTime, userId, reactionCounts: _reactionCounts, ...sessionFields } = sourceSession;
    const copiedSessionId = await ctx.db.insert("gymSessions", {
      ...sessionFields,
      userId: targetUser._id,
    });
    const sourceExercises = await ctx.db
      .query("sessionExercises")
      .withIndex("by_session_order", (q) => q.eq("sessionId", sourceSession._id))
      .collect();
    const exerciseIdMap = new Map<
      Id<"sessionExercises">,
      Id<"sessionExercises">
    >();
    for (const exercise of sourceExercises) {
      const {
        _id: sourceExerciseId,
        _creationTime: _exerciseCreationTime,
        sessionId: _sessionId,
        ...exerciseFields
      } = exercise;
      const copiedExerciseId = await ctx.db.insert("sessionExercises", {
        ...exerciseFields,
        sessionId: copiedSessionId,
      });
      exerciseIdMap.set(sourceExerciseId, copiedExerciseId);
    }

    const sourceSets = await ctx.db
      .query("exerciseSets")
      .withIndex("by_session_order", (q) => q.eq("sessionId", sourceSession._id))
      .collect();
    for (const set of sourceSets) {
      const copiedExerciseId = exerciseIdMap.get(set.sessionExerciseId);
      if (!copiedExerciseId) {
        throw new Error("Could not map a workout exercise while copying sets.");
      }
      const {
        _id: _setId,
        _creationTime: _setCreationTime,
        sessionId: _sourceSessionId,
        sessionExerciseId: _sourceExerciseId,
        ...setFields
      } = set;
      await ctx.db.insert("exerciseSets", {
        ...setFields,
        sessionId: copiedSessionId,
        sessionExerciseId: copiedExerciseId,
      });
    }

    return {
      copiedSessionId,
      startedAt: sourceSession.startedAt,
      exerciseCount: sourceExercises.length,
      setCount: sourceSets.length,
    };
  },
});

/** Copy up to 50 completed workouts into the test account, preserving existing data. */
export const copyWorkoutSessionsToTestUser = internalMutation({
  args: {
    sourceEmail: v.string(),
    targetEmail: v.string(),
    sessionIds: v.array(v.id("gymSessions")),
  },
  handler: async (ctx, args) => {
    const sourceEmail = normalizeEmail(args.sourceEmail);
    const targetEmail = normalizeEmail(args.targetEmail);
    if (
      !process.env.SGYM_TEST_COPY_SOURCE_EMAIL?.trim() ||
      sourceEmail !== normalizeEmail(process.env.SGYM_TEST_COPY_SOURCE_EMAIL) ||
      targetEmail !== "test@gmail.com"
    ) {
      throw new Error("This copy helper is only enabled for the test user.");
    }
    if (args.sessionIds.length === 0 || args.sessionIds.length > 50) {
      throw new Error("Provide between 1 and 50 workout IDs.");
    }
    if (new Set(args.sessionIds).size !== args.sessionIds.length) {
      throw new Error("Workout IDs must be unique.");
    }

    const [sourceUser, targetUser] = await Promise.all([
      ctx.db
        .query("users")
        .withIndex("email", (q) => q.eq("email", sourceEmail))
        .first(),
      ctx.db
        .query("users")
        .withIndex("email", (q) => q.eq("email", targetEmail))
        .first(),
    ]);
    if (!sourceUser || !targetUser) {
      throw new Error("Source or target user was not found.");
    }

    const copied: Array<{
      sessionId: Id<"gymSessions">;
      startedAt: number;
      exerciseCount: number;
      setCount: number;
    }> = [];
    let skippedExisting = 0;
    for (const sessionId of args.sessionIds) {
      const sourceSession = await ctx.db.get(sessionId);
      if (!sourceSession || sourceSession.userId !== sourceUser._id) {
        throw new Error("A workout was not found for the source user.");
      }
      if (sourceSession.status !== "completed") {
        throw new Error("Only completed workouts can be copied.");
      }

      const targetAtSameStart = await ctx.db
        .query("gymSessions")
        .withIndex("by_user_started_at", (q) =>
          q.eq("userId", targetUser._id).eq("startedAt", sourceSession.startedAt),
        )
        .first();
      if (targetAtSameStart) {
        skippedExisting += 1;
        continue;
      }

      const { _id: _sourceSessionId, _creationTime, userId, reactionCounts: _reactionCounts, ...sessionFields } = sourceSession;
      const copiedSessionId = await ctx.db.insert("gymSessions", {
        ...sessionFields,
        userId: targetUser._id,
      });
      const sourceExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session_order", (q) => q.eq("sessionId", sourceSession._id))
        .collect();
      const exerciseIdMap = new Map<
        Id<"sessionExercises">,
        Id<"sessionExercises">
      >();
      for (const exercise of sourceExercises) {
        const {
          _id: sourceExerciseId,
          _creationTime: _exerciseCreationTime,
          sessionId: _sessionId,
          ...exerciseFields
        } = exercise;
        const copiedExerciseId = await ctx.db.insert("sessionExercises", {
          ...exerciseFields,
          sessionId: copiedSessionId,
        });
        exerciseIdMap.set(sourceExerciseId, copiedExerciseId);
      }

      const sourceSets = await ctx.db
        .query("exerciseSets")
        .withIndex("by_session_order", (q) => q.eq("sessionId", sourceSession._id))
        .collect();
      for (const set of sourceSets) {
        const copiedExerciseId = exerciseIdMap.get(set.sessionExerciseId);
        if (!copiedExerciseId) {
          throw new Error("Could not map a workout exercise while copying sets.");
        }
        const {
          _id: _setId,
          _creationTime: _setCreationTime,
          sessionId: _sourceWorkoutId,
          sessionExerciseId: _sourceExerciseId,
          ...setFields
        } = set;
        await ctx.db.insert("exerciseSets", {
          ...setFields,
          sessionId: copiedSessionId,
          sessionExerciseId: copiedExerciseId,
        });
      }
      copied.push({
        sessionId: copiedSessionId,
        startedAt: sourceSession.startedAt,
        exerciseCount: sourceExercises.length,
        setCount: sourceSets.length,
      });
    }

    return { copied, skippedExisting };
  },
});

export const listSignInProfiles = internalQuery({
  args: { limit: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const [users, leaderboardCache] = await Promise.all([
      args.limit !== undefined
        ? ctx.db
            .query("users")
            .order("desc")
            .take(Math.max(1, Math.min(args.limit, 200)))
        : ctx.db.query("users").order("desc").collect(),
      ctx.db
        .query("leaderboardCache")
        .withIndex("by_key", (q) => q.eq("key", "last_2_months"))
        .first(),
    ]);
    const rankByUserId = new Map(
      (leaderboardCache?.entries ?? []).map((entry, index) => [
        String(entry.userId),
        index + 1,
      ]),
    );

    const summaries = await Promise.all(
      users.map(async (user) => {
        const email = user.email?.trim().toLowerCase();
        if (!email) {
          return null;
        }

        const profile = await ctx.db
          .query("profiles")
          .withIndex("by_user", (q) => q.eq("userId", user._id))
          .first();
        const storageImageUrl = profile?.imageStorageId
          ? await ctx.storage.getUrl(profile.imageStorageId)
          : null;

        const userRecord = user as Record<string, unknown>;
        const profileImageFromUser = userProfileImageFieldCandidates
          .map((key) => userRecord[key])
          .find(
            (value): value is string =>
              typeof value === "string" && value.trim().length > 0,
          );
        const authAccounts = await ctx.db
          .query("authAccounts")
          .withIndex("userIdAndProvider", (q) => q.eq("userId", user._id))
          .collect();
        const providerSummary = summarizeProviders(
          authAccounts.map((account) => account.provider),
        );

        return {
          _id: user._id,
          name: user.name?.trim() || email || "Member",
          email,
          imageUrl: storageImageUrl ?? profileImageFromUser ?? null,
          rank: profile?.isPrivate ? null : rankByUserId.get(String(user._id)) ?? null,
          ...providerSummary,
        } satisfies SignInProfileSummary;
      }),
    );

    const filteredSummaries = summaries.filter(
      (summary): summary is SignInProfileSummary => summary !== null,
    );

    const dedupedByEmail = new Map<string, SignInProfileSummary>();

    for (const summary of filteredSummaries) {
      const existing = dedupedByEmail.get(summary.email);
      if (!existing) {
        dedupedByEmail.set(summary.email, summary);
        continue;
      }

      const mergedProviderSummary = summarizeProviders([
        ...existing.authProviders,
        ...summary.authProviders,
      ]);

      const preferredSummary =
        getSignInProfilePriority(summary) > getSignInProfilePriority(existing)
          ? summary
          : existing;
      const fallbackSummary =
        preferredSummary._id === summary._id ? existing : summary;

      dedupedByEmail.set(summary.email, {
        ...preferredSummary,
        imageUrl: preferredSummary.imageUrl ?? fallbackSummary.imageUrl,
        rank:
          preferredSummary.rank === null
            ? fallbackSummary.rank
            : fallbackSummary.rank === null
              ? preferredSummary.rank
              : Math.min(preferredSummary.rank, fallbackSummary.rank),
        ...mergedProviderSummary,
      });
    }

    return Array.from(dedupedByEmail.values()).sort((a, b) => {
      if (a.rank !== null && b.rank !== null && a.rank !== b.rank) {
        return a.rank - b.rank;
      }
      if (a.rank !== null) return -1;
      if (b.rank !== null) return 1;
      return a.name.localeCompare(b.name, undefined, { sensitivity: "base" });
    });
  },
});

export const getLinkedSignInOptions = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return null;
    }

    const user = await ctx.db.get(userId);
    const authAccounts = await ctx.db
      .query("authAccounts")
      .withIndex("userIdAndProvider", (q) => q.eq("userId", userId))
      .collect();

    const providerSummary = summarizeProviders(
      authAccounts.map((account) => account.provider),
    );
    const passwordAccount = authAccounts.find(
      (account) => account.provider.trim().toLowerCase() === "password",
    );
    const userEmail =
      typeof user?.email === "string" && user.email.trim().length > 0
        ? normalizeEmail(user.email)
        : null;
    const passwordEmail =
      typeof passwordAccount?.providerAccountId === "string" &&
      passwordAccount.providerAccountId.trim().length > 0
        ? normalizeEmail(passwordAccount.providerAccountId)
        : null;

    return {
      userId,
      userEmail,
      passwordEmail,
      linkedEmail: passwordEmail ?? userEmail,
      ...providerSummary,
    };
  },
});

export const getOnboardingFlowState = query({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      return null;
    }

    const [profile, goals] = await Promise.all([
      ctx.db
        .query("profiles")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .first(),
      ctx.db
        .query("userGoals")
        .withIndex("by_user_active", (q) =>
          q.eq("userId", userId).eq("isActive", true),
        )
        .collect(),
    ]);

    const gender = profile?.gender ?? profile?.sex ?? null;
    const hasGender = gender === "male" || gender === "female";
    const hasMuscleGoals = goals.some(
      (goal) => goal.goalType === "muscle" && goal.categoryId,
    );

    return {
      userId,
      gender,
      hasGender,
      hasMuscleGoals,
      isComplete: hasGender && hasMuscleGoals,
      nextStep: !hasGender
        ? "gender"
        : !hasMuscleGoals
          ? "muscle_goals"
          : null,
    };
  },
});

export const getByEmail = internalQuery({
  args: { email: v.string() },
  handler: async (ctx, args) => {
    const email = normalizeEmail(args.email);
    return await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", email))
      .first();
  },
});

export const getSignInGuidanceByEmail = internalQuery({
  args: { email: v.string() },
  handler: async (ctx, args) => {
    const email = normalizeEmail(args.email);
    if (!email) {
      return null;
    }

    const users = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", email))
      .collect();

    const authAccountsByUser = await Promise.all(
      users.map(async (user) => {
        const authAccounts = await ctx.db
          .query("authAccounts")
          .withIndex("userIdAndProvider", (q) => q.eq("userId", user._id))
          .collect();
        return authAccounts;
      }),
    );
    const flattenedAuthAccounts = authAccountsByUser.flat();
    const providerSummary = summarizeProviders(
      flattenedAuthAccounts.map((account) => account.provider),
    );

    const passwordAccountByEmail = await ctx.db
      .query("authAccounts")
      .withIndex("providerAndAccountId", (q) =>
        q.eq("provider", "password").eq("providerAccountId", email),
      )
      .first();

    const supportsPasswordSignIn =
      providerSummary.supportsPasswordSignIn || Boolean(passwordAccountByEmail);
    const accountExists = users.length > 0 || Boolean(passwordAccountByEmail);
    const requiresAppleSignIn =
      accountExists &&
      !supportsPasswordSignIn &&
      providerSummary.supportsAppleSignIn;
    const requiresGoogleSignIn =
      accountExists &&
      !supportsPasswordSignIn &&
      providerSummary.supportsGoogleSignIn;

    if (!accountExists) {
      return {
        email,
        accountExists: false,
        authProviders: [],
        supportsPasswordSignIn: false,
        supportsAppleSignIn: false,
        supportsGoogleSignIn: false,
        requiresAppleSignIn: false,
        requiresGoogleSignIn: false,
      };
    }

    return {
      email,
      accountExists,
      authProviders: providerSummary.authProviders,
      supportsPasswordSignIn,
      supportsAppleSignIn: providerSummary.supportsAppleSignIn,
      supportsGoogleSignIn: providerSummary.supportsGoogleSignIn,
      requiresAppleSignIn,
      requiresGoogleSignIn,
      userIds: users.map((user) => user._id),
    };
  },
});

export const create = internalMutation({
  args: {
    email: v.string(),
    name: v.string(),
  },
  handler: async (ctx, args) => {
    const email = normalizeEmail(args.email);
    const name = normalizeName(args.name);

    if (!email) {
      throw new Error("Email is required");
    }
    if (!name) {
      throw new Error("Name is required");
    }

    const existing = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", email))
      .first();

    if (existing) {
      throw new Error("A user with this email already exists");
    }

    const id = await ctx.db.insert("users", {
      email,
      name,
      emailVerificationTime: Date.now(),
    });

    return await ctx.db.get(id);
  },
});

export const upsertByEmail = internalMutation({
  args: {
    email: v.string(),
    name: v.string(),
  },
  handler: async (ctx, args) => {
    const email = normalizeEmail(args.email);
    const name = normalizeName(args.name);

    if (!email) {
      throw new Error("Email is required");
    }
    if (!name) {
      throw new Error("Name is required");
    }

    const existing = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", email))
      .first();

    if (!existing) {
      const id = await ctx.db.insert("users", {
        email,
        name,
        emailVerificationTime: Date.now(),
      });
      return await ctx.db.get(id);
    }

    await ctx.db.patch(existing._id, {
      name,
    });

    return await ctx.db.get(existing._id);
  },
});

export const updateDisplayName = mutation({
  args: {
    name: v.string(),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const name = normalizeName(args.name);
    if (!name) {
      throw new Error("Display name is required");
    }
    if (name.length > 80) {
      throw new Error("Display name must be 80 characters or fewer");
    }

    await ctx.db.patch(userId, { name });
    return await ctx.db.get(userId);
  },
});

/** Owned connection lists, independent of leaderboard activity or profile privacy. */
export const listConnections = query({
  args: {
    direction: v.union(v.literal("followers"), v.literal("following")),
    paginationOpts: paginationOptsValidator,
  },
  returns: paginationResultValidator(v.object({
    userId: v.id("users"), name: v.string(), imageUrl: v.union(v.string(), v.null()),
    isFollowing: v.boolean(), isFollowedBy: v.boolean(),
  })),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const numItems = Math.max(1, Math.min(50, args.paginationOpts.numItems));
    const options = { ...args.paginationOpts, numItems };
    const page = args.direction === "following"
      ? await ctx.db.query("userFriends").withIndex("by_user", q => q.eq("userId", userId)).order("desc").paginate(options)
      : await ctx.db.query("userFriends").withIndex("by_friend", q => q.eq("friendUserId", userId)).order("desc").paginate(options);
    const entries = await Promise.all(page.page.map(async edge => {
      const targetId = args.direction === "following" ? edge.friendUserId : edge.userId;
      if (await usersAreHiddenFromEachOther(ctx, userId, targetId)) return null;
      const target = await ctx.db.get(targetId);
      if (!target) return null;
      const [profile, following, follower] = await Promise.all([
        ctx.db.query("profiles").withIndex("by_user", q => q.eq("userId", targetId)).first(),
        hasFriendRecord(ctx, userId, targetId), hasFriendRecord(ctx, targetId, userId),
      ]);
      const uploaded = profile?.imageStorageId ? await ctx.storage.getUrl(profile.imageStorageId) : null;
      return { userId: targetId, name: target.name?.trim() || "Athlete", imageUrl: uploaded ?? target.image ?? null,
        isFollowing: Boolean(following), isFollowedBy: Boolean(follower) };
    }));
    return { ...page, page: entries.filter((entry): entry is NonNullable<typeof entry> => entry !== null) };
  },
});

export const followUser = mutation({
  args: {
    userId: v.id("users"),
  },
  handler: async (ctx, args) => {
    const currentUserId = await getAuthUserId(ctx);
    if (!currentUserId) {
      throw new Error("Unauthorized");
    }
    if (currentUserId === args.userId) {
      throw new Error("You cannot follow yourself");
    }

    const targetUser = await ctx.db.get(args.userId);
    if (!targetUser) {
      throw new Error("User not found");
    }

    const hidden = await usersAreHiddenFromEachOther(ctx, currentUserId, args.userId);
    if (hidden) {
      throw new Error("You cannot follow this user");
    }

    const existing = await hasFriendRecord(ctx, currentUserId, args.userId);
    if (existing) {
      return { success: true, isFollowing: true };
    }

    await ctx.db.insert("userFriends", {
      userId: currentUserId,
      friendUserId: args.userId,
      createdAt: Date.now(),
    });

    return { success: true, isFollowing: true };
  },
});

export const unfollowUser = mutation({
  args: {
    userId: v.id("users"),
  },
  handler: async (ctx, args) => {
    const currentUserId = await getAuthUserId(ctx);
    if (!currentUserId) {
      throw new Error("Unauthorized");
    }
    if (currentUserId === args.userId) {
      throw new Error("You cannot unfollow yourself");
    }

    const existing = await hasFriendRecord(ctx, currentUserId, args.userId);
    if (existing) {
      await ctx.db.delete(existing._id);
    }

    await unlinkUsersSessions(ctx, currentUserId, args.userId);

    return { success: true, isFollowing: false };
  },
});

export const addFriend = followUser;
export const removeFriend = unfollowUser;

export const removeFollower = mutation({
  args: {
    userId: v.id("users"),
  },
  handler: async (ctx, args) => {
    const currentUserId = await getAuthUserId(ctx);
    if (!currentUserId) {
      throw new Error("Unauthorized");
    }
    if (currentUserId === args.userId) {
      throw new Error("You cannot remove yourself as a follower");
    }

    const existing = await hasFriendRecord(ctx, args.userId, currentUserId);
    if (existing) {
      await ctx.db.delete(existing._id);
    }

    await unlinkUsersSessions(ctx, currentUserId, args.userId);

    return { success: true, isFollowedBy: false };
  },
});

export const blockUser = mutation({
  args: {
    userId: v.id("users"),
  },
  handler: async (ctx, args) => {
    const currentUserId = await getAuthUserId(ctx);
    if (!currentUserId) {
      throw new Error("Unauthorized");
    }
    if (currentUserId === args.userId) {
      throw new Error("You cannot block yourself");
    }

    const targetUser = await ctx.db.get(args.userId);
    if (!targetUser) {
      throw new Error("User not found");
    }

    const existing = await hasBlockRecord(ctx, currentUserId, args.userId);
    if (!existing) {
      await ctx.db.insert("userBlocks", {
        userId: currentUserId,
        blockedUserId: args.userId,
        createdAt: Date.now(),
      });
    }

    const [currentFriendRecord, targetFriendRecord] = await Promise.all([
      hasFriendRecord(ctx, currentUserId, args.userId),
      hasFriendRecord(ctx, args.userId, currentUserId),
    ]);
    if (currentFriendRecord) {
      await ctx.db.delete(currentFriendRecord._id);
    }
    if (targetFriendRecord) {
      await ctx.db.delete(targetFriendRecord._id);
    }

    await unlinkUsersSessions(ctx, currentUserId, args.userId);

    return { success: true };
  },
});

export const unblockUser = mutation({
  args: {
    userId: v.id("users"),
  },
  handler: async (ctx, args) => {
    const currentUserId = await getAuthUserId(ctx);
    if (!currentUserId) {
      throw new Error("Unauthorized");
    }
    if (currentUserId === args.userId) {
      throw new Error("You cannot unblock yourself");
    }

    const existing = await hasBlockRecord(ctx, currentUserId, args.userId);
    if (existing) {
      await ctx.db.delete(existing._id);
    }

    return { success: true };
  },
});

export const listBlockedUsers = query({
  args: {},
  handler: async (ctx) => {
    const currentUserId = await getAuthUserId(ctx);
    if (!currentUserId) {
      return [];
    }

    const blocks = await ctx.db
      .query("userBlocks")
      .withIndex("by_user", (q) => q.eq("userId", currentUserId))
      .order("desc")
      .collect();

    const blockedUsers = await Promise.all(
      blocks.map(async (block) => {
        const [user, profile] = await Promise.all([
          ctx.db.get(block.blockedUserId),
          ctx.db
            .query("profiles")
            .withIndex("by_user", (q) => q.eq("userId", block.blockedUserId))
            .first(),
        ]);

        if (!user) {
          return null;
        }

        const storageImageUrl = profile?.imageStorageId
          ? await ctx.storage.getUrl(profile.imageStorageId)
          : null;
        const userRecord = user as Record<string, unknown>;
        const profileImageFromUser = userProfileImageFieldCandidates
          .map((key) => userRecord[key])
          .find(
            (value): value is string =>
              typeof value === "string" && value.trim().length > 0,
          );

        return {
          userId: user._id,
          name: user.name?.trim() || user.email?.trim() || "Member",
          email: user.email ?? null,
          imageUrl: storageImageUrl ?? profileImageFromUser ?? null,
          blockedAt: block.createdAt,
        };
      }),
    );

    return blockedUsers.filter(
      (user): user is NonNullable<(typeof blockedUsers)[number]> =>
        user !== null,
    );
  },
});

/** Privacy can only be changed by the authenticated account owner. */
export const setProfilePrivacy = mutation({
  args: { isPrivate: v.boolean() },
  returns: v.null(),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");
    const profile = await ctx.db.query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", userId)).first();
    const now = Date.now();
    if (profile) {
      await ctx.db.patch(profile._id, { isPrivate: args.isPrivate, updatedAt: now });
    } else {
      await ctx.db.insert("profiles", {
        userId, role: "user", isPrivate: args.isPrivate,
        canManageUsers: false, canViewAnalytics: false, canManageContent: false,
        createdAt: now, updatedAt: now,
      });
    }
    return null;
  },
});

export const setProfileGender = mutation({
  args: {
    gender: v.union(v.literal("male"), v.literal("female")),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const now = Date.now();
    const existingProfile = await ctx.db
      .query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .first();

    if (existingProfile) {
      await ctx.db.patch(existingProfile._id, {
        gender: args.gender,
        sex: undefined,
        updatedAt: now,
      });
      return await ctx.db.get(existingProfile._id);
    }

    const profileId = await ctx.db.insert("profiles", {
      userId,
      role: "user",
      gender: args.gender,
      canManageUsers: false,
      canViewAnalytics: false,
      canManageContent: false,
      createdAt: now,
      updatedAt: now,
    });

    return await ctx.db.get(profileId);
  },
});

export const generateProfileImageUploadUrl = mutation({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    return await ctx.storage.generateUploadUrl();
  },
});

export const saveProfileImage = mutation({
  args: {
    storageId: v.id("_storage"),
  },
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const now = Date.now();
    const existingProfile = await ctx.db
      .query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .first();

    if (
      existingProfile?.imageStorageId &&
      existingProfile.imageStorageId !== args.storageId
    ) {
      try {
        await ctx.storage.delete(existingProfile.imageStorageId);
      } catch {
        // Continue even if the old image was already missing.
      }
    }

    if (existingProfile) {
      await ctx.db.patch(existingProfile._id, {
        imageStorageId: args.storageId,
        updatedAt: now,
      });
    } else {
      await ctx.db.insert("profiles", {
        userId,
        role: "user",
        imageStorageId: args.storageId,
        canManageUsers: false,
        canViewAnalytics: false,
        canManageContent: false,
        createdAt: now,
        updatedAt: now,
      });
    }

    return await ctx.storage.getUrl(args.storageId);
  },
});

export const deleteAccountAndRelatedData = mutation({
  args: {},
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) {
      throw new Error("Unauthorized");
    }

    const coachMemory = await ctx.db.query("coachMemories").withIndex("by_user", q => q.eq("userId", userId)).unique();
    if (coachMemory) await ctx.db.delete(coachMemory._id);
    await ctx.scheduler.runAfter(0, internal.sharedCoach.purgeAccount, { userId });
    await ctx.scheduler.runAfter(0, internal.communityFeed.purgeReactions, { target: { userId } });
    await deleteUserSessionInvites(ctx, userId);
    await deleteMcpUsage(ctx, userId);
    const clubRanking = await ctx.db.query("thousandClubRankings").withIndex("by_user", q => q.eq("userId", userId)).unique();
    if (clubRanking) await ctx.db.delete(clubRanking._id);

    // Account deletion must also erase recovery snapshots and retained photos.
    while (true) {
      const backups = await ctx.db.query("recentlyDeletedSessions")
        .withIndex("by_user_deleted_at", q => q.eq("userId", userId)).take(100);
      for (const backup of backups) {
        if (backup.session.imageStorageId) await ctx.storage.delete(backup.session.imageStorageId);
        await ctx.db.delete(backup._id);
      }
      if (backups.length < 100) break;
    }

    const profiles = await ctx.db
      .query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect();
    for (const profile of profiles) {
      if (profile.imageStorageId) {
        try {
          await ctx.storage.delete(profile.imageStorageId);
        } catch {
          // Ignore missing files.
        }
      }
      await ctx.db.delete(profile._id);
    }

    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_started_at", (q) => q.eq("userId", userId))
      .collect();
    for (const session of sessions) {
      if (session.imageStorageId) {
        try {
          await ctx.storage.delete(session.imageStorageId);
        } catch {
          // Ignore missing files.
        }
      }

      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();

      for (const sessionExercise of sessionExercises) {
        const exerciseSets = await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise", (q) =>
            q.eq("sessionExerciseId", sessionExercise._id),
          )
          .collect();
        for (const exerciseSet of exerciseSets) {
          await ctx.db.delete(exerciseSet._id);
        }
        await ctx.db.delete(sessionExercise._id);
      }

      await ctx.db.delete(session._id);
    }

    const userGoals = await ctx.db
      .query("userGoals")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect();
    for (const goal of userGoals) {
      await ctx.db.delete(goal._id);
    }

    const legacyGoals = await ctx.db
      .query("userMuscleGoalsLegacy")
      .withIndex("by_user", (q) => q.eq("userId", userId))
      .collect();
    for (const legacyGoal of legacyGoals) {
      await ctx.db.delete(legacyGoal._id);
    }

    const [weightEntries, feedbackEntries, recommendationCaches, userBadges] =
      await Promise.all([
        ctx.db
          .query("userWeightEntries")
          .withIndex("by_user", (q) => q.eq("userId", userId))
          .collect(),
        ctx.db
          .query("feedback")
          .withIndex("by_user_created_at", (q) => q.eq("userId", userId))
          .collect(),
        ctx.db
          .query("exerciseRecommendationCaches")
          .withIndex("by_user", (q) => q.eq("userId", userId))
          .collect(),
        ctx.db
          .query("userBadges")
          .withIndex("by_user", (q) => q.eq("userId", userId))
          .collect(),
      ]);
    for (const entry of weightEntries) {
      await ctx.db.delete(entry._id);
    }
    for (const entry of feedbackEntries) {
      await ctx.db.delete(entry._id);
    }
    for (const cache of recommendationCaches) {
      await ctx.db.delete(cache._id);
    }
    for (const badge of userBadges) {
      await ctx.db.delete(badge._id);
    }

    const appVersionReports = await ctx.db
      .query("userAppVersions")
      .withIndex("by_user_app", (q) => q.eq("userId", userId))
      .collect();
    for (const report of appVersionReports) {
      await ctx.db.delete(report._id);
    }

    const leaderboardCaches = await ctx.db.query("leaderboardCache").collect();
    for (const cache of leaderboardCaches) {
      const entries = cache.entries.filter((entry) => entry.userId !== userId);
      if (entries.length !== cache.entries.length) {
        await ctx.db.patch(cache._id, { entries });
      }
    }

    const [categories, muscles, exercises, activations, promotedProfiles] =
      await Promise.all([
        ctx.db.query("muscleGroupCategories").collect(),
        ctx.db.query("muscleGroups").collect(),
        ctx.db.query("exercises").collect(),
        ctx.db.query("exerciseMuscleActivations").collect(),
        ctx.db
          .query("profiles")
          .withIndex("by_promoted_by_user", (q) =>
            q.eq("promotedByUserId", userId),
          )
          .collect(),
      ]);
    for (const category of categories) {
      if (category.createdById === userId) {
        await ctx.db.patch(category._id, { createdById: undefined });
      }
    }
    for (const muscle of muscles) {
      if (muscle.createdById === userId) {
        await ctx.db.patch(muscle._id, { createdById: undefined });
      }
    }
    for (const exercise of exercises) {
      const update: { createdById?: undefined; updatedById?: undefined } = {};
      if (exercise.createdById === userId) update.createdById = undefined;
      if (exercise.updatedById === userId) update.updatedById = undefined;
      if ("createdById" in update || "updatedById" in update) {
        await ctx.db.patch(exercise._id, update);
      }
    }
    for (const activation of activations) {
      if (activation.createdById === userId) {
        await ctx.db.patch(activation._id, { createdById: undefined });
      }
    }
    for (const profile of promotedProfiles) {
      await ctx.db.patch(profile._id, {
        promotedByUserId: undefined,
        promotedAt: undefined,
      });
    }

    const [blocksCreatedByUser, blocksTargetingUser] = await Promise.all([
      ctx.db
        .query("userBlocks")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .collect(),
      ctx.db
        .query("userBlocks")
        .withIndex("by_blocked", (q) => q.eq("blockedUserId", userId))
        .collect(),
    ]);
    const blockRecordIds = new Set([
      ...blocksCreatedByUser.map((item) => item._id),
      ...blocksTargetingUser.map((item) => item._id),
    ]);
    for (const blockRecordId of blockRecordIds) {
      await ctx.db.delete(blockRecordId);
    }

    const [friendsCreatedByUser, friendsTargetingUser] = await Promise.all([
      ctx.db
        .query("userFriends")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .collect(),
      ctx.db
        .query("userFriends")
        .withIndex("by_friend", (q) => q.eq("friendUserId", userId))
        .collect(),
    ]);
    const friendRecordIds = new Set([
      ...friendsCreatedByUser.map((item) => item._id),
      ...friendsTargetingUser.map((item) => item._id),
    ]);
    for (const friendRecordId of friendRecordIds) {
      await ctx.db.delete(friendRecordId);
    }

    const authSessions = await ctx.db
      .query("authSessions")
      .withIndex("userId", (q) => q.eq("userId", userId))
      .collect();
    const authSessionIds = new Set(authSessions.map((session) => session._id));

    const authRefreshTokens = await ctx.db.query("authRefreshTokens").collect();
    for (const token of authRefreshTokens) {
      if (authSessionIds.has(token.sessionId)) {
        await ctx.db.delete(token._id);
      }
    }

    for (const session of authSessions) {
      await ctx.db.delete(session._id);
    }

    const authAccounts = await ctx.db
      .query("authAccounts")
      .withIndex("userIdAndProvider", (q) => q.eq("userId", userId))
      .collect();
    for (const authAccount of authAccounts) {
      await ctx.db.delete(authAccount._id);
    }

    const user = await ctx.db.get(userId);
    if (user) {
      await ctx.db.delete(userId);
    }

    return { success: true };
  },
});
