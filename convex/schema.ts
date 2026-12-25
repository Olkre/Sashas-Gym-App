import { workoutReaction, workoutReactionCounts } from "./workoutReactionSchema";
import { storedMemoryEntry } from "./coachMemorySchema";
import { plannedExerciseValidator } from "./planRevision";
import { sessionSetSuggestion } from "./workoutToolValidators";
import { sharedCoachTables } from "./sharedCoachSchema";
import { authTables } from "@convex-dev/auth/server";
import { defineSchema, defineTable } from "convex/server";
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
  v.literal("activity"),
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
  v.object({
    kind: v.literal("activity"),
    durationMinutes: v.optional(v.number()),
    effort: v.optional(v.number()),
  }),
  v.object({
    kind: v.literal("holds"),
    durationSeconds: v.number(),
    /** Form/technique quality 0–100; default 100 when omitted. */
    quality: v.optional(v.number()),
    /** Extra load worn or held during the hold (weighted hang, weighted plank), in pounds. */
    weightLb: v.optional(v.number()),
  }),
  // Temporary compatibility branch: allow unknown metric payloads
  // so older/current clients do not fail when new kinds are introduced.
  v.any(),
);

const gymSessionsTable = defineTable({
  userId: v.id("users"),
  status: sessionStatusValidator,
  startedAt: v.number(),
  endedAt: v.optional(v.number()),
  activeTimerStartedAt: v.optional(v.number()),
  /** Rest/hold duration in seconds for the active timer; cleared when the timer stops. */
  activeTimerDurationSeconds: v.optional(v.number()),
  title: v.optional(v.string()),
  notes: v.optional(v.string()),
  /** Optional photo attached to the workout session. */
  imageStorageId: v.optional(v.id("_storage")),
  reactionCounts: v.optional(workoutReactionCounts),
  workoutImportKey: v.optional(v.string()),
  /** Stable client-generated key for retrying the first workout snapshot. */
  clientWorkoutId: v.optional(v.string()),
  totalSets: v.optional(v.number()),
  totalVolumeLb: v.optional(v.number()),
  totalDurationMinutes: v.optional(v.number()),
  createdAt: v.number(),
  updatedAt: v.number(),
})
  .index("by_user_client_workout_id", ["userId", "clientWorkoutId"])
  .index("by_user_started_at", ["userId", "startedAt"])
  .index("by_user_status_started_at", ["userId", "status", "startedAt"])
  .index("by_status_started_at", ["status", "startedAt"])
  .index("by_user_status_import_key", ["userId", "status", "workoutImportKey"]);

const sessionExercisesTable = defineTable({
  sessionId: v.id("gymSessions"),
  exerciseId: v.id("exercises"),
  order: v.number(),
  notes: v.optional(v.string()),
  completedAt: v.optional(v.number()),
  setSuggestions: v.optional(v.array(sessionSetSuggestion)),
  createdAt: v.number(),
  updatedAt: v.number(),
})
  .index("by_session", ["sessionId"])
  .index("by_exercise", ["exerciseId"])
  .index("by_session_order", ["sessionId", "order"])
  .index("by_session_exercise", ["sessionId", "exerciseId"]);

const exerciseSetsTable = defineTable({
  sessionId: v.id("gymSessions"),
  sessionExerciseId: v.id("sessionExercises"),
  order: v.number(),
  startedAt: v.optional(v.number()),
  endedAt: v.optional(v.number()),
  metrics: setMetricsValidator,
  /** Stable device key for retrying a set recorded by a linked partner. */
  clientSetId: v.optional(v.string()),
  restSeconds: v.optional(v.number()),
  notes: v.optional(v.string()),
  /** Device time of the last metrics edit that was applied; a set keeps the newest edit. */
  metricsEditedAt: v.optional(v.number()),
  createdAt: v.number(),
  updatedAt: v.number(),
})
  .index("by_session", ["sessionId"])
  .index("by_session_order", ["sessionId", "order"])
  .index("by_session_exercise", ["sessionExerciseId"])
  .index("by_session_exercise_order", ["sessionExerciseId", "order"])
  .index("by_session_exercise_client_set", ["sessionExerciseId", "clientSetId"]);

export default defineSchema({
  exerciseDraftSuggestionCache: defineTable({
    key: v.string(), payload: v.optional(v.string()), createdAt: v.number(),
  }).index("by_key", ["key"]).index("by_created", ["createdAt"]),
  exerciseDescriptionDrafts: defineTable({
    normalizedName: v.string(),
    exerciseType: v.string(),
    description: v.optional(v.string()),
    createdAt: v.number(),
  }).index("by_name_type", ["normalizedName", "exerciseType"])
    .index("by_created", ["createdAt"]),
  ...authTables,
  ...sharedCoachTables,
  coachMemories: defineTable({
    userId: v.id("users"), revision: v.number(), entries: v.array(storedMemoryEntry),
    trainingSetupPending: v.optional(v.boolean()),
  }).index("by_user", ["userId"]),
  coachToolContexts: defineTable({
    userId: v.id("users"), conversationId: v.string(), updatedAt: v.number(),
    references: v.array(v.object({
      kind: v.union(v.literal("session"), v.literal("exercise"), v.literal("plan")),
      id: v.string(), name: v.string(),
      startedAt: v.optional(v.string()), endedAt: v.optional(v.string()),
    })),
  }).index("by_user_conversation", ["userId", "conversationId"])
    .index("by_user_updated", ["userId", "updatedAt"]),
  mcpAccessTokens: defineTable({
    userId: v.id("users"),
    tokenHash: v.string(),
    label: v.string(),
    createdAt: v.number(),
    expiresAt: v.number(),
    revokedAt: v.optional(v.number()),
  })
    .index("by_token_hash", ["tokenHash"])
    .index("by_user", ["userId"]),
  /** MCP tool calls per user, UTC day, tool and connected client. Counts only. */
  mcpUsageDays: defineTable({
    userId: v.id("users"),
    day: v.number(),
    tool: v.string(),
    client: v.string(),
    count: v.number(),
    lastUsedAt: v.number(),
  })
    .index("by_user_day", ["userId", "day", "tool", "client"])
    .index("by_day", ["day"]),
  mcpUsageTotals: defineTable({
    userId: v.id("users"),
    count: v.number(),
    since: v.number(),
    lastUsedAt: v.number(),
  }).index("by_user", ["userId"]),
  mcpOAuthClients: defineTable({
    clientId: v.string(),
    clientSecretHash: v.optional(v.string()),
    clientName: v.string(),
    redirectUris: v.array(v.string()),
    tokenEndpointAuthMethod: v.optional(v.string()),
    createdAt: v.number(),
  }).index("by_client_id", ["clientId"]),
  mcpOAuthCodes: defineTable({
    codeHash: v.string(),
    clientId: v.string(),
    userId: v.id("users"),
    redirectUri: v.string(),
    codeChallenge: v.optional(v.string()),
    codeChallengeMethod: v.optional(v.string()),
    expiresAt: v.number(),
    usedAt: v.optional(v.number()),
  })
    .index("by_code_hash", ["codeHash"])
    .index("by_expires_at", ["expiresAt"]),
  mcpOAuthRefreshTokens: defineTable({
    tokenHash: v.string(),
    clientId: v.string(),
    userId: v.id("users"),
    createdAt: v.number(),
    expiresAt: v.number(),
    revokedAt: v.optional(v.number()),
    lastUsedAt: v.optional(v.number()),
  })
    .index("by_token_hash", ["tokenHash"])
    .index("by_client_user", ["clientId", "userId"])
    .index("by_expires_at", ["expiresAt"]),
  plannedWorkouts: defineTable({
    userId: v.id("users"),
    sourceConversationId: v.optional(v.string()),
    title: v.string(),
    plannedBy: v.optional(v.string()),
    userQuestion: v.optional(v.string()),
    scheduledFor: v.optional(v.string()),
    comments: v.optional(v.string()),
    exercises: v.array(plannedExerciseValidator),
    createdAt: v.number(),
    editVersion: v.optional(v.number()),
    createdInLibrary: v.optional(v.literal(true)),
    surfacedAt: v.optional(v.number()),
    /** Set when the owner dismisses or starts the plan from the workout screen; it is no longer suggested there. */
    archivedAt: v.optional(v.number()),
    /** Present only while deleted. Undo must match this particular deletion. */
    deletionToken: v.optional(v.string()),
  })
    .index("by_user_deletion_created", ["userId", "deletionToken", "createdAt"])
    .index("by_user_deletion_archived_created", ["userId", "deletionToken", "archivedAt", "createdAt"])
    .index("by_user_deletion_library_created", ["userId", "deletionToken", "createdInLibrary", "createdAt"]),
  muscleGroupCategories: defineTable({
    name: v.string(),
    description: v.optional(v.string()),
    order: v.number(),
    goalSetsPerWeek: v.number(),
    createdAt: v.number(),
    createdById: v.optional(v.id("users")),
  })
    .index("by_name", ["name"])
    .index("by_order", ["order"]),
  muscleGroups: defineTable({
    name: v.string(),
    description: v.optional(v.string()),
    categoryId: v.optional(v.id("muscleGroupCategories")),
    createdAt: v.number(),
    createdById: v.optional(v.id("users")),
  })
    .index("by_name", ["name"])
    .index("by_category", ["categoryId"]),
  exercises: defineTable({
    name: v.string(),
    description: v.optional(v.string()),
    exerciseType: exerciseTypeValidator,
    icon: v.optional(v.string()),
    iconRevision: v.optional(v.number()),
    isArchived: v.boolean(),
    createdAt: v.number(),
    createdById: v.optional(v.id("users")),
    updatedAt: v.number(),
    updatedById: v.optional(v.id("users")),
  })
    .index("by_name", ["name"])
    .index("by_icon", ["icon"])
    .index("by_type", ["exerciseType"])
    .index("by_type_archived", ["exerciseType", "isArchived"]),
  exerciseIconJobs: defineTable({
    userId: v.id("users"),
    exerciseId: v.optional(v.id("exercises")),
    name: v.string(),
    description: v.optional(v.string()),
    exerciseType: v.string(),
    baseIcon: v.optional(v.string()),
    baseIconRevision: v.number(),
    status: v.union(v.literal("queued"), v.literal("generating"), v.literal("succeeded"), v.literal("failed"), v.literal("superseded")),
    storageId: v.optional(v.id("_storage")),
    error: v.optional(v.string()),
    createdAt: v.number(),
    completedAt: v.optional(v.number()),
    acknowledged: v.boolean(),
  })
    .index("by_user_created", ["userId", "createdAt"])
    .index("by_user_acknowledged", ["userId", "acknowledged"])
    .index("by_exercise_status", ["exerciseId", "status"]),
  exerciseMuscleActivations: defineTable({
    exerciseId: v.id("exercises"),
    muscleGroupId: v.id("muscleGroups"),
    activationPercent: v.optional(v.number()),
    createdAt: v.number(),
    createdById: v.optional(v.id("users")),
  })
    .index("by_exercise", ["exerciseId"])
    .index("by_muscle_group", ["muscleGroupId"])
    .index("by_exercise_muscle_group", ["exerciseId", "muscleGroupId"]),
  gymSessions: gymSessionsTable,
  workoutReactions: defineTable({
    sessionId: v.id("gymSessions"),
    userId: v.id("users"),
    ownerId: v.id("users"),
    reaction: workoutReaction,
  })
    .index("by_session_and_user", ["sessionId", "userId"])
    .index("by_user", ["userId"])
    .index("by_owner", ["ownerId"]),
  /** Recovery snapshots, retained until account deletion; never used as workout history. */
  recentlyDeletedSessions: defineTable({
    userId: v.id("users"),
    originalSessionId: v.id("gymSessions"),
    deletedAt: v.number(),
    session: v.object({ ...gymSessionsTable.validator.fields, _id: v.id("gymSessions"), _creationTime: v.number() }),
    sessionExercises: v.array(v.object({ ...sessionExercisesTable.validator.fields, _id: v.id("sessionExercises"), _creationTime: v.number() })),
    exerciseSets: v.array(v.object({ ...exerciseSetsTable.validator.fields, _id: v.id("exerciseSets"), _creationTime: v.number() })),
  })
    .index("by_user_deleted_at", ["userId", "deletedAt"])
    .index("by_user_original_session", ["userId", "originalSessionId"]),
  /**
   * One shared workout of up to four people. `host*` and `friend*` are the
   * first two participants (every link created before groups existed has
   * exactly these two). A third and fourth person are rows in
   * `sessionInviteMembers`. When the host or friend leaves a larger group,
   * the next participant is promoted into their fields.
   */
  sessionInvites: defineTable({
    hostUserId: v.id("users"),
    friendUserId: v.id("users"),
    hostSessionId: v.id("gymSessions"),
    friendSessionId: v.id("gymSessions"),
    status: v.literal("accepted"),
    createdAt: v.number(),
    /**
     * Shared exercise order for a linked workout. Missing on links created
     * before this field existed; the next edit seeds it from both sessions.
     * `position` is a lexicographic fractional index so one move does not
     * rewrite every other exercise.
     */
    sharedExercises: v.optional(v.array(v.object({
      exerciseId: v.id("exercises"),
      position: v.string(),
    }))),
    /** Exercises removed from both sessions. An explicit add clears the id. */
    removedExerciseIds: v.optional(v.array(v.id("exercises"))),
    /**
     * One participant removed the exercise, but the other still has logged
     * sets. That participant's session does not grow the exercise back.
     */
    hiddenExerciseIds: v.optional(v.array(v.object({
      exerciseId: v.id("exercises"),
      userId: v.id("users"),
    }))),
  })
    .index("by_host_session", ["hostSessionId"])
    .index("by_friend_session", ["friendSessionId"])
    .index("by_host_user", ["hostUserId"])
    .index("by_host_user_friend_user", ["hostUserId", "friendUserId"])
    .index("by_friend_user", ["friendUserId"]),
  /** The third and fourth participants of a shared workout (`sessionInvites`). */
  sessionInviteMembers: defineTable({
    inviteId: v.id("sessionInvites"),
    userId: v.id("users"),
    sessionId: v.id("gymSessions"),
    joinedAt: v.number(),
  })
    .index("by_invite", ["inviteId"])
    .index("by_session", ["sessionId"])
    .index("by_user", ["userId"]),
  /** Exercises most users did recently; refreshed by a scheduled job, read by coach suggestions. */
  exercisePopularityCache: defineTable({
    key: v.string(),
    ranking: v.array(v.object({
      exerciseId: v.id("exercises"),
      uniqueUsers: v.number(),
    })),
    updatedAt: v.number(),
  }).index("by_key", ["key"]),
  exerciseRecommendationCaches: defineTable({
    userId: v.id("users"),
    sessions: v.array(v.object({
      sessionId: v.id("gymSessions"),
      startedAt: v.number(),
      exerciseIds: v.array(v.id("exercises")),
    })),
    updatedAt: v.number(),
  }).index("by_user", ["userId"]),
  sessionExercises: sessionExercisesTable,
  exerciseSets: exerciseSetsTable,
  profiles: defineTable({
    userId: v.id("users"),
    role: profileRoleValidator,
    imageStorageId: v.optional(v.id("_storage")),
    gender: v.optional(v.union(v.literal("male"), v.literal("female"))),
    sex: v.optional(v.union(v.literal("male"), v.literal("female"))),
    isPrivate: v.optional(v.boolean()),
    bio: v.optional(v.string()),
    adminNotes: v.optional(v.string()),
    /** Monthly AI token allowance; unset means the account has no configured cap. */
    monthlyAiTokenLimit: v.optional(v.number()),
    canManageUsers: v.boolean(),
    canViewAnalytics: v.boolean(),
    canManageContent: v.boolean(),
    promotedByUserId: v.optional(v.id("users")),
    promotedAt: v.optional(v.number()),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_role", ["role"])
    .index("by_promoted_by_user", ["promotedByUserId"]),
  /** Legacy monthly usage totals retained for historical data. */
  aiUsageByPeriod: defineTable({
    userId: v.id("users"),
    /** UTC timestamp for midnight on the first day of the month. */
    periodStart: v.number(),
    inputTokens: v.number(),
    outputTokens: v.number(),
    requestCount: v.number(),
    updatedAt: v.number(),
  }).index("by_user_period_start", ["userId", "periodStart"]),
  /** Per-user AI token totals, bucketed by UTC week (Monday start). */
  aiUsageByWeek: defineTable({
    userId: v.id("users"),
    /** UTC timestamp for Monday at 00:00 at the start of the week. */
    periodStart: v.number(),
    inputTokens: v.number(),
    outputTokens: v.number(),
    requestCount: v.number(),
    updatedAt: v.number(),
  }).index("by_user_period_start", ["userId", "periodStart"]),
  userBlocks: defineTable({
    userId: v.id("users"),
    blockedUserId: v.id("users"),
    createdAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_blocked", ["blockedUserId"])
    .index("by_user_blocked", ["userId", "blockedUserId"]),
  /** Last time each signed-in app was open, so mutual follows can see who is online for Workout together. */
  userPresence: defineTable({
    userId: v.id("users"),
    lastSeenAt: v.number(),
  })
    .index("by_user", ["userId"]),
  /**
   * The newest app build each signed-in user has opened, one row per user and
   * client app. Users whose app predates tracking have no row.
   */
  userAppVersions: defineTable({
    userId: v.id("users"),
    platform: v.union(v.literal("ios"), v.literal("android"), v.literal("web")),
    /** Which app on the platform: Fast Gym and the previous SwiftUI app are both iOS. */
    app: v.union(
      v.literal("fastgym"),
      v.literal("ios-legacy"),
      v.literal("android"),
      v.literal("web"),
    ),
    /** Marketing version, e.g. 3.0.1. */
    appVersion: v.string(),
    /** Build number, e.g. 46. Empty when the platform has none (web). */
    buildNumber: v.string(),
    /** OS or browser version, e.g. iOS 19.1. */
    osVersion: v.string(),
    firstSeenAt: v.number(),
    lastSeenAt: v.number(),
  })
    .index("by_user_app", ["userId", "app"])
    .index("by_last_seen_at", ["lastSeenAt"]),
  userFriends: defineTable({
    userId: v.id("users"),
    friendUserId: v.id("users"),
    createdAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_friend", ["friendUserId"])
    .index("by_user_friend", ["userId", "friendUserId"]),
  feedback: defineTable({
    userId: v.id("users"),
    message: v.string(),
    createdAt: v.number(),
    status: v.union(
      v.literal("new"),
      v.literal("reviewed"),
      v.literal("archived"),
    ),
  })
    .index("by_user_created_at", ["userId", "createdAt"])
    .index("by_status_created_at", ["status", "createdAt"]),
  appUpdateConfigs: defineTable({
    latestVersion: v.string(),
    minimumSupportedVersion: v.optional(v.string()),
    iosStoreUrl: v.optional(v.string()),
    androidStoreUrl: v.optional(v.string()),
    message: v.string(),
    isActive: v.boolean(),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_active", ["isActive"])
    .index("by_updated_at", ["updatedAt"]),
  /** Allowed OpenRouter model ids for SGym Coach. Edit remotely via dashboard or coachModels:replaceAllowed. */
  coachModels: defineTable({
    modelId: v.string(),
    label: v.string(),
    order: v.number(),
    isEnabled: v.boolean(),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_model_id", ["modelId"])
    .index("by_order", ["order"])
    .index("by_enabled_order", ["isEnabled", "order"]),
  thousandClubRankings: defineTable({
    userId: v.id("users"), recordedLb: v.number(), estimatedLb: v.number(), updatedAt: v.number(),
    recordedLifts: v.optional(v.object({ squat: v.number(), bench: v.number(), deadlift: v.number() })),
    estimatedLifts: v.optional(v.object({ squat: v.number(), bench: v.number(), deadlift: v.number() })),
  }).index("by_user", ["userId"]).index("by_recorded", ["recordedLb"]).index("by_estimated", ["estimatedLb"]),
  leaderboardCache: defineTable({
    /** Exact source snapshot used to skip unchanged scheduled rebuilds. */
    sourceKey: v.optional(v.string()),
    key: v.string(),
    periodStart: v.number(),
    periodEnd: v.number(),
    generatedAt: v.number(),
    entries: v.array(
      v.object({
        userId: v.id("users"),
        userName: v.string(),
        userEmail: v.union(v.string(), v.null()),
        userImageUrl: v.union(v.string(), v.null()),
        sessionsCount: v.number(),
        setsCount: v.number(),
        streak: v.optional(v.number()),
        score: v.number(),
        rank: v.union(v.number(), v.null()),
      }),
    ),
  }).index("by_key", ["key"]),
  /** AI results used only by the public muscle-map landing page. */
  landingExerciseEstimates: defineTable({
    name: v.string(),
    normalizedName: v.string(),
    activations: v.array(v.object({
      muscleGroupId: v.string(),
      activationPercent: v.number(),
    })),
    // Legacy production rows predate this field.
    generatedAt: v.optional(v.number()),
    createdAt: v.optional(v.number()),
    updatedAt: v.optional(v.number()),
    model: v.optional(v.string()),
  }).index("by_normalized_name", ["normalizedName"]),
  userGoals: defineTable({
    userId: v.id("users"),
    isActive: v.boolean(),
    goalType: goalTypeValidator,
    targetValue: v.number(),
    categoryId: v.optional(v.id("muscleGroupCategories")),
    exerciseId: v.optional(v.id("exercises")),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_goal_type", ["goalType"])
    .index("by_user_active", ["userId", "isActive"])
    .index("by_user_goal_scope", [
      "userId",
      "goalType",
      "categoryId",
      "exerciseId",
    ]),
  userWeightEntries: defineTable({
    userId: v.id("users"),
    weightLb: v.number(),
    recordedAt: v.number(),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_user_recorded_at", ["userId", "recordedAt"]),
  /** Earned achievements. Definitions live in code (`convex/badges.ts`). */
  userBadges: defineTable({
    userId: v.id("users"),
    badgeId: v.string(),
    earnedAt: v.number(),
    /** Progress value at award time (sessions, sets, streak days, etc.). */
    progressValue: v.optional(v.number()),
    /** True until the client has shown the congratulation for this badge. */
    pendingCelebration: v.optional(v.boolean()),
  })
    .index("by_user", ["userId"])
    .index("by_user_badge", ["userId", "badgeId"]),
  userMuscleGoalsLegacy: defineTable({
    userId: v.id("users"),
    categoryId: v.id("muscleGroupCategories"),
    goalSetsPerWeek: v.number(),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_category", ["categoryId"])
    .index("by_user_category", ["userId", "categoryId"]),
  agentLabProgress: defineTable({
    userId: v.id("users"),
    streamId: v.string(),
    harness: v.string(),
    content: v.string(),
    activity: v.optional(v.string()),
    status: v.union(v.literal("running"), v.literal("complete"), v.literal("error")),
    updatedAt: v.number(),
  }).index("by_user_stream", ["userId", "streamId"]),
});
