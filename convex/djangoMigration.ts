import { internalMutation, internalQuery } from "./_generated/server";
import type { Id } from "./_generated/dataModel";
import { v } from "convex/values";

const exerciseTypeValidator = v.union(
  v.literal("machine"),
  v.literal("dumbbell"),
  v.literal("barbell"),
  v.literal("smith"),
  v.literal("cable"),
  v.literal("calisthenics"),
  v.literal("holds"),
  v.literal("general"),
  v.literal("cardio"),
);

const profileRoleValidator = v.union(
  v.literal("user"),
  v.literal("admin"),
  v.literal("super_admin"),
);

const goalTypeValidator = v.union(
  v.literal("muscle"),
  v.literal("cardio_time"),
  v.literal("cardio_distance"),
  v.literal("cardio_sessions"),
);

const sessionStatusValidator = v.union(
  v.literal("active"),
  v.literal("completed"),
  v.literal("cancelled"),
);

const setMetricsValidator = v.union(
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
  // Keep migration tolerant of newer metric shapes we do not process yet.
  v.any(),
);

const clearableTableValidator = v.union(
  v.literal("exerciseSets"),
  v.literal("sessionExercises"),
  v.literal("gymSessions"),
  v.literal("userMuscleGoalsLegacy"),
  v.literal("userGoals"),
  v.literal("appUpdateConfigs"),
  v.literal("profiles"),
  v.literal("exerciseMuscleActivations"),
  v.literal("exercises"),
  v.literal("muscleGroups"),
  v.literal("muscleGroupCategories"),
);

const coreUserValidator = v.object({
  djangoId: v.number(),
  name: v.optional(v.string()),
  email: v.optional(v.string()),
});

const passwordAccountValidator = v.object({
  userDjangoId: v.number(),
  email: v.string(),
  passwordHash: v.string(),
});

const categoryValidator = v.object({
  djangoId: v.number(),
  name: v.string(),
  description: v.optional(v.string()),
  order: v.number(),
  goalSetsPerWeek: v.number(),
  createdAt: v.number(),
  createdByUserDjangoId: v.optional(v.number()),
});

const muscleGroupValidator = v.object({
  djangoId: v.number(),
  name: v.string(),
  description: v.optional(v.string()),
  categoryDjangoId: v.optional(v.number()),
  createdAt: v.number(),
  createdByUserDjangoId: v.optional(v.number()),
});

const exerciseValidator = v.object({
  djangoId: v.number(),
  name: v.string(),
  description: v.optional(v.string()),
  exerciseType: exerciseTypeValidator,
  isArchived: v.boolean(),
  createdAt: v.number(),
  createdByUserDjangoId: v.optional(v.number()),
  updatedAt: v.number(),
  updatedByUserDjangoId: v.optional(v.number()),
});

const activationValidator = v.object({
  djangoId: v.number(),
  exerciseDjangoId: v.number(),
  muscleGroupDjangoId: v.number(),
  activationPercent: v.optional(v.number()),
  createdAt: v.number(),
  createdByUserDjangoId: v.optional(v.number()),
});

const profileValidator = v.object({
  djangoId: v.number(),
  userDjangoId: v.number(),
  role: profileRoleValidator,
  imageBase64: v.optional(v.string()),
  bio: v.optional(v.string()),
  adminNotes: v.optional(v.string()),
  canManageUsers: v.boolean(),
  canViewAnalytics: v.boolean(),
  canManageContent: v.boolean(),
  promotedByUserDjangoId: v.optional(v.number()),
  promotedAt: v.optional(v.number()),
  createdAt: v.number(),
  updatedAt: v.number(),
});

const profileImageImportValidator = v.object({
  userDjangoId: v.number(),
  storageId: v.id("_storage"),
});

const appUpdateConfigValidator = v.object({
  latestVersion: v.string(),
  minimumSupportedVersion: v.optional(v.string()),
  iosStoreUrl: v.optional(v.string()),
  androidStoreUrl: v.optional(v.string()),
  message: v.string(),
  isActive: v.boolean(),
  createdAt: v.number(),
  updatedAt: v.number(),
});

const userGoalValidator = v.object({
  djangoId: v.number(),
  userDjangoId: v.number(),
  isActive: v.boolean(),
  goalType: goalTypeValidator,
  targetValue: v.number(),
  categoryDjangoId: v.optional(v.number()),
  exerciseDjangoId: v.optional(v.number()),
  createdAt: v.number(),
  updatedAt: v.number(),
});

const userLegacyGoalValidator = v.object({
  djangoId: v.number(),
  userDjangoId: v.number(),
  categoryDjangoId: v.number(),
  goalSetsPerWeek: v.number(),
  createdAt: v.number(),
  updatedAt: v.number(),
});

const gymSessionValidator = v.object({
  djangoId: v.number(),
  userDjangoId: v.number(),
  status: sessionStatusValidator,
  startedAt: v.number(),
  endedAt: v.optional(v.number()),
  activeTimerStartedAt: v.optional(v.number()),
  title: v.optional(v.string()),
  notes: v.optional(v.string()),
  totalSets: v.optional(v.number()),
  totalVolumeLb: v.optional(v.number()),
  totalDurationMinutes: v.optional(v.number()),
  createdAt: v.number(),
  updatedAt: v.number(),
});

const sessionExerciseValidator = v.object({
  djangoSessionId: v.number(),
  djangoExerciseId: v.number(),
  order: v.number(),
  notes: v.optional(v.string()),
  completedAt: v.optional(v.number()),
  createdAt: v.number(),
  updatedAt: v.number(),
});

const exerciseSetImportValidator = v.object({
  sessionId: v.id("gymSessions"),
  sessionExerciseId: v.id("sessionExercises"),
  order: v.number(),
  startedAt: v.optional(v.number()),
  endedAt: v.optional(v.number()),
  metrics: setMetricsValidator,
  restSeconds: v.optional(v.number()),
  notes: v.optional(v.string()),
  createdAt: v.number(),
  updatedAt: v.number(),
});

export const importCore = internalMutation({
  args: {
    users: v.array(coreUserValidator),
    passwordAccounts: v.array(passwordAccountValidator),
    muscleGroupCategories: v.array(categoryValidator),
    muscleGroups: v.array(muscleGroupValidator),
    exercises: v.array(exerciseValidator),
    exerciseMuscleActivations: v.array(activationValidator),
    profiles: v.array(profileValidator),
    appUpdateConfigs: v.array(appUpdateConfigValidator),
    userGoals: v.array(userGoalValidator),
    userMuscleGoalsLegacy: v.array(userLegacyGoalValidator),
  },
  handler: async (ctx, args) => {
    const userMap: Record<string, Id<"users">> = {};
    const categoryMap: Record<string, Id<"muscleGroupCategories">> = {};
    const muscleGroupMap: Record<string, Id<"muscleGroups">> = {};
    const exerciseMap: Record<string, Id<"exercises">> = {};
    const sourceEmailToUserId: Record<string, Id<"users">> = {};

    let usersInserted = 0;
    let usersReused = 0;
    let passwordAccountsInserted = 0;
    let passwordAccountsUpdated = 0;
    let passwordAccountsSkipped = 0;

    for (const row of args.users) {
      const email = row.email?.trim().toLowerCase();
      let userId: Id<"users"> | undefined;
      if (email && sourceEmailToUserId[email] === undefined) {
        const existing = await ctx.db
          .query("users")
          .withIndex("email", (q) => q.eq("email", email))
          .first();
        if (existing) {
          userId = existing._id;
          usersReused += 1;
        }
      }
      if (!userId) {
        userId = await ctx.db.insert("users", {
          name: row.name,
          email,
        });
        usersInserted += 1;
      }
      if (email && sourceEmailToUserId[email] === undefined) {
        sourceEmailToUserId[email] = userId;
      }
      userMap[String(row.djangoId)] = userId;
    }

    const seenPasswordAccountEmails = new Set<string>();
    for (const row of args.passwordAccounts) {
      const email = row.email.trim().toLowerCase();
      if (!email || seenPasswordAccountEmails.has(email)) {
        passwordAccountsSkipped += 1;
        continue;
      }
      seenPasswordAccountEmails.add(email);

      const userId = userMap[String(row.userDjangoId)];
      if (!userId) {
        passwordAccountsSkipped += 1;
        continue;
      }

      const existing = await ctx.db
        .query("authAccounts")
        .withIndex("providerAndAccountId", (q) =>
          q.eq("provider", "password").eq("providerAccountId", email),
        )
        .unique();

      if (existing) {
        await ctx.db.patch(existing._id, {
          userId,
          secret: row.passwordHash,
        });
        passwordAccountsUpdated += 1;
      } else {
        await ctx.db.insert("authAccounts", {
          userId,
          provider: "password",
          providerAccountId: email,
          secret: row.passwordHash,
        });
        passwordAccountsInserted += 1;
      }
    }

    for (const row of args.muscleGroupCategories) {
      const existing = await ctx.db
        .query("muscleGroupCategories")
        .withIndex("by_name", (q) => q.eq("name", row.name))
        .first();

      const patch = {
        description: row.description,
        order: row.order,
        goalSetsPerWeek: row.goalSetsPerWeek,
        createdAt: row.createdAt,
        createdById:
          row.createdByUserDjangoId !== undefined
            ? userMap[String(row.createdByUserDjangoId)]
            : undefined,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
        categoryMap[String(row.djangoId)] = existing._id;
      } else {
        const id = await ctx.db.insert("muscleGroupCategories", {
          name: row.name,
          ...patch,
        });
        categoryMap[String(row.djangoId)] = id;
      }
    }

    for (const row of args.muscleGroups) {
      const existing = await ctx.db
        .query("muscleGroups")
        .withIndex("by_name", (q) => q.eq("name", row.name))
        .first();

      const patch = {
        description: row.description,
        categoryId:
          row.categoryDjangoId !== undefined
            ? categoryMap[String(row.categoryDjangoId)]
            : undefined,
        createdAt: row.createdAt,
        createdById:
          row.createdByUserDjangoId !== undefined
            ? userMap[String(row.createdByUserDjangoId)]
            : undefined,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
        muscleGroupMap[String(row.djangoId)] = existing._id;
      } else {
        const id = await ctx.db.insert("muscleGroups", {
          name: row.name,
          ...patch,
        });
        muscleGroupMap[String(row.djangoId)] = id;
      }
    }

    for (const row of args.exercises) {
      const existing = await ctx.db
        .query("exercises")
        .withIndex("by_name", (q) => q.eq("name", row.name))
        .first();

      const patch = {
        description: row.description,
        exerciseType: row.exerciseType,
        isArchived: row.isArchived,
        createdAt: row.createdAt,
        createdById:
          row.createdByUserDjangoId !== undefined
            ? userMap[String(row.createdByUserDjangoId)]
            : undefined,
        updatedAt: row.updatedAt,
        updatedById:
          row.updatedByUserDjangoId !== undefined
            ? userMap[String(row.updatedByUserDjangoId)]
            : undefined,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
        exerciseMap[String(row.djangoId)] = existing._id;
      } else {
        const id = await ctx.db.insert("exercises", {
          name: row.name,
          ...patch,
        });
        exerciseMap[String(row.djangoId)] = id;
      }
    }

    for (const row of args.exerciseMuscleActivations) {
      const exerciseId = exerciseMap[String(row.exerciseDjangoId)];
      const muscleGroupId = muscleGroupMap[String(row.muscleGroupDjangoId)];
      if (!exerciseId || !muscleGroupId) {
        continue;
      }

      const existing = await ctx.db
        .query("exerciseMuscleActivations")
        .withIndex("by_exercise_muscle_group", (q) =>
          q.eq("exerciseId", exerciseId).eq("muscleGroupId", muscleGroupId),
        )
        .first();

      const patch = {
        activationPercent: row.activationPercent,
        createdAt: row.createdAt,
        createdById:
          row.createdByUserDjangoId !== undefined
            ? userMap[String(row.createdByUserDjangoId)]
            : undefined,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
      } else {
        await ctx.db.insert("exerciseMuscleActivations", {
          exerciseId,
          muscleGroupId,
          ...patch,
        });
      }
    }

    for (const row of args.profiles) {
      const userId = userMap[String(row.userDjangoId)];
      if (!userId) {
        continue;
      }

      const existing = await ctx.db
        .query("profiles")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .first();

      const patch = {
        role: row.role,
        bio: row.bio,
        adminNotes: row.adminNotes,
        canManageUsers: row.canManageUsers,
        canViewAnalytics: row.canViewAnalytics,
        canManageContent: row.canManageContent,
        promotedByUserId:
          row.promotedByUserDjangoId !== undefined
            ? userMap[String(row.promotedByUserDjangoId)]
            : undefined,
        promotedAt: row.promotedAt,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
      } else {
        await ctx.db.insert("profiles", {
          userId,
          ...patch,
        });
      }
    }

    for (const row of args.appUpdateConfigs) {
      const existingByTimestamp = await ctx.db
        .query("appUpdateConfigs")
        .withIndex("by_updated_at", (q) => q.eq("updatedAt", row.updatedAt))
        .collect();

      const exact = existingByTimestamp.find(
        (doc) =>
          doc.latestVersion === row.latestVersion &&
          doc.message === row.message &&
          doc.isActive === row.isActive,
      );

      if (exact) {
        await ctx.db.patch(exact._id, {
          minimumSupportedVersion: row.minimumSupportedVersion,
          iosStoreUrl: row.iosStoreUrl,
          androidStoreUrl: row.androidStoreUrl,
          createdAt: row.createdAt,
        });
      } else {
        await ctx.db.insert("appUpdateConfigs", row);
      }
    }

    for (const row of args.userGoals) {
      const userId = userMap[String(row.userDjangoId)];
      if (!userId) {
        continue;
      }
      const categoryId =
        row.categoryDjangoId !== undefined
          ? categoryMap[String(row.categoryDjangoId)]
          : undefined;
      const exerciseId =
        row.exerciseDjangoId !== undefined
          ? exerciseMap[String(row.exerciseDjangoId)]
          : undefined;

      const existing = await ctx.db
        .query("userGoals")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .filter((q) =>
          q.and(
            q.eq(q.field("goalType"), row.goalType),
            q.eq(q.field("categoryId"), categoryId),
            q.eq(q.field("exerciseId"), exerciseId),
          ),
        )
        .first();

      const patch = {
        isActive: row.isActive,
        targetValue: row.targetValue,
        categoryId,
        exerciseId,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
      } else {
        await ctx.db.insert("userGoals", {
          userId,
          goalType: row.goalType,
          ...patch,
        });
      }
    }

    for (const row of args.userMuscleGoalsLegacy) {
      const userId = userMap[String(row.userDjangoId)];
      const categoryId = categoryMap[String(row.categoryDjangoId)];
      if (!userId || !categoryId) {
        continue;
      }

      const existing = await ctx.db
        .query("userMuscleGoalsLegacy")
        .withIndex("by_user_category", (q) =>
          q.eq("userId", userId).eq("categoryId", categoryId),
        )
        .first();

      const patch = {
        goalSetsPerWeek: row.goalSetsPerWeek,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
      } else {
        await ctx.db.insert("userMuscleGoalsLegacy", {
          userId,
          categoryId,
          ...patch,
        });
      }
    }

    return {
      userMap,
      categoryMap,
      muscleGroupMap,
      exerciseMap,
      usersInserted,
      usersReused,
      passwordAccountsInserted,
      passwordAccountsUpdated,
      passwordAccountsSkipped,
      counts: {
        passwordAccounts: args.passwordAccounts.length,
        muscleGroupCategories: args.muscleGroupCategories.length,
        muscleGroups: args.muscleGroups.length,
        exercises: args.exercises.length,
        exerciseMuscleActivations: args.exerciseMuscleActivations.length,
        profiles: args.profiles.length,
        appUpdateConfigs: args.appUpdateConfigs.length,
        userGoals: args.userGoals.length,
        userMuscleGoalsLegacy: args.userMuscleGoalsLegacy.length,
      },
    };
  },
});

export const importWorkoutParents = internalMutation({
  args: {
    gymSessions: v.array(gymSessionValidator),
    sessionExercises: v.array(sessionExerciseValidator),
    userMap: v.record(v.string(), v.id("users")),
    exerciseMap: v.record(v.string(), v.id("exercises")),
  },
  handler: async (ctx, args) => {
    const sessionMap: Record<string, Id<"gymSessions">> = {};
    const sessionExerciseMap: Record<string, Id<"sessionExercises">> = {};
    const sessionExerciseMappings: Array<{
      key: string;
      id: Id<"sessionExercises">;
    }> = [];

    let skippedSessions = 0;
    let skippedSessionExercises = 0;

    for (const row of args.gymSessions) {
      const userId = args.userMap[String(row.userDjangoId)];
      if (!userId) {
        skippedSessions += 1;
        continue;
      }

      const existingCandidates = await ctx.db
        .query("gymSessions")
        .withIndex("by_user_started_at", (q) =>
          q.eq("userId", userId).eq("startedAt", row.startedAt),
        )
        .collect();
      const existing = existingCandidates.find(
        (doc) =>
          doc.status === row.status &&
          doc.endedAt === row.endedAt &&
          doc.activeTimerStartedAt === row.activeTimerStartedAt &&
          doc.createdAt === row.createdAt &&
          doc.updatedAt === row.updatedAt,
      );

      const patch = {
        status: row.status,
        endedAt: row.endedAt,
        activeTimerStartedAt: row.activeTimerStartedAt,
        title: row.title,
        notes: row.notes,
        totalSets: row.totalSets,
        totalVolumeLb: row.totalVolumeLb,
        totalDurationMinutes: row.totalDurationMinutes,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
        sessionMap[String(row.djangoId)] = existing._id;
      } else {
        const id = await ctx.db.insert("gymSessions", {
          userId,
          startedAt: row.startedAt,
          ...patch,
        });
        sessionMap[String(row.djangoId)] = id;
      }
    }

    for (const row of args.sessionExercises) {
      const sessionId = sessionMap[String(row.djangoSessionId)];
      const exerciseId = args.exerciseMap[String(row.djangoExerciseId)];

      if (!sessionId || !exerciseId) {
        skippedSessionExercises += 1;
        continue;
      }

      const existing = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session_exercise", (q) =>
          q.eq("sessionId", sessionId).eq("exerciseId", exerciseId),
        )
        .first();

      const patch = {
        order: row.order,
        notes: row.notes,
        completedAt: row.completedAt,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
        const key = `${row.djangoSessionId}:${row.djangoExerciseId}`;
        sessionExerciseMap[key] = existing._id;
        sessionExerciseMappings.push({ key, id: existing._id });
      } else {
        const id = await ctx.db.insert("sessionExercises", {
          sessionId,
          exerciseId,
          ...patch,
        });
        const key = `${row.djangoSessionId}:${row.djangoExerciseId}`;
        sessionExerciseMap[key] = id;
        sessionExerciseMappings.push({ key, id });
      }
    }

    return {
      sessionMap,
      sessionExerciseMappings,
      skippedSessions,
      skippedSessionExercises,
      importedSessions: Object.keys(sessionMap).length,
      importedSessionExercises: Object.keys(sessionExerciseMap).length,
    };
  },
});

export const generateMigrationUploadUrl = internalMutation({
  args: {},
  handler: async (ctx) => {
    return await ctx.storage.generateUploadUrl();
  },
});

export const listProfileImagesForCompression = internalQuery({
  args: { limit: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const profiles =
      args.limit !== undefined
        ? await ctx.db
            .query("profiles")
            .order("desc")
            .take(Math.max(1, Math.min(args.limit, 2000)))
        : await ctx.db.query("profiles").order("desc").collect();

    const rows = await Promise.all(
      profiles.map(async (profile) => {
        if (!profile.imageStorageId) {
          return null;
        }

        const user = await ctx.db.get(profile.userId);
        return {
          profileId: profile._id,
          userId: profile.userId,
          storageId: profile.imageStorageId,
          userEmail: user?.email ?? null,
          updatedAt: profile.updatedAt,
        };
      }),
    );

    return rows.filter((row): row is NonNullable<typeof row> => row !== null);
  },
});

export const getStorageUrlForCompression = internalQuery({
  args: {
    storageId: v.id("_storage"),
  },
  handler: async (ctx, args) => {
    return await ctx.storage.getUrl(args.storageId);
  },
});

export const replaceProfileImageForCompression = internalMutation({
  args: {
    profileId: v.id("profiles"),
    oldStorageId: v.id("_storage"),
    newStorageId: v.id("_storage"),
  },
  handler: async (ctx, args) => {
    if (args.oldStorageId === args.newStorageId) {
      return { updated: false, reason: "NO_OP" as const };
    }

    const profile = await ctx.db.get(args.profileId);
    if (!profile) {
      try {
        await ctx.storage.delete(args.newStorageId);
      } catch {
        // Ignore cleanup errors.
      }
      return { updated: false, reason: "PROFILE_NOT_FOUND" as const };
    }

    if (!profile.imageStorageId) {
      try {
        await ctx.storage.delete(args.newStorageId);
      } catch {
        // Ignore cleanup errors.
      }
      return { updated: false, reason: "PROFILE_IMAGE_NOT_SET" as const };
    }

    if (profile.imageStorageId !== args.oldStorageId) {
      try {
        await ctx.storage.delete(args.newStorageId);
      } catch {
        // Ignore cleanup errors.
      }
      return {
        updated: false,
        reason: "PROFILE_IMAGE_CHANGED" as const,
        currentStorageId: profile.imageStorageId,
      };
    }

    await ctx.db.patch(profile._id, {
      imageStorageId: args.newStorageId,
      updatedAt: Date.now(),
    });

    try {
      await ctx.storage.delete(args.oldStorageId);
    } catch {
      // Continue if old image is already gone.
    }

    return { updated: true };
  },
});

export const importProfileImagesChunk = internalMutation({
  args: {
    rows: v.array(profileImageImportValidator),
    userMap: v.record(v.string(), v.id("users")),
  },
  handler: async (ctx, args) => {
    let imported = 0;
    let skipped = 0;

    for (const row of args.rows) {
      const userId = args.userMap[String(row.userDjangoId)];
      if (!userId) {
        skipped += 1;
        continue;
      }

      const existingProfile = await ctx.db
        .query("profiles")
        .withIndex("by_user", (q) => q.eq("userId", userId))
        .first();
      if (!existingProfile) {
        skipped += 1;
        continue;
      }

      if (
        existingProfile.imageStorageId &&
        existingProfile.imageStorageId !== row.storageId
      ) {
        try {
          await ctx.storage.delete(existingProfile.imageStorageId);
        } catch {
          // Continue if old image is already missing.
        }
      }

      await ctx.db.patch(existingProfile._id, {
        imageStorageId: row.storageId,
        updatedAt: Date.now(),
      });

      imported += 1;
    }

    return { imported, skipped, processed: args.rows.length };
  },
});

export const importExerciseSetsChunk = internalMutation({
  args: {
    rows: v.array(exerciseSetImportValidator),
  },
  handler: async (ctx, args) => {
    let inserted = 0;
    let updated = 0;

    for (const row of args.rows) {
      const existing = await ctx.db
        .query("exerciseSets")
        .withIndex("by_session_exercise_order", (q) =>
          q.eq("sessionExerciseId", row.sessionExerciseId).eq("order", row.order),
        )
        .first();

      const patch = {
        sessionId: row.sessionId,
        startedAt: row.startedAt,
        endedAt: row.endedAt,
        metrics: row.metrics,
        restSeconds: row.restSeconds,
        notes: row.notes,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      };

      if (existing) {
        await ctx.db.patch(existing._id, patch);
        updated += 1;
      } else {
        await ctx.db.insert("exerciseSets", {
          sessionId: row.sessionId,
          sessionExerciseId: row.sessionExerciseId,
          order: row.order,
          startedAt: row.startedAt,
          endedAt: row.endedAt,
          metrics: row.metrics,
          restSeconds: row.restSeconds,
          notes: row.notes,
          createdAt: row.createdAt,
          updatedAt: row.updatedAt,
        });
        inserted += 1;
      }
    }

    return { inserted, updated, processed: args.rows.length };
  },
});

export const getCounts = internalQuery({
  args: {},
  handler: async (ctx) => {
    const authAccounts = await ctx.db.query("authAccounts").collect();
    const tableCounts = {
      users: (await ctx.db.query("users").collect()).length,
      authAccounts: authAccounts.length,
      passwordAuthAccounts: authAccounts.filter(
        (account) => account.provider === "password",
      ).length,
      muscleGroupCategories: (await ctx.db.query("muscleGroupCategories").collect())
        .length,
      muscleGroups: (await ctx.db.query("muscleGroups").collect()).length,
      exercises: (await ctx.db.query("exercises").collect()).length,
      exerciseMuscleActivations: (
        await ctx.db.query("exerciseMuscleActivations").collect()
      ).length,
      profiles: (await ctx.db.query("profiles").collect()).length,
      appUpdateConfigs: (await ctx.db.query("appUpdateConfigs").collect()).length,
      userGoals: (await ctx.db.query("userGoals").collect()).length,
      userMuscleGoalsLegacy: (
        await ctx.db.query("userMuscleGoalsLegacy").collect()
      ).length,
      gymSessions: (await ctx.db.query("gymSessions").collect()).length,
      sessionExercises: (await ctx.db.query("sessionExercises").collect()).length,
      exerciseSets: (await ctx.db.query("exerciseSets").collect()).length,
    };
    return tableCounts;
  },
});

export const getPasswordAccountEmails = internalQuery({
  args: {},
  handler: async (ctx) => {
    const passwordAccounts = await ctx.db
      .query("authAccounts")
      .withIndex("providerAndAccountId", (q) => q.eq("provider", "password"))
      .collect();
    return passwordAccounts
      .map((account) => ({
        providerAccountId: account.providerAccountId,
        userId: account.userId,
      }))
      .sort((a, b) => a.providerAccountId.localeCompare(b.providerAccountId));
  },
});

export const wipeDomainData = internalMutation({
  args: {},
  handler: async (ctx) => {
    const deleteAll = async <
      T extends
        | "exerciseSets"
        | "sessionExercises"
        | "gymSessions"
        | "userMuscleGoalsLegacy"
        | "userGoals"
        | "appUpdateConfigs"
        | "profiles"
        | "exerciseMuscleActivations"
        | "exercises"
        | "muscleGroups"
        | "muscleGroupCategories",
    >(
      table: T,
    ) => {
      const docs = await ctx.db.query(table).collect();
      for (const doc of docs) {
        await ctx.db.delete(doc._id);
      }
      return docs.length;
    };

    return {
      exerciseSets: await deleteAll("exerciseSets"),
      sessionExercises: await deleteAll("sessionExercises"),
      gymSessions: await deleteAll("gymSessions"),
      userMuscleGoalsLegacy: await deleteAll("userMuscleGoalsLegacy"),
      userGoals: await deleteAll("userGoals"),
      appUpdateConfigs: await deleteAll("appUpdateConfigs"),
      profiles: await deleteAll("profiles"),
      exerciseMuscleActivations: await deleteAll("exerciseMuscleActivations"),
      exercises: await deleteAll("exercises"),
      muscleGroups: await deleteAll("muscleGroups"),
      muscleGroupCategories: await deleteAll("muscleGroupCategories"),
    };
  },
});

export const wipeTableChunk = internalMutation({
  args: {
    table: clearableTableValidator,
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const limit = args.limit ?? 500;
    const docs = await ctx.db.query(args.table).take(limit);
    for (const doc of docs) {
      await ctx.db.delete(doc._id);
    }
    return {
      table: args.table,
      deleted: docs.length,
      done: docs.length < limit,
    };
  },
});

export const wipeUserDomainData = internalMutation({
  args: {
    email: v.string(),
  },
  handler: async (ctx, args) => {
    const normalizedEmail = args.email.trim().toLowerCase();
    if (!normalizedEmail) {
      return {
        userFound: false,
        email: normalizedEmail,
        profilesDeleted: 0,
        userGoalsDeleted: 0,
        userMuscleGoalsLegacyDeleted: 0,
        gymSessionsDeleted: 0,
        sessionExercisesDeleted: 0,
        exerciseSetsDeleted: 0,
      };
    }

    const user = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", normalizedEmail))
      .first();

    if (!user) {
      return {
        userFound: false,
        email: normalizedEmail,
        profilesDeleted: 0,
        userGoalsDeleted: 0,
        userMuscleGoalsLegacyDeleted: 0,
        gymSessionsDeleted: 0,
        sessionExercisesDeleted: 0,
        exerciseSetsDeleted: 0,
      };
    }

    let profilesDeleted = 0;
    let userGoalsDeleted = 0;
    let userMuscleGoalsLegacyDeleted = 0;
    let gymSessionsDeleted = 0;
    let sessionExercisesDeleted = 0;
    let exerciseSetsDeleted = 0;

    const profiles = await ctx.db
      .query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    for (const profile of profiles) {
      if (profile.imageStorageId) {
        try {
          await ctx.storage.delete(profile.imageStorageId);
        } catch {
          // Ignore missing storage blobs.
        }
      }
      await ctx.db.delete(profile._id);
      profilesDeleted += 1;
    }

    const userGoals = await ctx.db
      .query("userGoals")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    for (const goal of userGoals) {
      await ctx.db.delete(goal._id);
      userGoalsDeleted += 1;
    }

    const legacyGoals = await ctx.db
      .query("userMuscleGoalsLegacy")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    for (const goal of legacyGoals) {
      await ctx.db.delete(goal._id);
      userMuscleGoalsLegacyDeleted += 1;
    }

    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_started_at", (q) => q.eq("userId", user._id))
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
        const sets = await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise", (q) =>
            q.eq("sessionExerciseId", sessionExercise._id),
          )
          .collect();
        for (const set of sets) {
          await ctx.db.delete(set._id);
          exerciseSetsDeleted += 1;
        }

        await ctx.db.delete(sessionExercise._id);
        sessionExercisesDeleted += 1;
      }

      await ctx.db.delete(session._id);
      gymSessionsDeleted += 1;
    }

    return {
      userFound: true,
      email: normalizedEmail,
      userId: user._id,
      profilesDeleted,
      userGoalsDeleted,
      userMuscleGoalsLegacyDeleted,
      gymSessionsDeleted,
      sessionExercisesDeleted,
      exerciseSetsDeleted,
    };
  },
});

export const getUserDomainCountsByEmail = internalQuery({
  args: {
    email: v.string(),
  },
  handler: async (ctx, args) => {
    const normalizedEmail = args.email.trim().toLowerCase();
    const user = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", normalizedEmail))
      .first();

    if (!user) {
      return {
        found: false,
        email: normalizedEmail,
      };
    }

    const profiles = await ctx.db
      .query("profiles")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    const userGoals = await ctx.db
      .query("userGoals")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    const legacyGoals = await ctx.db
      .query("userMuscleGoalsLegacy")
      .withIndex("by_user", (q) => q.eq("userId", user._id))
      .collect();
    const sessions = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_started_at", (q) => q.eq("userId", user._id))
      .collect();

    let sessionExercisesCount = 0;
    let exerciseSetsCount = 0;
    for (const session of sessions) {
      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session", (q) => q.eq("sessionId", session._id))
        .collect();
      sessionExercisesCount += sessionExercises.length;

      for (const sessionExercise of sessionExercises) {
        const sets = await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise", (q) =>
            q.eq("sessionExerciseId", sessionExercise._id),
          )
          .collect();
        exerciseSetsCount += sets.length;
      }
    }

    return {
      found: true,
      email: normalizedEmail,
      userId: user._id,
      profileCount: profiles.length,
      userGoalCount: userGoals.length,
      userMuscleGoalLegacyCount: legacyGoals.length,
      sessionCount: sessions.length,
      sessionExerciseCount: sessionExercisesCount,
      exerciseSetCount: exerciseSetsCount,
    };
  },
});

export const cleanupUnreferencedUsers = internalMutation({
  args: {},
  handler: async (ctx) => {
    const users = await ctx.db.query("users").collect();
    let deleted = 0;

    for (const user of users) {
      const hasAuthAccount = await ctx.db
        .query("authAccounts")
        .withIndex("userIdAndProvider", (q) => q.eq("userId", user._id))
        .first();
      if (hasAuthAccount) {
        continue;
      }

      const hasAuthSession = await ctx.db
        .query("authSessions")
        .withIndex("userId", (q) => q.eq("userId", user._id))
        .first();
      if (hasAuthSession) {
        continue;
      }

      const hasProfile = await ctx.db
        .query("profiles")
        .withIndex("by_user", (q) => q.eq("userId", user._id))
        .first();
      if (hasProfile) {
        continue;
      }

      const hasGymSession = await ctx.db
        .query("gymSessions")
        .withIndex("by_user_started_at", (q) => q.eq("userId", user._id))
        .first();
      if (hasGymSession) {
        continue;
      }

      const hasUserGoal = await ctx.db
        .query("userGoals")
        .withIndex("by_user_active", (q) => q.eq("userId", user._id))
        .first();
      if (hasUserGoal) {
        continue;
      }

      const hasLegacyGoal = await ctx.db
        .query("userMuscleGoalsLegacy")
        .withIndex("by_user", (q) => q.eq("userId", user._id))
        .first();
      if (hasLegacyGoal) {
        continue;
      }

      await ctx.db.delete(user._id);
      deleted += 1;
    }

    return { scanned: users.length, deleted };
  },
});

function normalizeMergeEmail(email: string): string {
  return email.trim().toLowerCase();
}

function profileRoleRank(role: "user" | "admin" | "super_admin"): number {
  if (role === "super_admin") return 3;
  if (role === "admin") return 2;
  return 1;
}

function userGoalMergeKey(goal: {
  goalType: string;
  categoryId?: Id<"muscleGroupCategories">;
  exerciseId?: Id<"exercises">;
  isActive: boolean;
}) {
  return [
    goal.goalType,
    goal.categoryId ?? "none",
    goal.exerciseId ?? "none",
    goal.isActive ? "1" : "0",
  ].join("|");
}

async function findUsersByEmailNormalized(ctx: any, email: string) {
  const normalized = normalizeMergeEmail(email);
  const users = await ctx.db.query("users").collect();
  return users.filter(
    (user: { email?: string }) =>
      typeof user.email === "string" &&
      normalizeMergeEmail(user.email) === normalized,
  );
}

export const mergeUsersByEmail = internalMutation({
  args: {
    targetEmail: v.string(),
    sourceEmail: v.string(),
    dryRun: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const dryRun = args.dryRun ?? true;
    const targetEmail = normalizeMergeEmail(args.targetEmail);
    const sourceEmail = normalizeMergeEmail(args.sourceEmail);

    if (!targetEmail || !sourceEmail) {
      throw new Error("Both targetEmail and sourceEmail are required.");
    }
    if (targetEmail === sourceEmail) {
      throw new Error("targetEmail and sourceEmail must be different.");
    }

    const [targetMatches, sourceMatches] = await Promise.all([
      findUsersByEmailNormalized(ctx, targetEmail),
      findUsersByEmailNormalized(ctx, sourceEmail),
    ]);

    if (targetMatches.length !== 1) {
      throw new Error(
        `Expected exactly one target user for ${targetEmail}, found ${targetMatches.length}.`,
      );
    }
    if (sourceMatches.length !== 1) {
      throw new Error(
        `Expected exactly one source user for ${sourceEmail}, found ${sourceMatches.length}.`,
      );
    }

    const targetUser = targetMatches[0];
    const sourceUser = sourceMatches[0];

    if (targetUser._id === sourceUser._id) {
      return {
        dryRun,
        merged: false,
        reason: "TARGET_AND_SOURCE_RESOLVE_TO_SAME_USER",
        targetUserId: targetUser._id,
      };
    }

    const now = Date.now();
    const summary = {
      sessionsMoved: 0,
      goalsMoved: 0,
      goalsMerged: 0,
      goalsDeleted: 0,
      legacyGoalsMoved: 0,
      legacyGoalsMerged: 0,
      legacyGoalsDeleted: 0,
      authAccountsMoved: 0,
      authAccountsDeleted: 0,
      authSessionsMoved: 0,
      profilesMoved: 0,
      profilesMerged: 0,
      profilesDeleted: 0,
      userBlocksMoved: 0,
      userBlocksDeleted: 0,
      promotedByReferencesMoved: 0,
      sourceUserDeleted: false,
    };

    const [
      sourceSessions,
      targetGoalsAll,
      sourceGoals,
      targetLegacyGoalsAll,
      sourceLegacyGoals,
      sourceAuthAccounts,
      sourceAuthSessions,
      targetProfiles,
      sourceProfiles,
      blocksBySource,
      blocksTargetingSource,
      profilesPromotedBySource,
    ] = await Promise.all([
      ctx.db
        .query("gymSessions")
        .withIndex("by_user_started_at", (q: any) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("userGoals")
        .withIndex("by_user", (q: any) => q.eq("userId", targetUser._id))
        .collect(),
      ctx.db
        .query("userGoals")
        .withIndex("by_user", (q: any) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("userMuscleGoalsLegacy")
        .withIndex("by_user", (q: any) => q.eq("userId", targetUser._id))
        .collect(),
      ctx.db
        .query("userMuscleGoalsLegacy")
        .withIndex("by_user", (q: any) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("authAccounts")
        .withIndex("userIdAndProvider", (q: any) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("authSessions")
        .withIndex("userId", (q: any) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("profiles")
        .withIndex("by_user", (q: any) => q.eq("userId", targetUser._id))
        .collect(),
      ctx.db
        .query("profiles")
        .withIndex("by_user", (q: any) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("userBlocks")
        .withIndex("by_user", (q: any) => q.eq("userId", sourceUser._id))
        .collect(),
      ctx.db
        .query("userBlocks")
        .withIndex("by_blocked", (q: any) => q.eq("blockedUserId", sourceUser._id))
        .collect(),
      ctx.db
        .query("profiles")
        .withIndex("by_promoted_by_user", (q: any) =>
          q.eq("promotedByUserId", sourceUser._id),
        )
        .collect(),
    ]);

    for (const session of sourceSessions) {
      summary.sessionsMoved += 1;
      if (!dryRun) {
        await ctx.db.patch(session._id, {
          userId: targetUser._id,
          updatedAt: Math.max(session.updatedAt, now),
        });
      }
    }

    const targetGoalsByKey = new Map<string, (typeof targetGoalsAll)[number]>();
    for (const goal of targetGoalsAll) {
      const key = userGoalMergeKey(goal);
      const existing = targetGoalsByKey.get(key);
      if (!existing || goal.updatedAt > existing.updatedAt) {
        targetGoalsByKey.set(key, goal);
      }
    }

    for (const sourceGoal of sourceGoals) {
      const key = userGoalMergeKey(sourceGoal);
      const existingTargetGoal = targetGoalsByKey.get(key);

      if (!existingTargetGoal) {
        summary.goalsMoved += 1;
        if (!dryRun) {
          await ctx.db.patch(sourceGoal._id, {
            userId: targetUser._id,
            updatedAt: Math.max(sourceGoal.updatedAt, now),
          });
        }
        targetGoalsByKey.set(key, sourceGoal);
        continue;
      }

      summary.goalsMerged += 1;
      summary.goalsDeleted += 1;
      if (!dryRun) {
        if (sourceGoal.updatedAt > existingTargetGoal.updatedAt) {
          await ctx.db.patch(existingTargetGoal._id, {
            targetValue: sourceGoal.targetValue,
            isActive: sourceGoal.isActive,
            updatedAt: Math.max(sourceGoal.updatedAt, now),
          });
        }
        await ctx.db.delete(sourceGoal._id);
      }
    }

    const targetLegacyByCategory = new Map<
      string,
      (typeof targetLegacyGoalsAll)[number]
    >();
    for (const goal of targetLegacyGoalsAll) {
      targetLegacyByCategory.set(String(goal.categoryId), goal);
    }

    for (const sourceLegacyGoal of sourceLegacyGoals) {
      const key = String(sourceLegacyGoal.categoryId);
      const existingTargetLegacyGoal = targetLegacyByCategory.get(key);

      if (!existingTargetLegacyGoal) {
        summary.legacyGoalsMoved += 1;
        if (!dryRun) {
          await ctx.db.patch(sourceLegacyGoal._id, {
            userId: targetUser._id,
            updatedAt: Math.max(sourceLegacyGoal.updatedAt, now),
          });
        }
        targetLegacyByCategory.set(key, sourceLegacyGoal);
        continue;
      }

      summary.legacyGoalsMerged += 1;
      summary.legacyGoalsDeleted += 1;
      if (!dryRun) {
        if (sourceLegacyGoal.updatedAt > existingTargetLegacyGoal.updatedAt) {
          await ctx.db.patch(existingTargetLegacyGoal._id, {
            goalSetsPerWeek: sourceLegacyGoal.goalSetsPerWeek,
            updatedAt: Math.max(sourceLegacyGoal.updatedAt, now),
          });
        }
        await ctx.db.delete(sourceLegacyGoal._id);
      }
    }

    for (const authAccount of sourceAuthAccounts) {
      const sameProviderAccounts = await ctx.db
        .query("authAccounts")
        .withIndex("providerAndAccountId", (q: any) =>
          q
            .eq("provider", authAccount.provider)
            .eq("providerAccountId", authAccount.providerAccountId),
        )
        .collect();
      const conflictOnTarget = sameProviderAccounts.find(
        (candidate: typeof authAccount) =>
          candidate.userId === targetUser._id && candidate._id !== authAccount._id,
      );

      if (conflictOnTarget) {
        summary.authAccountsDeleted += 1;
        if (!dryRun) {
          await ctx.db.delete(authAccount._id);
        }
        continue;
      }

      summary.authAccountsMoved += 1;
      if (!dryRun) {
        await ctx.db.patch(authAccount._id, { userId: targetUser._id });
      }
    }

    for (const authSession of sourceAuthSessions) {
      summary.authSessionsMoved += 1;
      if (!dryRun) {
        await ctx.db.patch(authSession._id, { userId: targetUser._id });
      }
    }

    const targetProfile = [...targetProfiles].sort(
      (a, b) => b.updatedAt - a.updatedAt,
    )[0];
    const sourceProfile = [...sourceProfiles].sort(
      (a, b) => b.updatedAt - a.updatedAt,
    )[0];

    if (sourceProfile && !targetProfile) {
      summary.profilesMoved += 1;
      if (!dryRun) {
        await ctx.db.patch(sourceProfile._id, {
          userId: targetUser._id,
          updatedAt: Math.max(sourceProfile.updatedAt, now),
        });
      }

      const extraSourceProfiles = sourceProfiles.filter(
        (profile) => profile._id !== sourceProfile._id,
      );
      summary.profilesDeleted += extraSourceProfiles.length;
      if (!dryRun) {
        for (const extraSourceProfile of extraSourceProfiles) {
          await ctx.db.delete(extraSourceProfile._id);
        }
      }
    } else if (sourceProfile && targetProfile) {
      summary.profilesMerged += 1;
      summary.profilesDeleted += sourceProfiles.length;
      const sourcePromotedBy =
        sourceProfile.promotedByUserId === sourceUser._id
          ? targetUser._id
          : sourceProfile.promotedByUserId;
      const mergedRole =
        profileRoleRank(sourceProfile.role) > profileRoleRank(targetProfile.role)
          ? sourceProfile.role
          : targetProfile.role;

      if (!dryRun) {
        await ctx.db.patch(targetProfile._id, {
          role: mergedRole,
          imageStorageId: targetProfile.imageStorageId ?? sourceProfile.imageStorageId,
          bio: targetProfile.bio ?? sourceProfile.bio,
          adminNotes: targetProfile.adminNotes ?? sourceProfile.adminNotes,
          canManageUsers:
            targetProfile.canManageUsers || sourceProfile.canManageUsers,
          canViewAnalytics:
            targetProfile.canViewAnalytics || sourceProfile.canViewAnalytics,
          canManageContent:
            targetProfile.canManageContent || sourceProfile.canManageContent,
          promotedByUserId: targetProfile.promotedByUserId ?? sourcePromotedBy,
          promotedAt: targetProfile.promotedAt ?? sourceProfile.promotedAt,
          updatedAt: Math.max(targetProfile.updatedAt, sourceProfile.updatedAt, now),
        });

        for (const sourceProfileRow of sourceProfiles) {
          await ctx.db.delete(sourceProfileRow._id);
        }
      }
    }

    for (const profile of profilesPromotedBySource) {
      if (profile.userId === sourceUser._id) {
        continue;
      }
      summary.promotedByReferencesMoved += 1;
      if (!dryRun) {
        await ctx.db.patch(profile._id, {
          promotedByUserId: targetUser._id,
          updatedAt: Math.max(profile.updatedAt, now),
        });
      }
    }

    const blockRecords = [
      ...blocksBySource,
      ...blocksTargetingSource.filter(
        (block) => !blocksBySource.some((ownBlock) => ownBlock._id === block._id),
      ),
    ];

    for (const block of blockRecords) {
      const nextUserId =
        block.userId === sourceUser._id ? targetUser._id : block.userId;
      const nextBlockedUserId =
        block.blockedUserId === sourceUser._id
          ? targetUser._id
          : block.blockedUserId;

      if (nextUserId === nextBlockedUserId) {
        summary.userBlocksDeleted += 1;
        if (!dryRun) {
          await ctx.db.delete(block._id);
        }
        continue;
      }

      const existing = await ctx.db
        .query("userBlocks")
        .withIndex("by_user_blocked", (q: any) =>
          q.eq("userId", nextUserId).eq("blockedUserId", nextBlockedUserId),
        )
        .first();

      if (existing && existing._id !== block._id) {
        summary.userBlocksDeleted += 1;
        if (!dryRun) {
          await ctx.db.delete(block._id);
        }
        continue;
      }

      if (block.userId !== nextUserId || block.blockedUserId !== nextBlockedUserId) {
        summary.userBlocksMoved += 1;
        if (!dryRun) {
          await ctx.db.patch(block._id, {
            userId: nextUserId,
            blockedUserId: nextBlockedUserId,
          });
        }
      }
    }

    if (!dryRun) {
      const mergedName = targetUser.name?.trim()
        ? targetUser.name
        : sourceUser.name;
      const mergedImage = targetUser.image ?? sourceUser.image;
      const mergedEmailVerificationTime = Math.max(
        targetUser.emailVerificationTime ?? 0,
        sourceUser.emailVerificationTime ?? 0,
      );
      const mergedPhone = targetUser.phone ?? sourceUser.phone;
      const mergedPhoneVerificationTime = Math.max(
        targetUser.phoneVerificationTime ?? 0,
        sourceUser.phoneVerificationTime ?? 0,
      );

      await ctx.db.patch(targetUser._id, {
        email: targetEmail,
        name: mergedName,
        image: mergedImage,
        phone: mergedPhone,
        ...(mergedEmailVerificationTime > 0
          ? { emailVerificationTime: mergedEmailVerificationTime }
          : {}),
        ...(mergedPhoneVerificationTime > 0
          ? { phoneVerificationTime: mergedPhoneVerificationTime }
          : {}),
      });

      await ctx.db.delete(sourceUser._id);
      summary.sourceUserDeleted = true;
    }

    return {
      dryRun,
      merged: !dryRun,
      targetUserId: targetUser._id,
      sourceUserId: sourceUser._id,
      targetEmail,
      sourceEmail,
      summary,
    };
  },
});
