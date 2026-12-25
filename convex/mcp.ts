import { completeWorkoutSetValidator, editSessionExerciseValidator, sessionSetSuggestion, sessionSetSuggestionInput, workoutPlanSetValidator, validateWorkoutPlan } from "./workoutToolValidators";
import { ConvexError, v } from "convex/values";
import { identifyPlanExercises, revisePlanExercises } from "./planRevision";
import { readSessionDetails, sessionDetailsValidator } from "./sessionDetails";
import {
  McpGateway,
  defineMcpResource,
  defineMcpResourceTemplate,
  mcpCallerValidator,
} from "convex-mcp-gateway";
import { api, components, internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type QueryCtx } from "./_generated/server";
import {
  NO_ACTIVE_WORKOUT,
  addSetToActiveWorkout,
  finishActiveWorkout,
  removeExerciseFromActiveWorkout,
  removeSetFromActiveWorkout,
  reorderActiveWorkout,
  suggestSetsForActiveWorkout,
  updateActiveExerciseNotes,
  updateSetInActiveWorkout,
} from "./activeWorkout";
import { activeSetDetailsValidator, createActiveSessionForUser, loadUnfinishedSessionForUser, recordWeightEntryForUser, unfinishedSessionDetailsValidator, weekStart } from "./home";
import { resolveCoachTimeZone } from "./coachTimeZone";
import { evaluateBadgesForUser } from "./badges";
import { addExerciseToSessionForUser, deleteSessionForUser } from "./sessions";
import {
  BODYMAP_APP_MIME,
  BODYMAP_EXERCISE_TEMPLATE,
  BODYMAP_FEMALE_EXERCISE_TEMPLATE,
  BODYMAP_FEMALE_RESOURCE_URI,
  BODYMAP_RESOURCE_URI,
  exerciseMusclesToBodymapInput,
  renderBodymapHtml,
  renderBodymapAppHtml,
  weeklyFocusToBodymapMuscles,
} from "./bodymapUi";
import { loadMuscleOverviewForUser } from "./muscleOverviewLoad";
import { loadAppVersionOverview, overviewValidator as appVersionOverviewValidator } from "./appVersions";
import { isOwnerUser } from "./ownerAccess";
import { pruneMcpUsageDays } from "./mcpUsage";
import { activeSetValueArgs } from "./mcpCatalog";
import { bodymapDataResultValidator, bodymapArgs, bodymapPeriodValidator, bodymapOptionsValidator, bodymapResultValidator } from "./bodymapConfig";
import { bodymapPeriod, loadBodymapActivation } from "./bodymapData";
import { canonicalMuscleIds, prepareBodymaps, type BodyMap, type MuscleData } from "./bodymapModel";

export const gateway = new McpGateway(components.mcpGateway);

function appLink(section: "sessions" | "exercises" | "planned-workouts", id: string): string {
  return `https://sgym.fyi/app/${section}/${encodeURIComponent(id)}`;
}

function userIdFromSubject(subject: string): Id<"users"> | null {
  const userId = subject.split("|")[0];
  if (!userId) {
    return null;
  }
  return userId as Id<"users">;
}

/**
 * Authenticated MCP catalog for Sasha's Gym.
 * Private by default — authorize in http.ts requires a signed-in identity.
 *
 * Tool handlers receive the caller via `identityArg` because Convex does not
 * propagate `ctx.auth` into component-dispatched functions.
 */
export { tools } from "./mcpCatalog";

export const whoami = query({
  args: { caller: mcpCallerValidator },
  handler: async (_ctx, { caller }) => ({
    subject: caller.subject,
    userId: userIdFromSubject(caller.subject),
    claims: caller.claims,
  }),
});

// Internal: the gateway injects the authenticated caller; clients cannot spoof it.
/** Owner-only: which app version and platform each user is on. Other callers get "Forbidden". */
export const appVersions = internalQuery({
  args: { caller: mcpCallerValidator },
  returns: appVersionOverviewValidator,
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await isOwnerUser(ctx, userId))) throw new Error("Forbidden");
    return await loadAppVersionOverview(ctx);
  },
});

// Internal: the gateway injects the authenticated caller; clients cannot spoof it.
export const deleteSession = internalMutation({
  args: { caller: mcpCallerValidator, sessionId: v.id("gymSessions") },
  returns: v.object({ ok: v.literal(true), sessionId: v.id("gymSessions"), backupId: v.id("recentlyDeletedSessions") }),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("Unauthorized");
    return await deleteSessionForUser(ctx, userId, args.sessionId);
  },
});

export const sessionDetails = query({
  args: { caller: mcpCallerValidator, sessionId: v.id("gymSessions") },
  returns: v.object({ ...sessionDetailsValidator.fields, link: v.string() }),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("Unauthorized");
    const session = await readSessionDetails(ctx, userId, args.sessionId);
    return { ...session, link: appLink("sessions", session.id) };
  },
});

export const recentSessions = query({
  args: {
    caller: mcpCallerValidator,
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args): Promise<any> => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) {
      return [];
    }
    const sessions = await ctx.runQuery(internal.home.recentSessionsForUser, {
      userId,
      limit: args.limit,
    });
    return sessions.map((session) => ({ ...session, link: appLink("sessions", session.id) }));
  },
});

export const calendarSummary = query({
  args: {
    caller: mcpCallerValidator,
    days: v.optional(v.number()),
    timeZone: v.optional(v.string()),
  },
  handler: async (ctx, args): Promise<any> => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) {
      return { sessions: [], streak: 0, totalSessions: 0 };
    }
    return await ctx.runQuery(internal.home.calendarSummaryForUser, {
      userId,
      days: args.days,
      timeZone: args.timeZone,
    });
  },
});

const KG_PER_LB = 0.45359237;
const DEFAULT_BODY_WEIGHT_ENTRIES = 5;
const MAX_BODY_WEIGHT_ENTRIES = 30;
const MAX_FUTURE_WEIGH_IN_MS = 24 * 60 * 60 * 1000;
const DUPLICATE_WEIGH_IN_WINDOW_MS = 60_000;

const bodyWeightUnitValidator = v.union(v.literal("lb"), v.literal("kg"));
type BodyWeightUnit = "lb" | "kg";

function roundTenth(value: number): number {
  return Math.round(value * 10) / 10;
}

function bodyWeightEntry(entry: { _id: Id<"userWeightEntries">; weightLb: number; recordedAt: number }, unit: BodyWeightUnit) {
  return {
    id: entry._id,
    weight: roundTenth(unit === "kg" ? entry.weightLb * KG_PER_LB : entry.weightLb),
    unit,
    weightLb: entry.weightLb,
    weightKg: roundTenth(entry.weightLb * KG_PER_LB),
    recordedAt: new Date(entry.recordedAt).toISOString(),
  };
}

const bodyWeightEntryValidator = v.object({
  id: v.id("userWeightEntries"),
  weight: v.number(),
  unit: bodyWeightUnitValidator,
  weightLb: v.number(),
  weightKg: v.number(),
  recordedAt: v.string(),
});

/** The caller's weigh-ins (`userWeightEntries`, the same rows as home.weightProgress), newest first. */
export const bodyWeight = query({
  args: {
    caller: mcpCallerValidator,
    unit: v.optional(bodyWeightUnitValidator),
    limit: v.optional(v.number()),
  },
  returns: v.union(
    v.object({ hasEntries: v.literal(false), message: v.string() }),
    v.object({
      hasEntries: v.literal(true),
      unit: bodyWeightUnitValidator,
      latest: bodyWeightEntryValidator,
      previous: v.union(bodyWeightEntryValidator, v.null()),
      changeSincePrevious: v.union(v.number(), v.null()),
      changeSinceOldestReturned: v.union(v.number(), v.null()),
      entries: v.array(bodyWeightEntryValidator),
    }),
  ),
  handler: async (ctx, args) => {
    const userId = mcpUserId(args.caller.subject);
    if (!(await ctx.db.get(userId))) throw new Error("Unauthorized");
    const unit: BodyWeightUnit = args.unit ?? "lb";
    const limit = Math.max(1, Math.min(Math.floor(args.limit ?? DEFAULT_BODY_WEIGHT_ENTRIES), MAX_BODY_WEIGHT_ENTRIES));
    const rows = await ctx.db
      .query("userWeightEntries")
      .withIndex("by_user_recorded_at", (q) => q.eq("userId", userId))
      .order("desc")
      .take(limit);
    if (rows.length === 0) {
      return {
        hasEntries: false as const,
        message: "The user has no body weight logged. Ask them for their weight, and log it with sgym_set_body_weight only if they state one.",
      };
    }
    const entries = rows.map((row) => bodyWeightEntry(row, unit));
    const [latest, previous] = [entries[0], entries[1] ?? null];
    const oldest = entries[entries.length - 1];
    return {
      hasEntries: true as const,
      unit,
      latest,
      previous,
      changeSincePrevious: previous ? roundTenth(latest.weight - previous.weight) : null,
      changeSinceOldestReturned: entries.length > 1 ? roundTenth(latest.weight - oldest.weight) : null,
      entries,
    };
  },
});

/** Log a weigh-in for the caller through the same validation as the app's `home.addWeightEntry`. */
export const setBodyWeight = mutation({
  args: {
    caller: mcpCallerValidator,
    weight: v.number(),
    unit: v.optional(bodyWeightUnitValidator),
    recordedAt: v.optional(v.string()),
  },
  returns: v.object({
    created: v.boolean(),
    entry: bodyWeightEntryValidator,
  }),
  handler: async (ctx, args) => {
    const userId = mcpUserId(args.caller.subject);
    if (!(await ctx.db.get(userId))) throw new Error("Unauthorized");
    const unit: BodyWeightUnit = args.unit ?? "lb";
    if (!Number.isFinite(args.weight) || args.weight <= 0) throw new Error("Weight must be greater than 0.");
    const weightLb = unit === "kg" ? args.weight / KG_PER_LB : args.weight;
    const now = Date.now();
    const recordedAt = parseOptionalIsoTimestamp(args.recordedAt, "recordedAt");
    if (recordedAt !== null && recordedAt > now + MAX_FUTURE_WEIGH_IN_MS) {
      throw new Error("recordedAt cannot be in the future.");
    }

    // A retried call without an explicit date must not add a second identical entry.
    if (recordedAt === null) {
      const [latest] = await ctx.db
        .query("userWeightEntries")
        .withIndex("by_user_recorded_at", (q) => q.eq("userId", userId))
        .order("desc")
        .take(1);
      if (latest && latest.weightLb === roundTenth(weightLb) && Math.abs(now - latest.recordedAt) < DUPLICATE_WEIGH_IN_WINDOW_MS) {
        return { created: false, entry: bodyWeightEntry(latest, unit) };
      }
    }

    const entry = await recordWeightEntryForUser(ctx, userId, { weightLb, recordedAt: recordedAt ?? now });
    if (!entry) throw new Error("Could not save the weigh-in.");
    return { created: true, entry: bodyWeightEntry(entry, unit) };
  },
});

export const unfinishedSession = query({
  args: { caller: mcpCallerValidator },
  returns: v.union(
    v.object({ hasUnfinished: v.literal(false) }),
    v.object({ ...unfinishedSessionDetailsValidator.members[1].fields, link: v.string() }),
  ),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) {
      return { hasUnfinished: false as const };
    }
    const result = await loadUnfinishedSessionForUser(ctx, userId);
    if (!result.hasUnfinished) return result;
    return { ...result, link: appLink("sessions", result.session.id) };
  },
});

/** Start the caller's active workout the same way the app's Start session button does. */
export const startSession = mutation({
  args: {
    caller: mcpCallerValidator,
    title: v.optional(v.string()),
    notes: v.optional(v.string()),
    startedAt: v.optional(v.number()),
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    startedAt: v.number(),
    status: v.literal("active"),
    link: v.string(),
    title: v.union(v.string(), v.null()),
    notes: v.union(v.string(), v.null()),
    created: v.boolean(),
  }),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("Unauthorized");
    const { session, created } = await createActiveSessionForUser(ctx, userId, {
      startedAt: args.startedAt,
      title: args.title,
      notes: args.notes,
    });
    return {
      sessionId: session._id,
      startedAt: session.startedAt,
      status: "active" as const,
      link: appLink("sessions", session._id),
      title: session.title ?? null,
      notes: session.notes ?? null,
      created,
    };
  },
});

export const suggestSetsInUnfinishedSession = internalMutation({
  args: {
    caller: mcpCallerValidator,
    sessionExerciseId: v.id("sessionExercises"),
    sets: v.array(sessionSetSuggestionInput),
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    sessionExerciseId: v.id("sessionExercises"),
    exerciseName: v.string(),
    suggestions: v.array(sessionSetSuggestion),
  }),
  handler: async (ctx, args) => {
    return await suggestSetsForActiveWorkout(ctx, mcpUserId(args.caller.subject), args);
  },
});

/** Add an exercise to the caller's current active session without creating a session. */
export const addExerciseToUnfinishedSession = mutation({
  args: {
    caller: mcpCallerValidator,
    exerciseName: v.string(),
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    link: v.string(),
    sessionExerciseId: v.id("sessionExercises"),
    exerciseId: v.id("exercises"),
    exerciseName: v.string(),
    inserted: v.boolean(),
  }),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) {
      throw new Error("Unauthorized");
    }

    const exerciseName = args.exerciseName.trim();
    if (!exerciseName) {
      throw new Error("Provide an exact exercise name from sgym_exercises.");
    }

    const session = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "active"),
      )
      .order("desc")
      .first();
    if (!session) throw new ConvexError(NO_ACTIVE_WORKOUT);

    const exercise = await ctx.db
      .query("exercises")
      .withIndex("by_name", (q) => q.eq("name", exerciseName))
      .first();
    if (!exercise || exercise.isArchived) {
      throw new Error(`Exercise "${exerciseName}" was not found. Use sgym_exercises and pass an exact exerciseName from its results.`);
    }

    const added = await addExerciseToSessionForUser(ctx, userId, session._id, exercise._id);

    return {
      sessionId: session._id,
      link: appLink("sessions", session._id),
      sessionExerciseId: added.sessionExerciseId,
      exerciseId: exercise._id,
      exerciseName: exercise.name,
      inserted: added.inserted,
    };
  },
});

function mcpUserId(subject: string): Id<"users"> {
  const userId = userIdFromSubject(subject);
  if (!userId) throw new Error("Unauthorized");
  return userId;
}

export const addSetToUnfinishedSession = mutation({
  args: {
    caller: mcpCallerValidator,
    sessionExerciseId: v.optional(v.id("sessionExercises")),
    exerciseName: v.optional(v.string()),
    ...activeSetValueArgs,
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    link: v.string(),
    sessionExerciseId: v.id("sessionExercises"),
    exerciseId: v.id("exercises"),
    exerciseName: v.string(),
    inserted: v.boolean(),
    set: activeSetDetailsValidator,
  }),
  handler: async (ctx, args) => {
    const result = await addSetToActiveWorkout(ctx, mcpUserId(args.caller.subject), args);
    return { ...result, link: appLink("sessions", result.sessionId) };
  },
});

export const updateSetInUnfinishedSession = mutation({
  args: {
    caller: mcpCallerValidator,
    setId: v.optional(v.id("exerciseSets")),
    sessionExerciseId: v.optional(v.id("sessionExercises")),
    exerciseName: v.optional(v.string()),
    setOrder: v.optional(v.number()),
    completed: v.optional(v.boolean()),
    ...activeSetValueArgs,
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    link: v.string(),
    sessionExerciseId: v.id("sessionExercises"),
    exerciseId: v.id("exercises"),
    exerciseName: v.string(),
    appendedEmptySet: v.boolean(),
    set: activeSetDetailsValidator,
  }),
  handler: async (ctx, args) => {
    const result = await updateSetInActiveWorkout(ctx, mcpUserId(args.caller.subject), args);
    return { ...result, link: appLink("sessions", result.sessionId) };
  },
});

export const removeSetFromUnfinishedSession = mutation({
  args: {
    caller: mcpCallerValidator,
    setId: v.optional(v.id("exerciseSets")),
    sessionExerciseId: v.optional(v.id("sessionExercises")),
    exerciseName: v.optional(v.string()),
    setOrder: v.optional(v.number()),
  },
  returns: v.object({
    ok: v.boolean(),
    sessionId: v.id("gymSessions"),
    link: v.string(),
    sessionExerciseId: v.id("sessionExercises"),
    setId: v.id("exerciseSets"),
  }),
  handler: async (ctx, args) => {
    const result = await removeSetFromActiveWorkout(ctx, mcpUserId(args.caller.subject), args);
    return { ...result, link: appLink("sessions", result.sessionId) };
  },
});

export const updateUnfinishedExerciseNotes = mutation({
  args: {
    caller: mcpCallerValidator,
    sessionExerciseId: v.optional(v.id("sessionExercises")),
    exerciseName: v.optional(v.string()),
    notes: v.string(),
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    link: v.string(),
    sessionExerciseId: v.id("sessionExercises"),
    exerciseId: v.id("exercises"),
    exerciseName: v.string(),
    notes: v.union(v.string(), v.null()),
  }),
  handler: async (ctx, args) => {
    const result = await updateActiveExerciseNotes(ctx, mcpUserId(args.caller.subject), args);
    return { ...result, link: appLink("sessions", result.sessionId) };
  },
});

export const removeExerciseFromUnfinishedSession = mutation({
  args: {
    caller: mcpCallerValidator,
    sessionExerciseId: v.optional(v.id("sessionExercises")),
    exerciseName: v.optional(v.string()),
  },
  returns: v.object({
    ok: v.boolean(),
    sessionId: v.id("gymSessions"),
    link: v.string(),
    sessionExerciseId: v.id("sessionExercises"),
    exerciseId: v.id("exercises"),
    exerciseName: v.string(),
  }),
  handler: async (ctx, args) => {
    const result = await removeExerciseFromActiveWorkout(ctx, mcpUserId(args.caller.subject), args);
    return { ...result, link: appLink("sessions", result.sessionId) };
  },
});

export const reorderUnfinishedSession = mutation({
  args: {
    caller: mcpCallerValidator,
    sessionExerciseIds: v.optional(v.array(v.id("sessionExercises"))),
    exerciseNames: v.optional(v.array(v.string())),
  },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    link: v.string(),
    exercises: v.array(v.object({
      sessionExerciseId: v.id("sessionExercises"),
      exerciseId: v.id("exercises"),
      name: v.string(),
      order: v.number(),
    })),
  }),
  handler: async (ctx, args) => {
    const result = await reorderActiveWorkout(ctx, mcpUserId(args.caller.subject), args);
    return { ...result, link: appLink("sessions", result.sessionId) };
  },
});

export const finishUnfinishedSession = mutation({
  args: { caller: mcpCallerValidator },
  returns: v.object({
    sessionId: v.id("gymSessions"),
    link: v.string(),
    status: v.literal("completed"),
    startedAt: v.number(),
    endedAt: v.union(v.number(), v.null()),
    totalSets: v.number(),
    totalDurationMinutes: v.union(v.number(), v.null()),
  }),
  handler: async (ctx, args) => {
    const result = await finishActiveWorkout(ctx, mcpUserId(args.caller.subject));
    return { ...result, link: appLink("sessions", result.sessionId) };
  },
});

function normalizedSearch(value: string): string {
  return value.normalize("NFKD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim().replace(/\s+/g, " ");
}

function exerciseNameScore(search: string, name: string): number {
  if (!search || !name) return 0;
  if (search === name) return 1;
  if (name.includes(search) || search.includes(name)) return 0.9 + Math.min(search.length, name.length) / Math.max(search.length, name.length) * 0.09;
  const queryWords = search.split(" ");
  const nameWords = name.split(" ");
  const wordSimilarity = (left: string, right: string) => {
    if (left === right) return 1;
    if (left.length >= 4 && right.length >= 4 && (left.startsWith(right) || right.startsWith(left))) return 0.86;
    const previous = Array.from({ length: right.length + 1 }, (_, index) => index);
    for (let i = 1; i <= left.length; i++) {
      let diagonal = previous[0]!;
      previous[0] = i;
      for (let j = 1; j <= right.length; j++) {
        const above = previous[j]!;
        previous[j] = Math.min(previous[j]! + 1, previous[j - 1]! + 1, diagonal + (left[i - 1] === right[j - 1] ? 0 : 1));
        diagonal = above;
      }
    }
    return 1 - previous[right.length]! / Math.max(left.length, right.length);
  };
  const matched = queryWords.map((word) => Math.max(0, ...nameWords.map((candidate) => wordSimilarity(word, candidate))));
  const queryCoverage = matched.reduce((sum, score) => sum + score, 0) / queryWords.length;
  const candidateCoverage = nameWords.filter((word) => queryWords.some((query) => wordSimilarity(word, query) >= 0.78)).length / nameWords.length;
  return queryCoverage * 0.72 + candidateCoverage * 0.28;
}

async function exerciseUsage(ctx: any, userId: Id<"users">, exerciseId: Id<"exercises">) {
  const entries = await ctx.db.query("sessionExercises").withIndex("by_exercise", (q: any) => q.eq("exerciseId", exerciseId)).collect();
  let sessionCount = 0;
  let totalSets = 0;
  let lastUsedAt: number | null = null;
  const seen = new Set<string>();
  for (const entry of entries) {
    const session = await ctx.db.get(entry.sessionId);
    if (!session || session.userId !== userId || session.status !== "completed" || seen.has(String(session._id))) continue;
    seen.add(String(session._id));
    sessionCount++;
    lastUsedAt = Math.max(lastUsedAt ?? 0, session.startedAt);
    totalSets += (await ctx.db.query("exerciseSets").withIndex("by_session_exercise_order", (q: any) => q.eq("sessionExerciseId", entry._id)).collect()).length;
  }
  return { sessionCount, totalSets, lastUsedAt };
}

function lexicalExerciseMatches(query: string, rows: Doc<"exercises">[], minScore: number) {
  return rows.filter((exercise) => !exercise.isArchived).map((exercise) => ({
    exercise,
    nameScore: query ? exerciseNameScore(query, normalizedSearch(exercise.name)) : 1,
  })).filter(({ nameScore }) => nameScore >= minScore)
    .sort((a, b) => b.nameScore - a.nameScore || a.exercise.name.localeCompare(b.exercise.name));
}

async function rankExerciseMatches(ctx: any, userId: Id<"users">, query: string, rows: any[], limit: number, minScore = 0) {
  const lexicalMatches = lexicalExerciseMatches(query, rows, minScore).slice(0, Math.max(limit * 4, 60));
  // Usage can only break lexical ties. Lower-scoring candidates cannot enter the result.
  const cutoff = lexicalMatches[Math.min(limit, lexicalMatches.length) - 1]?.nameScore;
  const contenders = lexicalMatches.filter(({ nameScore }) => cutoff !== undefined && nameScore >= cutoff);
  const ranked = await Promise.all(contenders.map(async ({ exercise, nameScore }) => {
    return { exercise, nameScore, usage: await exerciseUsage(ctx, userId, exercise._id) };
  }));
  return ranked.sort((a: any, b: any) =>
    b.nameScore - a.nameScore || b.usage.sessionCount - a.usage.sessionCount || b.usage.totalSets - a.usage.totalSets || (b.usage.lastUsedAt ?? 0) - (a.usage.lastUsedAt ?? 0) || a.exercise.name.localeCompare(b.exercise.name),
  ).slice(0, limit);
}

async function findExercise(ctx: any, userId: Id<"users">, exerciseName: string) {
  const search = normalizedSearch(exerciseName);
  if (!search) return null;
  // Resolved MCP names can skip catalog scans and per-candidate usage reads.
  const exact = await ctx.db.query("exercises").withIndex("by_name", (q: any) => q.eq("name", exerciseName.trim())).take(2);
  const activeExact = exact.filter((exercise: any) => !exercise.isArchived);
  if (activeExact.length === 1 && exact.length < 2) return activeExact[0];
  const rows = await ctx.db.query("exercises").withIndex("by_name").collect();
  const candidates = lexicalExerciseMatches(search, rows, 0.5).slice(0, 60);
  const best = candidates[0];
  if (!best) return null;
  if (candidates[1]?.nameScore !== best.nameScore) return best.exercise;
  const ties = candidates.filter(({ nameScore }) => nameScore === best.nameScore);
  const [match] = await rankExerciseMatches(ctx, userId, search, ties.map(({ exercise }) => exercise), 1, 0.5);
  return match?.exercise ?? null;
}

async function exerciseMuscleDetails(ctx: QueryCtx, exerciseId: Id<"exercises">) {
  const activations = await ctx.db.query("exerciseMuscleActivations")
    .withIndex("by_exercise", (q) => q.eq("exerciseId", exerciseId)).collect();
  const muscleIds = [...new Set(activations.map((activation) => activation.muscleGroupId))];
  const muscles = await Promise.all(muscleIds.map((id) => ctx.db.get(id)));
  const muscleById = new Map(muscles.flatMap((muscle) => muscle ? [[String(muscle._id), muscle] as const] : []));
  const categoryIds = [...new Set(muscles.flatMap((muscle) => muscle?.categoryId ? [muscle.categoryId] : []))];
  const categories = await Promise.all(categoryIds.map((id) => ctx.db.get(id)));
  const categoryById = new Map(categories.flatMap((category) => category ? [[String(category._id), category] as const] : []));
  return activations
    .flatMap((activation) => {
      const muscle = muscleById.get(String(activation.muscleGroupId));
      if (!muscle) return [];
      const category = muscle.categoryId ? categoryById.get(String(muscle.categoryId)) : null;
      return [{ muscle: muscle.name, category: category?.name ?? null, activationPercent: activation.activationPercent ?? 100 }];
    })
    .sort((a, b) => b.activationPercent - a.activationPercent);
}

export const exercises = query({
  args: {
    caller: mcpCallerValidator,
    search: v.optional(v.string()),
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return [];

    const search = normalizedSearch(args.search ?? "");
    const limit = Math.max(1, Math.min(Math.floor(args.limit ?? 25), 100));
    const rows = await ctx.db.query("exercises").withIndex("by_name").collect();
    const matches = search
      ? await rankExerciseMatches(ctx, userId, search, rows, limit, 0.42)
      : await rankExerciseMatches(ctx, userId, "", rows, limit);
    return await Promise.all(matches.map(async ({ exercise, usage, nameScore }) => ({
      id: exercise._id,
      link: appLink("exercises", exercise._id),
      name: exercise.name,
      exerciseName: exercise.name,
      exerciseType: exercise.exerciseType,
      description: exercise.description ?? null,
      matchScore: Math.round(nameScore * 100),
      sessionCount: usage.sessionCount,
      totalSets: usage.totalSets,
      lastUsedAt: usage.lastUsedAt === null ? null : new Date(usage.lastUsedAt).toISOString(),
      muscles: await exerciseMuscleDetails(ctx, exercise._id),
    })));
  },
});

export const createExercise = mutation({
  args: {
    caller: mcpCallerValidator,
    name: v.string(),
    description: v.optional(v.string()),
    exerciseType: v.union(v.literal("machine"), v.literal("dumbbell"), v.literal("barbell"), v.literal("smith"), v.literal("cable"), v.literal("calisthenics"), v.literal("holds"), v.literal("general"), v.literal("cardio"), v.literal("activity")),
    muscleActivations: v.array(v.object({ muscleGroupName: v.string(), activationPercent: v.number() })),
    confirmNewExercise: v.optional(v.boolean()),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("Unauthorized");

    const name = args.name.trim();
    if (!name) throw new Error("Exercise name is required");

    const exercises = (await ctx.db.query("exercises").withIndex("by_name").collect()).filter((exercise) => !exercise.isArchived);
    const exact = exercises.find((exercise) => normalizedSearch(exercise.name) === normalizedSearch(name));
    if (exact) return { status: "already_exists", exercise: { id: exact._id, name: exact.name, link: appLink("exercises", exact._id) } };

    const similar = exercises
      .map((exercise) => ({ exercise, score: exerciseNameScore(normalizedSearch(name), normalizedSearch(exercise.name)) }))
      .filter(({ score }) => score >= 0.5)
      .sort((a, b) => b.score - a.score)
      .slice(0, 5);
    if (similar.length && !args.confirmNewExercise) {
      return {
        status: "similar_exercises_found",
        confirmationRequired: true,
        matches: similar.map(({ exercise, score }) => ({ id: exercise._id, name: exercise.name, link: appLink("exercises", exercise._id), similarityPercent: Math.round(score * 100) })),
      };
    }

    const muscleGroups = await ctx.db.query("muscleGroups").collect();
    const resolved = args.muscleActivations.map((activation) => {
      const muscle = muscleGroups.find((candidate) => normalizedSearch(candidate.name) === normalizedSearch(activation.muscleGroupName));
      if (!muscle) throw new Error(`Muscle group not found: ${activation.muscleGroupName}`);
      return { muscleGroupId: muscle._id, activationPercent: Math.max(0, Math.min(100, activation.activationPercent)) };
    });

    const now = Date.now();
    const id = await ctx.db.insert("exercises", {
      name,
      description: args.description?.trim() || undefined,
      exerciseType: args.exerciseType,
      isArchived: false,
      createdAt: now,
      createdById: userId,
      updatedAt: now,
      updatedById: userId,
    });
    const seen = new Set<string>();
    for (const activation of resolved) {
      if (seen.has(String(activation.muscleGroupId))) continue;
      seen.add(String(activation.muscleGroupId));
      await ctx.db.insert("exerciseMuscleActivations", {
        exerciseId: id,
        muscleGroupId: activation.muscleGroupId,
        activationPercent: activation.activationPercent,
        createdAt: now,
        createdById: userId,
      });
    }
    return { status: "created", exercise: { id, name, link: appLink("exercises", id), description: args.description?.trim() || null, exerciseType: args.exerciseType }, muscles: resolved.map((activation) => ({ muscle: muscleGroups.find((candidate) => candidate._id === activation.muscleGroupId)?.name, activationPercent: activation.activationPercent })) };
  },
});

export const exerciseList = query({
  args: {
    caller: mcpCallerValidator,
    muscle: v.string(),
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return [];

    const muscleSearch = normalizedSearch(args.muscle);
    const limit = Math.max(1, Math.min(Math.floor(args.limit ?? 20), 50));
    const [exercises, activations, muscles, categories, sessions] = await Promise.all([
      ctx.db.query("exercises").withIndex("by_name").collect(),
      ctx.db.query("exerciseMuscleActivations").collect(),
      ctx.db.query("muscleGroups").collect(),
      ctx.db.query("muscleGroupCategories").collect(),
      ctx.db.query("gymSessions").withIndex("by_user_status_started_at", (q: any) =>
        q.eq("userId", userId).eq("status", "completed"),
      ).order("desc").collect(),
    ]);

    const matchingCategories = new Set(
      categories
        .filter((cat: any) => normalizedSearch(cat.name).includes(muscleSearch) || muscleSearch.includes(normalizedSearch(cat.name)))
        .map((cat: any) => String(cat._id)),
    );

    const matchingMuscleIds = new Set(
      muscles
        .filter((muscle: any) =>
          normalizedSearch(muscle.name).includes(muscleSearch) ||
          muscleSearch.includes(normalizedSearch(muscle.name)) ||
          (muscle.categoryId && matchingCategories.has(String(muscle.categoryId)))
        )
        .map((muscle: any) => String(muscle._id)),
    );

    // Require at least 50% activation for the target muscle
    const exerciseActivationMap = new Map<string, number>();
    for (const activation of activations) {
      if (matchingMuscleIds.has(String(activation.muscleGroupId))) {
        const percent = activation.activationPercent ?? 100;
        if (percent >= 50) {
          const exId = String(activation.exerciseId);
          exerciseActivationMap.set(exId, Math.max(exerciseActivationMap.get(exId) ?? 0, percent));
        }
      }
    }

    // If no exercises meet the 50% threshold, fallback to 25% threshold so we do not return empty
    if (exerciseActivationMap.size === 0) {
      for (const activation of activations) {
        if (matchingMuscleIds.has(String(activation.muscleGroupId))) {
          const percent = activation.activationPercent ?? 100;
          if (percent >= 25) {
            const exId = String(activation.exerciseId);
            exerciseActivationMap.set(exId, Math.max(exerciseActivationMap.get(exId) ?? 0, percent));
          }
        }
      }
    }

    const matchedExercises = exercises.filter(
      (exercise: any) => !exercise.isArchived && exerciseActivationMap.has(String(exercise._id))
    );

    const sessionIds = new Set(sessions.map((s: any) => String(s._id)));
    const exerciseUsageMap = new Map<string, {
      lastUsedAt: number | null;
      totalSets: number;
      totalWorkouts: number;
      bestSet: { weightLb: number; reps: number } | null;
    }>();

    for (const ex of matchedExercises) {
      const exIdStr = String(ex._id);
      const usage = {
        lastUsedAt: null as number | null,
        totalSets: 0,
        totalWorkouts: 0,
        bestSet: null as { weightLb: number; reps: number } | null,
      };

      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_exercise", (q: any) => q.eq("exerciseId", ex._id))
        .collect();

      const countedSessions = new Set<string>();
      for (const se of sessionExercises) {
        const sId = String(se.sessionId);
        if (!sessionIds.has(sId)) continue;
        const session = sessions.find((s: any) => String(s._id) === sId);
        if (!session) continue;

        if (usage.lastUsedAt === null || session.startedAt > usage.lastUsedAt) {
          usage.lastUsedAt = session.startedAt;
        }

        const sets = await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise", (q: any) => q.eq("sessionExerciseId", se._id))
          .collect();

        if (sets.length > 0) {
          countedSessions.add(sId);
          usage.totalSets += sets.length;

          for (const s of sets) {
            if (s.metrics?.kind === "strength") {
              const reps = Number(s.metrics.reps ?? 0);
              const weightLb = Number(s.metrics.weightLb ?? 0);
              if (
                !usage.bestSet ||
                weightLb > usage.bestSet.weightLb ||
                (weightLb === usage.bestSet.weightLb && reps > usage.bestSet.reps)
              ) {
                usage.bestSet = { weightLb, reps };
              }
            }
          }
        }
      }
      usage.totalWorkouts = countedSessions.size;
      exerciseUsageMap.set(exIdStr, usage);
    }

    // Sort: 1. Higher activation % first, 2. Used exercises first, 3. Most recently used, 4. Alphabetical
    const sortedExercises = matchedExercises.sort((a: any, b: any) => {
      const actA = exerciseActivationMap.get(String(a._id)) ?? 0;
      const actB = exerciseActivationMap.get(String(b._id)) ?? 0;
      if (actB !== actA) return actB - actA;

      const usageA = exerciseUsageMap.get(String(a._id));
      const usageB = exerciseUsageMap.get(String(b._id));

      const usedA = (usageA?.totalSets ?? 0) > 0;
      const usedB = (usageB?.totalSets ?? 0) > 0;
      if (usedA !== usedB) return usedA ? -1 : 1;

      const lastA = usageA?.lastUsedAt ?? 0;
      const lastB = usageB?.lastUsedAt ?? 0;
      if (lastB !== lastA) return lastB - lastA;

      return a.name.localeCompare(b.name);
    });

    function formatRelativeDate(timestamp: number): string {
      const diffMs = Date.now() - timestamp;
      const diffDays = Math.floor(diffMs / (1000 * 60 * 60 * 24));
      if (diffDays <= 0) return "Today";
      if (diffDays === 1) return "Yesterday";
      if (diffDays < 7) return `${diffDays} days ago`;
      if (diffDays <= 21) {
        const weeks = Math.floor(diffDays / 7);
        return weeks === 1 ? "1 week ago" : `${weeks} weeks ago`;
      }
      return new Date(timestamp).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
    }

    return sortedExercises.slice(0, limit).map((exercise: any) => {
      const usage = exerciseUsageMap.get(String(exercise._id));
      const actPercent = exerciseActivationMap.get(String(exercise._id)) ?? 100;
      let usageInfo = "Not used yet";
      let bestPerformance: string | null = null;

      if (usage && usage.lastUsedAt) {
        const timeStr = formatRelativeDate(usage.lastUsedAt);
        if (usage.bestSet && usage.bestSet.weightLb > 0) {
          bestPerformance = `${usage.bestSet.reps}@${usage.bestSet.weightLb}lb`;
          usageInfo = `${timeStr} · Best: ${bestPerformance}`;
        } else if (usage.totalSets > 0) {
          usageInfo = `${timeStr} · ${usage.totalSets} sets`;
        } else {
          usageInfo = timeStr;
        }
      }

      return {
        id: exercise._id,
        link: appLink("exercises", exercise._id),
        name: exercise.name,
        exerciseType: exercise.exerciseType,
        icon: exercise.icon ?? null,
        activationPercent: actPercent,
        lastUsedAt: usage?.lastUsedAt ? new Date(usage.lastUsedAt).toISOString() : null,
        totalSets: usage?.totalSets ?? 0,
        bestPerformance,
        usageInfo,
      };
    });
  },
});

export const exerciseDetails = query({
  args: { caller: mcpCallerValidator, exerciseName: v.string() },
  returns: v.union(v.null(), v.object({
    id: v.id("exercises"), link: v.string(), name: v.string(), exerciseType: v.string(),
    description: v.union(v.string(), v.null()),
    muscles: v.array(v.object({ muscle: v.string(), category: v.union(v.string(), v.null()), activationPercent: v.number() })),
  })),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return null;
    const exercise = await findExercise(ctx, userId, args.exerciseName);
    if (!exercise) return null;
    return {
      id: exercise._id,
      link: appLink("exercises", exercise._id),
      name: exercise.name,
      exerciseType: exercise.exerciseType,
      description: exercise.description ?? null,
      muscles: await exerciseMuscleDetails(ctx, exercise._id),
    };
  },
});

export const exerciseProgress = query({
  args: {
    caller: mcpCallerValidator,
    exerciseName: v.string(),
    exerciseId: v.optional(v.id("exercises")),
    limit: v.optional(v.number()),
    days: v.optional(v.number()),
    startDate: v.optional(v.string()),
    endDate: v.optional(v.string()),
  },
  returns: v.union(v.null(), v.object({
    exercise: v.object({
      id: v.id("exercises"), link: v.string(), name: v.string(), exerciseType: v.string(),
      description: v.union(v.string(), v.null()),
      muscles: v.array(v.object({ muscle: v.string(), category: v.union(v.string(), v.null()), activationPercent: v.number() })),
    }),
    summary: v.object({
      sessions: v.number(), totalSets: v.number(), totalVolumeLb: v.number(),
      averageSetsPerSession: v.number(), lastPerformedAt: v.union(v.string(), v.null()),
    }),
    bestStrengthSet: v.union(v.null(), v.object({ weightLb: v.number(), reps: v.number(), date: v.string() })),
    history: v.array(v.object({
      sessionId: v.string(), link: v.string(), date: v.string(), title: v.union(v.string(), v.null()), sets: v.array(v.any()),
    })),
    coverage: v.object({
      startDate: v.union(v.string(), v.null()), endDate: v.union(v.string(), v.null()),
      matchingSessions: v.number(), returnedSessions: v.number(), truncated: v.boolean(),
    }),
  })),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return null;

    const exercise = args.exerciseId
      ? await ctx.db.get(args.exerciseId)
      : await findExercise(ctx, userId, args.exerciseName);
    if (!exercise || exercise.isArchived) return null;

    if (args.days !== undefined && (!Number.isFinite(args.days) || args.days <= 0)) {
      throw new Error("days must be a positive number.");
    }
    if (args.limit !== undefined && (!Number.isInteger(args.limit) || args.limit < 1)) {
      throw new Error("limit must be a positive integer.");
    }
    // Tool callers sometimes include optional date arguments as empty strings.
    // Treat blanks as omitted filters while still rejecting invalid nonblank dates.
    const startDate = args.startDate?.trim() || undefined;
    const endDate = args.endDate?.trim() || undefined;
    const since = startDate !== undefined
      ? Date.parse(startDate)
      : args.days !== undefined ? Date.now() - args.days * 86400000 : undefined;
    const until = endDate !== undefined ? Date.parse(endDate) : undefined;
    if ((since !== undefined && !Number.isFinite(since)) || (until !== undefined && !Number.isFinite(until))) {
      throw new Error("startDate and endDate must be valid ISO dates.");
    }
    if (since !== undefined && until !== undefined && since >= until) {
      throw new Error("endDate must be after startDate (endDate is exclusive).");
    }
    const hasRange = since !== undefined || until !== undefined;
    const sessionRows = await ctx.db
      .query("gymSessions")
      .withIndex("by_user_status_started_at", (q) => {
        const range = q.eq("userId", userId).eq("status", "completed");
        if (since !== undefined && until !== undefined) return range.gte("startedAt", since).lt("startedAt", until);
        if (since !== undefined) return range.gte("startedAt", since);
        if (until !== undefined) return range.lt("startedAt", until);
        return range;
      })
      .order("desc")
      .collect();
    const history: Array<{ sessionId: string; link: string; date: string; title: string | null; sets: unknown[] }> = [];
    const historyLimit = args.limit ?? (hasRange ? Infinity : 12);
    let totalSessions = 0;
    let totalSets = 0;
    let totalVolumeLb = 0;
    let best: { weightLb: number; reps: number; date: string } | null = null;

    for (const session of sessionRows) {
      const sessionExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session_exercise", (q) =>
          q.eq("sessionId", session._id).eq("exerciseId", exercise._id),
        )
        .collect();
      const sets = [] as unknown[];
      for (const sessionExercise of sessionExercises) {
        const rows = await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise_order", (q) => q.eq("sessionExerciseId", sessionExercise._id))
          .collect();
        sets.push(...rows.map((set) => ({
          order: set.order,
          metrics: set.metrics,
          notes: set.notes ?? null,
          startedAt: set.startedAt ?? null,
        })));
      }
      if (sets.length === 0) continue;
      totalSessions += 1;
      totalSets += sets.length;
      for (const set of sets as Array<{ metrics: any }>) {
        if (set.metrics?.kind === "strength") {
          const reps = Number(set.metrics.reps ?? 0);
          const weightLb = Number(set.metrics.weightLb ?? 0);
          totalVolumeLb += reps * weightLb;
          if (!best || weightLb > best.weightLb || (weightLb === best.weightLb && reps > best.reps)) {
            best = { weightLb, reps, date: new Date(session.startedAt).toISOString() };
          }
        }
      }
      if (history.length < historyLimit) {
        history.push({ sessionId: session._id, link: appLink("sessions", session._id), date: new Date(session.startedAt).toISOString(), title: session.title ?? null, sets });
      }
    }

    return {
      exercise: { id: exercise._id, link: appLink("exercises", exercise._id), name: exercise.name, exerciseType: exercise.exerciseType, description: exercise.description ?? null, muscles: await exerciseMuscleDetails(ctx, exercise._id) },
      summary: { sessions: totalSessions, totalSets, totalVolumeLb: Math.round(totalVolumeLb * 10) / 10, averageSetsPerSession: totalSessions > 0 ? Math.round((totalSets / totalSessions) * 10) / 10 : 0, lastPerformedAt: history[0]?.date ?? null },
      bestStrengthSet: best,
      history,
      coverage: {
        startDate: since === undefined ? null : new Date(since).toISOString(),
        endDate: until === undefined ? null : new Date(until).toISOString(),
        matchingSessions: totalSessions,
        returnedSessions: history.length,
        truncated: history.length < totalSessions,
      },
    };
  },
});

export const trainingLoad = query({
  args: { caller: mcpCallerValidator, days: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return null;
    const days = Math.max(1, Math.min(Math.floor(args.days ?? 28), 365));
    const since = Date.now() - days * 24 * 60 * 60 * 1000;
    const sessions = (await ctx.db
      .query("gymSessions")
      .withIndex("by_user_started_at", (q) => q.eq("userId", userId).gte("startedAt", since))
      .collect()).filter((session) => session.status === "completed");
    let totalSets = 0;
    let totalVolumeLb = 0;
    let totalDurationMinutes = 0;
    for (const session of sessions) {
      totalVolumeLb += session.totalVolumeLb ?? 0;
      totalDurationMinutes += session.totalDurationMinutes ?? 0;
      const sessionExercises = await ctx.db.query("sessionExercises").withIndex("by_session", (q) => q.eq("sessionId", session._id)).collect();
      for (const sessionExercise of sessionExercises) {
        const sets = await ctx.db.query("exerciseSets").withIndex("by_session_exercise", (q) => q.eq("sessionExerciseId", sessionExercise._id)).collect();
        totalSets += sets.filter((set) => set.metrics && set.metrics.kind !== undefined).length;
      }
    }
    return {
      days,
      since: new Date(since).toISOString(),
      sessions: sessions.length,
      averageSessionsPerWeek: Math.round((sessions.length * 7 / days) * 10) / 10,
      totalSets,
      totalVolumeLb: Math.round(totalVolumeLb * 10) / 10,
      totalDurationMinutes: Math.round(totalDurationMinutes * 10) / 10,
      sessionDates: sessions.sort((a, b) => b.startedAt - a.startedAt).map((session) => new Date(session.startedAt).toISOString()),
    };
  },
});

export const weeklyFocus = query({
  args: {
    caller: mcpCallerValidator,
    days: v.optional(v.number()),
    period: v.optional(v.literal("thisWeek")),
    timeZone: v.optional(v.string()),
  },
  returns: v.union(v.null(), v.array(v.object({
    id: v.id("muscleGroupCategories"),
    name: v.string(),
    targetSets: v.number(),
    currentSets: v.number(),
    remainingSets: v.number(),
    lastTrainedAt: v.union(v.string(), v.null()),
  }))),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return null;
    const days = Math.max(1, Math.min(Math.floor(args.days ?? 7), 31));
    const end = Date.now();
    const start = args.period === "thisWeek"
      ? weekStart(end, resolveCoachTimeZone(args.timeZone), 1)
      : end - days * 24 * 60 * 60 * 1000;
    const [categories, goals, muscles, activations, sessions] = await Promise.all([
      ctx.db.query("muscleGroupCategories").withIndex("by_order").collect(),
      ctx.db.query("userGoals").withIndex("by_user_active", (q) => q.eq("userId", userId).eq("isActive", true)).collect(),
      ctx.db.query("muscleGroups").collect(),
      ctx.db.query("exerciseMuscleActivations").collect(),
      ctx.db.query("gymSessions").withIndex("by_user_status_started_at", (q) =>
        q.eq("userId", userId).eq("status", "completed").gte("startedAt", start).lt("startedAt", end),
      ).take(101),
    ]);
    if (sessions.length > 100) throw new Error("Too many workouts for this period. Choose a shorter period.");
    const categoryByMuscle = new Map(muscles.filter((muscle) => muscle.categoryId).map((muscle) => [String(muscle._id), String(muscle.categoryId)]));
    const activationsByExercise = new Map<string, typeof activations>();
    for (const activation of activations) {
      const existing = activationsByExercise.get(String(activation.exerciseId)) ?? [];
      existing.push(activation);
      activationsByExercise.set(String(activation.exerciseId), existing);
    }
    const goalByCategory = new Map(goals.filter((goal) => goal.goalType === "muscle" && goal.categoryId).map((goal) => [String(goal.categoryId), goal.targetValue]));
    const currentByCategory = new Map<string, number>();
    const lastTrainedByCategory = new Map<string, number>();
    for (const session of sessions) {
      const sessionExercises = await ctx.db.query("sessionExercises").withIndex("by_session", (q) => q.eq("sessionId", session._id)).collect();
      for (const sessionExercise of sessionExercises) {
        const categoryCounts = new Map<string, number>();
        for (const activation of activationsByExercise.get(String(sessionExercise.exerciseId)) ?? []) {
          const categoryId = categoryByMuscle.get(String(activation.muscleGroupId));
          if (categoryId) categoryCounts.set(categoryId, Math.max(categoryCounts.get(categoryId) ?? 0, activation.activationPercent ?? 100));
        }
        const categoryId = [...categoryCounts.entries()].sort((a, b) => b[1] - a[1])[0]?.[0];
        if (!categoryId) continue;
        const sets = await ctx.db.query("exerciseSets").withIndex("by_session_exercise", (q) => q.eq("sessionExerciseId", sessionExercise._id)).collect();
        const meaningfulSets = sets.filter((set) => {
          const metrics = set.metrics as any;
          if (metrics?.kind === "strength") return (metrics.reps ?? 0) > 0 || (metrics.weightLb ?? 0) > 0;
          if (metrics?.kind === "holds") return (metrics.durationSeconds ?? 0) > 0;
          if (metrics?.kind === "cardio") return (metrics.durationMinutes ?? 0) > 0 || (metrics.distanceMiles ?? 0) > 0;
          if (metrics?.kind === "activity") return (metrics.durationMinutes ?? 0) > 0;
          return false;
        }).length;
        if (meaningfulSets > 0) {
          currentByCategory.set(categoryId, (currentByCategory.get(categoryId) ?? 0) + meaningfulSets);
          lastTrainedByCategory.set(categoryId, Math.max(lastTrainedByCategory.get(categoryId) ?? 0, session.startedAt));
        }
      }
    }
    return categories.map((category) => {
      const id = String(category._id);
      const targetSets = goalByCategory.get(id) ?? category.goalSetsPerWeek;
      const currentSets = currentByCategory.get(id) ?? 0;
      return {
        id: category._id,
        name: category.name,
        targetSets,
        currentSets,
        remainingSets: Math.max(0, targetSets - currentSets),
        lastTrainedAt: lastTrainedByCategory.has(id) ? new Date(lastTrainedByCategory.get(id)!).toISOString() : null,
      };
    }).sort((a, b) => b.remainingSets - a.remainingSets);
  },
});

const muscleOverviewExerciseValidator = v.object({
  exerciseId: v.id("exercises"),
  exerciseName: v.string(),
  activationPercent: v.number(),
  directSets: v.number(),
  weightedSets: v.number(),
});

const muscleOverviewMuscleValidator = v.object({
  id: v.id("muscleGroups"),
  name: v.string(),
  categoryId: v.union(v.id("muscleGroupCategories"), v.null()),
  categoryName: v.union(v.string(), v.null()),
  directSets: v.number(),
  weightedSets: v.number(),
  targetSets: v.null(),
  remainingSets: v.null(),
  categoryTargetSets: v.union(v.number(), v.null()),
  categoryCurrentSets: v.union(v.number(), v.null()),
  categoryRemainingSets: v.union(v.number(), v.null()),
  lastTrainedAt: v.union(v.string(), v.null()),
  exercises: v.array(muscleOverviewExerciseValidator),
});

const muscleOverviewResultValidator = v.union(
  v.null(),
  v.object({
    days: v.number(),
    since: v.string(),
    directSetThresholdPercent: v.number(),
    includeUnfinishedSession: v.boolean(),
    unfinishedSessionIncluded: v.boolean(),
    perMuscleTargetsSupported: v.literal(false),
    categoryTargetPeriodDays: v.literal(7),
    lastTrainedOlderSessionLimit: v.number(),
    targetsNote: v.string(),
    muscles: v.array(muscleOverviewMuscleValidator),
  }),
);

/**
 * Per-muscle rolling window for the MCP catalog.
 * Returns null when the caller is not a known user.
 * Individual muscles have no stored set targets; categoryTargetSets is the weekly category goal.
 */
export const muscleOverview = query({
  args: {
    caller: mcpCallerValidator,
    days: v.optional(v.number()),
    directSetThresholdPercent: v.optional(v.number()),
    includeUnfinishedSession: v.optional(v.boolean()),
  },
  returns: muscleOverviewResultValidator,
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return null;

    const loaded = await loadMuscleOverviewForUser(ctx, {
      userId,
      now: Date.now(),
      days: args.days,
      directSetThresholdPercent: args.directSetThresholdPercent,
      includeUnfinishedSession: args.includeUnfinishedSession,
    });
    return loaded.overview;
  },
});

const RECOMMENDATION_WINDOW_DAYS = 7;
const RECOMMENDATION_HISTORY_DAYS = 90;
const RECOMMENDATION_RECOVERY_GUARD_MS = 48 * 60 * 60 * 1000;
const RECOMMENDATION_DAY_MS = 24 * 60 * 60 * 1000;
const RECOMMENDATION_TOP_REPS = 12;
const RECOMMENDATION_BOTTOM_REPS = 8;

function isMeaningfulSetForRecommendation(metrics: any): boolean {
  if (!metrics || typeof metrics.kind !== "string") return false;
  if (metrics.kind === "strength") return (metrics.reps ?? 0) > 0 || (metrics.weightLb ?? 0) > 0;
  if (metrics.kind === "holds") return (metrics.durationSeconds ?? 0) > 0;
  if (metrics.kind === "cardio") return (metrics.durationMinutes ?? 0) > 0 || (metrics.distanceMiles ?? 0) > 0;
  if (metrics.kind === "activity") return (metrics.durationMinutes ?? 0) > 0;
  return false;
}

function roundUpToIncrement(value: number, step: number): number {
  return Math.ceil(value / step - 1e-9) * step;
}

function describeStrengthSets(sets: Array<{ reps: number; weightLb: number }>): string | null {
  if (sets.length === 0) return null;
  const first = sets[0];
  if (sets.every((set) => set.reps === first.reps && set.weightLb === first.weightLb)) {
    return `${sets.length}x${first.reps}${first.weightLb > 0 ? `@${first.weightLb}lb` : " (bodyweight)"}`;
  }
  return sets.map((set) => `${set.reps}${set.weightLb > 0 ? `@${set.weightLb}lb` : ""}`).join(", ");
}

/**
 * Broad workout-planning evidence: category targets, recent training, and
 * deduplicated exercise options. The receiver chooses priorities and volume.
 */
export const workoutRecommendation = internalQuery({
  args: { caller: mcpCallerValidator, maxExercises: v.optional(v.number()), asOf: v.optional(v.number()) },
  returns: v.union(v.null(), v.object({
    windowDays: v.number(), historyDays: v.number(), completedSessionsAnalyzed: v.number(), recoveryHours: v.number(),
    warnings: v.array(v.string()),
    coverage: v.object({ totalCandidates: v.number(), returnedCandidates: v.number(), truncated: v.boolean() }),
    focus: v.array(v.object({
      id: v.id("muscleGroupCategories"), trainedRecently: v.boolean(), priority: v.number(),
      name: v.string(), targetSets: v.number(), currentSets: v.number(), remainingSets: v.number(),
      lastTrainedAt: v.union(v.string(), v.null()), daysSinceTrained: v.union(v.number(), v.null()), reason: v.string(),
    })),
    plan: v.array(v.object({
      link: v.string(),
      exerciseId: v.id("exercises"), exerciseName: v.string(), exerciseType: v.string(), muscle: v.string(),
      trainedRecently: v.boolean(), hasHistory: v.boolean(), sessionCount: v.number(),
      lastPerformance: v.array(v.any()),
      categoryActivations: v.array(v.object({ id: v.id("muscleGroupCategories"), name: v.string(), activationPercent: v.number() })),
      activationPercent: v.number(), lastPerformedAt: v.union(v.string(), v.null()), lastSets: v.union(v.string(), v.null()),
      suggestedSets: v.number(), suggestedReps: v.union(v.number(), v.null()), suggestedWeightLb: v.union(v.number(), v.null()),
      suggestedDurationSeconds: v.optional(v.number()), suggestedDurationMinutes: v.optional(v.number()), overload: v.string(),
    })),
  })),
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) return null;
    const maxExercises = args.maxExercises ?? 100;
    if (!Number.isInteger(maxExercises) || maxExercises < 1 || maxExercises > 200) {
      throw new Error("maxExercises must be an integer between 1 and 200.");
    }
    const now = args.asOf ?? Date.now();
    const windowStart = now - RECOMMENDATION_WINDOW_DAYS * RECOMMENDATION_DAY_MS;
    const historyStart = now - RECOMMENDATION_HISTORY_DAYS * RECOMMENDATION_DAY_MS;

    // Fail explicitly rather than treating a partial history as a complete one.
    let reads = 0;
    const bounded = async <T>(query: { take: (n: number) => Promise<T[]> }, limit: number): Promise<T[]> => {
      const available = Math.min(limit, 12000 - reads);
      if (available <= 0) throw new Error("Recommendation read limit exceeded; use weekly focus and exercise progress.");
      const rows = await query.take(available + 1);
      reads += rows.length;
      if (rows.length > available) throw new Error("Recommendation read limit exceeded; use weekly focus and exercise progress.");
      return rows;
    };
    const [categories, goals, muscles, activations, sessions, allExercises] = await Promise.all([
      bounded(ctx.db.query("muscleGroupCategories").withIndex("by_order"), 256),
      bounded(ctx.db.query("userGoals").withIndex("by_user_active", (q: any) => q.eq("userId", userId).eq("isActive", true)), 256),
      bounded(ctx.db.query("muscleGroups"), 512),
      bounded(ctx.db.query("exerciseMuscleActivations"), 4000),
      bounded(ctx.db.query("gymSessions").withIndex("by_user_status_started_at", (q) => q.eq("userId", userId).eq("status", "completed").gte("startedAt", historyStart).lte("startedAt", now)).order("desc"), 120),
      bounded(ctx.db.query("exercises").withIndex("by_name"), 1000),
    ]);
    const categoryByMuscle = new Map(muscles.filter((muscle: any) => muscle.categoryId).map((muscle: any) => [String(muscle._id), String(muscle.categoryId)]));
    const muscleIdsByCategory = new Map<string, Set<string>>();
    for (const muscle of muscles as any[]) {
      if (!muscle.categoryId) continue;
      const key = String(muscle.categoryId);
      const existing = muscleIdsByCategory.get(key) ?? new Set<string>();
      existing.add(String(muscle._id));
      muscleIdsByCategory.set(key, existing);
    }
    const activationsByExercise = new Map<string, typeof activations>();
    for (const activation of activations) {
      const existing = activationsByExercise.get(String(activation.exerciseId)) ?? [];
      existing.push(activation);
      activationsByExercise.set(String(activation.exerciseId), existing);
    }
    const goalByCategory = new Map(goals.filter((goal: any) => goal.goalType === "muscle" && goal.categoryId).map((goal: any) => [String(goal.categoryId), goal.targetValue]));

    const currentByCategory = new Map<string, number>();
    const lastTrainedByCategory = new Map<string, number>();
    const exerciseHistory = new Map<string, { sessionCount: number; lastUsedAt: number; metrics: any[] }>();
    for (const session of sessions) {
      const sessionExercises = await bounded(ctx.db.query("sessionExercises").withIndex("by_session", (q) => q.eq("sessionId", session._id)), 100);
      const sessionSets = await bounded(ctx.db.query("exerciseSets").withIndex("by_session_order", (q) => q.eq("sessionId", session._id)), 1000);
      const exerciseIdByRow = new Map(sessionExercises.map(row => [row._id, row.exerciseId]));
      const setCountByRow = new Map<Id<"sessionExercises">, number>();
      const metricsByExercise = new Map<Id<"exercises">, typeof sessionSets[number]["metrics"][]>();
      for (const set of sessionSets) {
        const exerciseId = exerciseIdByRow.get(set.sessionExerciseId);
        if (!exerciseId || !isMeaningfulSetForRecommendation(set.metrics)) continue;
        setCountByRow.set(set.sessionExerciseId, (setCountByRow.get(set.sessionExerciseId) ?? 0) + 1);
        const metrics = metricsByExercise.get(exerciseId) ?? [];
        metrics.push(set.metrics);
        metricsByExercise.set(exerciseId, metrics);
      }
      const seenExercises = new Set<string>();
      for (const sessionExercise of sessionExercises) {
        const exerciseId = String(sessionExercise.exerciseId);
        const setCount = setCountByRow.get(sessionExercise._id) ?? 0;
        if (setCount === 0) continue;
        if (!seenExercises.has(exerciseId)) {
          seenExercises.add(exerciseId);
          const previous = exerciseHistory.get(exerciseId);
          exerciseHistory.set(exerciseId, {
            sessionCount: (previous?.sessionCount ?? 0) + 1,
            lastUsedAt: previous?.lastUsedAt ?? session.startedAt,
            metrics: previous?.metrics ?? metricsByExercise.get(sessionExercise.exerciseId) ?? [],
          });
        }
        const categoryCounts = new Map<string, number>();
        for (const activation of activationsByExercise.get(String(sessionExercise.exerciseId)) ?? []) {
          const categoryId = categoryByMuscle.get(String(activation.muscleGroupId));
          if (categoryId) categoryCounts.set(categoryId, Math.max(categoryCounts.get(categoryId) ?? 0, activation.activationPercent ?? 100));
        }
        for (const [id, activation] of categoryCounts) {
          if (activation >= 50) lastTrainedByCategory.set(id, Math.max(lastTrainedByCategory.get(id) ?? 0, session.startedAt));
        }
        const categoryId = [...categoryCounts.entries()].sort((a, b) => b[1] - a[1])[0]?.[0];
        if (!categoryId) continue;
        if (session.startedAt >= windowStart) {
          currentByCategory.set(categoryId, (currentByCategory.get(categoryId) ?? 0) + setCount);
        }
      }
    }

    const scored = categories
      .map((category: any) => {
        const id = String(category._id);
        const targetSets = goalByCategory.get(id) ?? category.goalSetsPerWeek;
        const currentSets = currentByCategory.get(id) ?? 0;
        const lastTrainedAt = lastTrainedByCategory.get(id) ?? null;
        const daysSinceTrained = lastTrainedAt === null ? null : Math.floor((now - lastTrainedAt) / RECOMMENDATION_DAY_MS);
        const remainingSets = Math.max(0, targetSets - currentSets);
        const staleness = daysSinceTrained ?? 30;
        return {
          id: category._id,
          name: category.name,
          targetSets,
          currentSets,
          remainingSets,
          lastTrainedAt: lastTrainedAt ? new Date(lastTrainedAt).toISOString() : null,
          daysSinceTrained,
          trainedRecently: lastTrainedAt !== null && now - lastTrainedAt < RECOMMENDATION_RECOVERY_GUARD_MS,
          priority: remainingSets * (1 + Math.min(staleness, 14) / 7),
        };
      })
      .sort((a: any, b: any) => b.priority - a.priority);

    const focus = scored;

    const exerciseById = new Map<string, any>(allExercises.filter((exercise: any) => !exercise.isArchived).map((exercise: any) => [String(exercise._id), exercise]));
    const plan: any[] = [];
    const selectedExerciseIds = new Set<string>();
    for (const focusMuscle of focus) {
      const muscleIds = muscleIdsByCategory.get(String(focusMuscle.id)) ?? new Set<string>();
      const activationByExercise = new Map<string, number>();
      const collectCandidates = (threshold: number) => {
        for (const [exerciseId, exerciseActivations] of activationsByExercise) {
          if (activationByExercise.has(exerciseId) || !exerciseById.has(exerciseId) || selectedExerciseIds.has(exerciseId)) continue;
          let best = 0;
          for (const activation of exerciseActivations) {
            if (muscleIds.has(String(activation.muscleGroupId))) best = Math.max(best, activation.activationPercent ?? 100);
          }
          if (best >= threshold) activationByExercise.set(exerciseId, best);
        }
      };
      collectCandidates(25);

      const candidates: any[] = [];
      for (const [exerciseId, activationPercent] of activationByExercise) {
        const exercise = exerciseById.get(exerciseId)!;
        const history = exerciseHistory.get(exerciseId);
        const lastUsedAt = history?.lastUsedAt ?? null;
        const lastStrengthSets = (history?.metrics ?? [])
          .filter((metrics) => metrics.kind === "strength" && Number.isFinite(metrics.reps) && metrics.reps > 0
            && (metrics.weightLb === undefined || (Number.isFinite(metrics.weightLb) && metrics.weightLb >= 0)))
          .map((metrics) => ({ reps: metrics.reps, weightLb: metrics.weightLb ?? 0 }));
        const lastSessionSetCount = history?.metrics.length ?? 0;
        const hasHistory = Boolean(history);
        candidates.push({
          exercise,
          activationPercent,
          lastUsedAt,
          lastStrengthSets,
          lastMetrics: history?.metrics ?? [],
          lastSessionSetCount,
          hasHistory,
          sessionCount: history?.sessionCount ?? 0,
          trainedRecently: lastUsedAt !== null && now - lastUsedAt < RECOMMENDATION_RECOVERY_GUARD_MS,
        });
      }

      candidates.sort((a: any, b: any) =>
        (Number(b.hasHistory) - Number(a.hasHistory))
        || (Number(a.trainedRecently) - Number(b.trainedRecently))
        || (b.sessionCount - a.sessionCount)
        || (b.activationPercent - a.activationPercent)
        || ((a.lastUsedAt ?? 0) - (b.lastUsedAt ?? 0))
        || a.exercise.name.localeCompare(b.exercise.name));

      for (const candidate of candidates) {
        selectedExerciseIds.add(String(candidate.exercise._id));
        const type = candidate.exercise.exerciseType;
        if (["cardio", "activity", "holds"].includes(type)) {
          const metric = type === "holds" ? "durationSeconds" : "durationMinutes";
          const durations = candidate.lastMetrics.filter((item: any) => item.kind === type)
            .map((item: any) => item[metric]).filter((value: any) => Number.isFinite(value) && value > 0);
          plan.push({
            exerciseId: candidate.exercise._id, exerciseName: candidate.exercise.name, exerciseType: type,
            muscle: focusMuscle.name, activationPercent: candidate.activationPercent,
            lastPerformedAt: candidate.lastUsedAt === null ? null : new Date(candidate.lastUsedAt).toISOString(),
            lastSets: null, suggestedSets: Math.max(1, Math.min(candidate.lastSessionSetCount || 1, 6)),
            suggestedReps: null, suggestedWeightLb: null,
            [type === "holds" ? "suggestedDurationSeconds" : "suggestedDurationMinutes"]:
              durations.length ? Math.min(...durations) : type === "holds" ? 20 : 10,
            overload: durations.length ? "Repeat the shortest logged duration before increasing it." : "No duration history — start easy and adjust to comfort.",
          });
          continue;
        }
        const sets = candidate.lastStrengthSets;
        if (sets.length === 0) {
          plan.push({
            exerciseId: candidate.exercise._id,
            exerciseName: candidate.exercise.name,
            exerciseType: type,
            muscle: focusMuscle.name,
            activationPercent: candidate.activationPercent,
            lastPerformedAt: candidate.lastUsedAt ? new Date(candidate.lastUsedAt).toISOString() : null,
            lastSets: null,
            suggestedSets: 3,
            suggestedReps: 10,
            suggestedWeightLb: null,
            overload: candidate.hasHistory
              ? "No rep/weight history to progress from — match your last session."
              : "New movement — start with a weight you could do 2 more reps with.",
          });
          continue;
        }
        const weightCounts = new Map<number, number>();
        for (const set of sets) weightCounts.set(set.weightLb, (weightCounts.get(set.weightLb) ?? 0) + 1);
        const workingWeight = [...weightCounts.entries()].sort((a, b) => b[1] - a[1] || b[0] - a[0])[0][0];
        const workingReps = Math.min(...sets.filter((set: { reps: number; weightLb: number }) => set.weightLb === workingWeight).map((set: { reps: number; weightLb: number }) => set.reps));
        const setCount = Math.max(1, Math.min(sets.length, 6));
        if (workingWeight <= 0) {
          const reps = workingReps >= 20 ? workingReps : workingReps + 1;
          plan.push({
            exerciseId: candidate.exercise._id,
            exerciseName: candidate.exercise.name,
            exerciseType: type,
            muscle: focusMuscle.name,
            activationPercent: candidate.activationPercent,
            lastPerformedAt: candidate.lastUsedAt ? new Date(candidate.lastUsedAt).toISOString() : null,
            lastSets: describeStrengthSets(sets),
            suggestedSets: setCount,
            suggestedReps: reps,
            suggestedWeightLb: 0,
            overload: workingReps >= 20
              ? "High reps — add load (vest/belt) or a harder variation."
              : `+1 rep over the lowest working set (${workingReps} → ${reps} bodyweight).`,
          });
        } else if (workingReps >= RECOMMENDATION_TOP_REPS) {
          const weight = roundUpToIncrement(workingWeight + (workingWeight >= 100 ? 5 : 2.5), 2.5);
          plan.push({
            exerciseId: candidate.exercise._id,
            exerciseName: candidate.exercise.name,
            exerciseType: type,
            muscle: focusMuscle.name,
            activationPercent: candidate.activationPercent,
            lastPerformedAt: candidate.lastUsedAt ? new Date(candidate.lastUsedAt).toISOString() : null,
            lastSets: describeStrengthSets(sets),
            suggestedSets: setCount,
            suggestedReps: RECOMMENDATION_BOTTOM_REPS,
            suggestedWeightLb: weight,
            overload: `All working sets reached the top of the rep range — +${Math.round((weight - workingWeight) * 10) / 10}lb (${workingWeight} → ${weight}lb).`,
          });
        } else {
          plan.push({
            exerciseId: candidate.exercise._id,
            exerciseName: candidate.exercise.name,
            exerciseType: type,
            muscle: focusMuscle.name,
            activationPercent: candidate.activationPercent,
            lastPerformedAt: candidate.lastUsedAt ? new Date(candidate.lastUsedAt).toISOString() : null,
            lastSets: describeStrengthSets(sets),
            suggestedSets: setCount,
            suggestedReps: workingReps + 1,
            suggestedWeightLb: workingWeight,
            overload: `+1 rep over the lowest working set (${workingReps} → ${workingReps + 1} @ ${workingWeight}lb).`,
          });
        }
      }
    }

    return {
      windowDays: RECOMMENDATION_WINDOW_DAYS,
      historyDays: RECOMMENDATION_HISTORY_DAYS,
      coverage: { totalCandidates: plan.length, returnedCandidates: Math.min(plan.length, maxExercises), truncated: plan.length > maxExercises },
      completedSessionsAnalyzed: sessions.length,
      recoveryHours: 48,
      warnings: [
        "Options are evidence for the receiving agent to prioritize, not a prescribed workout. Recent training and target deficits are signals, not exclusions.",
        "Recent training is a scheduling signal, not a measure of physical recovery. Adjust for soreness, equipment, and available time.",
        ...(plan.length === 0 ? ["No eligible exercises with at least 25% category activation were found."] : []),
        ...(plan.length > maxExercises ? ["Exercise options were capped; increase maxExercises (up to 200) for more options."] : []),
      ],
      focus: focus.map((item: any) => ({
        id: item.id, trainedRecently: item.trainedRecently, priority: item.priority,
        name: item.name,
        targetSets: item.targetSets,
        currentSets: item.currentSets,
        remainingSets: item.remainingSets,
        lastTrainedAt: item.lastTrainedAt,
        daysSinceTrained: item.daysSinceTrained,
        reason: item.lastTrainedAt
          ? `${item.currentSets}/${item.targetSets} sets in the last ${RECOMMENDATION_WINDOW_DAYS}d · last trained ${item.daysSinceTrained}d ago`
          : `${item.currentSets}/${item.targetSets} sets in the last ${RECOMMENDATION_WINDOW_DAYS}d · not trained recently`,
      })),
      plan: plan.slice(0, maxExercises).map((item) => {
        const history = exerciseHistory.get(String(item.exerciseId));
        const categoryActivations = categories.flatMap((category) => {
          const ids = muscleIdsByCategory.get(String(category._id));
          const activationPercent = Math.max(0, ...(activationsByExercise.get(String(item.exerciseId)) ?? [])
            .filter((activation) => ids?.has(String(activation.muscleGroupId)))
            .map((activation) => activation.activationPercent ?? 100));
          return activationPercent > 0 ? [{ id: category._id, name: category.name, activationPercent }] : [];
        });
        return { ...item, categoryActivations, link: appLink("exercises", item.exerciseId),
          trainedRecently: history !== undefined && now - history.lastUsedAt < RECOMMENDATION_RECOVERY_GUARD_MS,
          hasHistory: history !== undefined, sessionCount: history?.sessionCount ?? 0,
          lastPerformance: history?.metrics ?? [],
        };
      }),
    };
  },
});

/** Shared data provider; external metrics never require a SGym training query. */
async function resolveBodymapMap(
  ctx: any,
  userId: Id<"users">,
  map: {
    title?: string;
    gender?: "male" | "female";
    data?: MuscleData[];
    exerciseName?: string;
    period?: { start: string; end: string };
    days?: number;
    workouts?: number;
  },
  now: number,
  budget = { used: 0 },
): Promise<BodyMap> {
  const sources =
    Number(map.data !== undefined) +
    Number(map.exerciseName !== undefined) +
    Number(map.period !== undefined);
  if (sources > 1)
    throw new Error(
      "Each map must use one source: data, exerciseName, or period.",
    );
  if (map.data !== undefined)
    return {
      title: map.title ?? "Muscle map",
      gender: map.gender ?? "male",
      data: map.data,
      ...(map.days === undefined ? {} : { days: map.days }),
      ...(map.workouts === undefined ? {} : { workouts: map.workouts }),
    };
  if (map.exerciseName !== undefined) {
    const exercise = await findExercise(ctx, userId, map.exerciseName);
    if (!exercise)
      throw new Error(`No exercise found matching "${map.exerciseName}".`);
    const muscles = await exerciseMuscleDetails(ctx, exercise._id);
    const rows = new Map<string, MuscleData>();
    for (const muscle of muscles)
      for (const muscleId of canonicalMuscleIds(muscle.muscle)) {
        const value = muscle.activationPercent;
        if (!rows.has(muscleId) || rows.get(muscleId)!.value < value)
          rows.set(muscleId, { muscleId, value, label: "Activation (%)" });
      }
    return {
      title: map.title ?? exercise.name,
      gender: map.gender ?? "male",
      data: [...rows.values()],
    };
  }
  const result = await loadBodymapActivation(
    ctx,
    userId,
    bodymapPeriod(map.period, map.days, now),
    budget,
  );
  return {
    ...result,
    title: map.title ?? result.title,
    gender: map.gender ?? "male",
  };
}

export const bodymap = internalQuery({
  args: { caller: mcpCallerValidator, ...bodymapArgs },
  returns: bodymapResultValidator,
  handler: async (ctx, args): Promise<any> => {
    const userId = mcpUserId(args.caller.subject);
    if (!(await ctx.db.get(userId))) throw new Error("Unauthorized");
    if (
      args.maps &&
      (args.mode || args.exerciseName || args.days || args.gender)
    )
      throw new Error(
        "Use maps or legacy mode/exerciseName/days/gender arguments, not both.",
      );
    const now = Date.now();
    const sources = args.maps ?? [
      {
        gender: args.gender,
        days: args.days,
        ...(args.mode === "exercise"
          ? { exerciseName: args.exerciseName ?? "" }
          : {}),
      },
    ];
    if (!sources.length || sources.length > 4)
      throw new Error("Supply one to four maps.");
    const maps: BodyMap[] = [];
    const budget = { used: 0 };
    // Sequential reads bound the combined query load; all periods share the same now.
    for (const source of sources)
      maps.push(await resolveBodymapMap(ctx, userId, source, now, budget));
    const exerciseOnly = sources.every(
      (source) => source.exerciseName !== undefined,
    );
    const suppliedOnly = sources.every((source) => source.data !== undefined);
    const options = {
      mode:
        exerciseOnly || suppliedOnly
          ? ("activation" as const)
          : ("trainingVolume" as const),
      ...(exerciseOnly ? { maxValue: 100 } : {}),
      ...args.options,
    };
    if (
      !suppliedOnly &&
      (options.mode === "recovery" || options.mode === "strength")
    )
      throw new Error("Recovery and strength require caller-supplied data.");
    return {
      resourceUri: BODYMAP_RESOURCE_URI,
      ...prepareBodymaps({
        visualization:
          args.visualization ?? (maps.length > 1 ? "comparison" : "single"),
        maps,
        options,
      }),
    };
  },
});

export const getMuscleActivation = internalQuery({
  args: {
    caller: mcpCallerValidator,
    period: v.optional(bodymapPeriodValidator),
    days: v.optional(v.number()),
  },
  returns: bodymapDataResultValidator,
  handler: async (ctx, args) => {
    const userId = mcpUserId(args.caller.subject);
    if (!(await ctx.db.get(userId))) throw new Error("Unauthorized");
    return await loadBodymapActivation(
      ctx,
      userId,
      bodymapPeriod(args.period, args.days),
    );
  },
});

export const getExerciseMuscles = internalQuery({
  args: { caller: mcpCallerValidator, exerciseName: v.string() },
  returns: bodymapDataResultValidator,
  handler: async (ctx, args) => {
    const userId = mcpUserId(args.caller.subject);
    if (!(await ctx.db.get(userId))) throw new Error("Unauthorized");
    return await resolveBodymapMap(
      ctx,
      userId,
      { exerciseName: args.exerciseName },
      Date.now(),
    );
  },
});

export const getTrainingComparison = internalQuery({
  args: {
    caller: mcpCallerValidator,
    baseline: bodymapPeriodValidator,
    comparison: bodymapPeriodValidator,
    options: v.optional(bodymapOptionsValidator),
  },
  returns: bodymapResultValidator,
  handler: async (ctx, args): Promise<any> => {
    const userId = mcpUserId(args.caller.subject);
    if (!(await ctx.db.get(userId))) throw new Error("Unauthorized");
    if (args.options?.mode === "recovery" || args.options?.mode === "strength") throw new Error("Recovery and strength require caller-supplied data.");
    const budget = { used: 0 };
    const before = await resolveBodymapMap(
      ctx,
      userId,
      { title: "Baseline", period: args.baseline },
      Date.now(),
      budget,
    );
    const after = await resolveBodymapMap(
      ctx,
      userId,
      { title: "Comparison", period: args.comparison },
      Date.now(),
      budget,
    );
    return {
      resourceUri: BODYMAP_RESOURCE_URI,
      ...prepareBodymaps({
        visualization: "difference",
        maps: [before, after],
        options: { mode: "trainingVolume", ...args.options },
      }),
    };
  },
});

const LOG_SESSION_MAX_EXERCISES = 50;
const LOG_SESSION_MAX_SETS_PER_EXERCISE = 50;
const LOG_SESSION_MAX_DESCRIPTION_CHARS = 5000;
const RECOMMENDATION_CACHE_LIMIT = 24;

const logSessionSetValidator = completeWorkoutSetValidator;

function nonNegativeNumber(value: unknown, fallback = 0): number {
  const num = Number(value);
  if (!Number.isFinite(num) || num < 0) return fallback;
  return num;
}

function buildLogSessionMetrics(exerciseType: string, set: {
  reps?: number;
  weightLb?: number;
  durationMinutes?: number;
  distanceMiles?: number;
  calories?: number;
  effort?: number;
  durationSeconds?: number;
  quality?: number;
}) {
  if (exerciseType === "cardio") {
    return {
      kind: "cardio" as const,
      durationMinutes: nonNegativeNumber(set.durationMinutes),
      distanceMiles: nonNegativeNumber(set.distanceMiles),
      calories: set.calories === undefined ? undefined : nonNegativeNumber(set.calories),
      effort: set.effort === undefined ? undefined : nonNegativeNumber(set.effort),
    };
  }
  if (exerciseType === "activity") {
    return {
      kind: "activity" as const,
      durationMinutes: nonNegativeNumber(set.durationMinutes),
      effort: set.effort === undefined ? undefined : nonNegativeNumber(set.effort),
    };
  }
  if (exerciseType === "holds") {
    return {
      kind: "holds" as const,
      durationSeconds: nonNegativeNumber(set.durationSeconds),
      quality: set.quality === undefined ? 100 : Math.max(0, Math.min(100, Number(set.quality) || 0)),
      ...(set.weightLb === undefined ? {} : { weightLb: nonNegativeNumber(set.weightLb) }),
    };
  }
  return {
    kind: "strength" as const,
    reps: Math.round(nonNegativeNumber(set.reps)),
    weightLb: nonNegativeNumber(set.weightLb),
  };
}

function isMeaningfulLogMetrics(metrics: { kind: string } & Record<string, unknown>): boolean {
  if (metrics.kind === "strength") {
    return nonNegativeNumber(metrics.reps) > 0 || nonNegativeNumber(metrics.weightLb) > 0;
  }
  if (metrics.kind === "holds") {
    return nonNegativeNumber(metrics.durationSeconds) > 0;
  }
  if (metrics.kind === "activity") {
    return nonNegativeNumber(metrics.durationMinutes) > 0 || nonNegativeNumber(metrics.effort) > 0;
  }
  return (
    nonNegativeNumber(metrics.durationMinutes) > 0 ||
    nonNegativeNumber(metrics.distanceMiles) > 0 ||
    nonNegativeNumber(metrics.calories) > 0 ||
    nonNegativeNumber(metrics.effort) > 0
  );
}

type LogSessionExerciseInput = {
  exerciseName: string;
  notes?: string;
  sets: Array<{
    reps?: number;
    weightLb?: number;
    durationMinutes?: number;
    distanceMiles?: number;
    calories?: number;
    effort?: number;
    durationSeconds?: number;
    quality?: number;
    notes?: string;
  }>;
};

type ResolvedLogSessionExercise = {
  exercise: any;
  notes: string | null;
  sets: Array<{ metrics: any; notes: string | null }>;
};

async function resolveLogSessionExercises(
  ctx: any,
  userId: Id<"users">,
  exercises: LogSessionExerciseInput[],
): Promise<{ resolved: ResolvedLogSessionExercise[]; unresolvedExercises: string[] }> {
  if (exercises.length === 0) {
    throw new Error("Provide at least one exercise with sets.");
  }
  if (exercises.length > LOG_SESSION_MAX_EXERCISES) {
    throw new Error(`Too many exercises (${exercises.length}, max ${LOG_SESSION_MAX_EXERCISES}). Split into multiple sessions.`);
  }

  const resolved: ResolvedLogSessionExercise[] = [];
  const unresolvedExercises: string[] = [];
  for (const entry of exercises) {
    const name = entry.exerciseName.trim();
    if (!name) {
      unresolvedExercises.push(entry.exerciseName);
      continue;
    }
    if (entry.sets.length === 0 || entry.sets.length > LOG_SESSION_MAX_SETS_PER_EXERCISE) {
      throw new Error(`Exercise "${name}" must have 1-${LOG_SESSION_MAX_SETS_PER_EXERCISE} sets.`);
    }
    const exercise = await findExercise(ctx, userId, name);
    if (!exercise) {
      unresolvedExercises.push(name);
      continue;
    }
    const sets = entry.sets
      .map((set) => ({
        metrics: buildLogSessionMetrics(exercise.exerciseType, set),
        notes: set.notes?.trim() ? set.notes.trim().slice(0, 500) : null,
      }))
      .filter((set) => isMeaningfulLogMetrics(set.metrics));
    if (sets.length === 0) {
      unresolvedExercises.push(name);
      continue;
    }
    resolved.push({
      exercise,
      notes: entry.notes?.trim() ? entry.notes.trim().slice(0, 500) : null,
      sets,
    });
  }
  return { resolved, unresolvedExercises };
}

function sessionTotalsFromResolved(resolved: ResolvedLogSessionExercise[]) {
  const totalSets = resolved.reduce((sum, entry) => sum + entry.sets.length, 0);
  const totalVolumeLb = resolved.reduce((sum, entry) => {
    if (entry.exercise.exerciseType === "cardio" || entry.exercise.exerciseType === "activity" || entry.exercise.exerciseType === "holds") {
      return sum;
    }
    return sum + entry.sets.reduce((setSum, set) => setSum + nonNegativeNumber(set.metrics.reps) * nonNegativeNumber(set.metrics.weightLb), 0);
  }, 0);
  return { totalSets, totalVolumeLb: Math.round(totalVolumeLb * 10) / 10 };
}

async function writeResolvedSessionExercises(
  ctx: any,
  args: {
    sessionId: Id<"gymSessions">;
    resolved: ResolvedLogSessionExercise[];
    startedAt: number;
    endedAt: number;
    now: number;
  },
) {
  const loggedExercises = [];
  let order = 0;
  for (const entry of args.resolved) {
    order += 1;
    const sessionExerciseId = await ctx.db.insert("sessionExercises", {
      sessionId: args.sessionId,
      exerciseId: entry.exercise._id,
      order,
      notes: entry.notes ?? undefined,
      completedAt: args.endedAt,
      createdAt: args.now,
      updatedAt: args.now,
    });
    let setOrder = 0;
    for (const set of entry.sets) {
      setOrder += 1;
      await ctx.db.insert("exerciseSets", {
        sessionId: args.sessionId,
        sessionExerciseId,
        order: setOrder,
        startedAt: args.startedAt,
        endedAt: args.endedAt,
        metrics: set.metrics,
        notes: set.notes ?? undefined,
        createdAt: args.now,
        updatedAt: args.now,
      });
    }
    loggedExercises.push({
      exerciseId: entry.exercise._id,
      exerciseName: entry.exercise.name,
      setsLogged: entry.sets.length,
    });
  }
  return loggedExercises;
}

async function upsertRecommendationCacheForSession(
  ctx: any,
  args: {
    userId: Id<"users">;
    sessionId: Id<"gymSessions">;
    startedAt: number;
    exerciseIds: Id<"exercises">[];
    now: number;
  },
) {
  if (args.exerciseIds.length === 0) return;
  const existing = await ctx.db
    .query("exerciseRecommendationCaches")
    .withIndex("by_user", (q: any) => q.eq("userId", args.userId))
    .unique();
  const sessions = [
    { sessionId: args.sessionId, startedAt: args.startedAt, exerciseIds: args.exerciseIds },
    ...(existing?.sessions ?? []).filter((item: any) => String(item.sessionId) !== String(args.sessionId)),
  ]
    .sort((a, b) => b.startedAt - a.startedAt)
    .slice(0, RECOMMENDATION_CACHE_LIMIT);
  if (existing) {
    await ctx.db.patch(existing._id, { sessions, updatedAt: args.now });
  } else {
    await ctx.db.insert("exerciseRecommendationCaches", {
      userId: args.userId,
      sessions,
      updatedAt: args.now,
    });
  }
}

function parseOptionalIsoTimestamp(value: string | undefined, fieldName: string): number | null {
  if (!value?.trim()) return null;
  const parsed = Date.parse(value.trim());
  if (!Number.isFinite(parsed)) {
    throw new Error(`Could not parse ${fieldName} "${value}". Use an ISO-8601 date like "2026-09-10T18:00:00.000Z".`);
  }
  return parsed;
}

/**
 * Write MCP endpoint: record a past workout from a natural-language
 * description. The calling model parses prose into structured
 * exercises/sets (resolving names via sgym_exercises); the server validates,
 * fuzzy-matches exercises, and inserts one completed session without touching
 * any active workout. Ideal for migrating history from another app.
 */
export const logSession = mutation({
  args: {
    caller: mcpCallerValidator,
    description: v.string(),
    title: v.optional(v.string()),
    notes: v.optional(v.string()),
    startedAt: v.optional(v.string()),
    durationMinutes: v.optional(v.number()),
    exercises: v.array(
      v.object({
        exerciseName: v.string(),
        notes: v.optional(v.string()),
        sets: v.array(logSessionSetValidator),
      }),
    ),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) {
      throw new Error("Unauthorized");
    }

    const description = args.description.trim();
    if (!description) {
      throw new Error("Provide a description of the workout (e.g. \"Bench press 3x10 @ 135lb yesterday\").");
    }
    if (description.length > LOG_SESSION_MAX_DESCRIPTION_CHARS) {
      throw new Error(`Description is too long (${description.length} chars, max ${LOG_SESSION_MAX_DESCRIPTION_CHARS}). Summarize it and retry.`);
    }

    const now = Date.now();
    let startedAt = now;
    const parsedStartedAt = parseOptionalIsoTimestamp(args.startedAt, "startedAt");
    if (parsedStartedAt !== null) {
      startedAt = Math.min(parsedStartedAt, now);
    }

    const { resolved, unresolvedExercises } = await resolveLogSessionExercises(ctx, userId, args.exercises);
    if (resolved.length === 0) {
      throw new Error(
        `No exercises matched the SGym library (unknown: ${unresolvedExercises.join(", ") || "none"}). Use sgym_exercises with search to find exact names and retry with corrected exerciseName values. No session was created.`,
      );
    }

    const { totalSets, totalVolumeLb } = sessionTotalsFromResolved(resolved);
    const requestedDuration = args.durationMinutes === undefined ? null : Math.max(1, Math.min(Math.round(Number(args.durationMinutes) || 0), 600));
    const totalDurationMinutes = requestedDuration && requestedDuration > 0 ? requestedDuration : Math.max(1, Math.min(totalSets * 3, 600));
    const endedAt = Math.max(startedAt + 60 * 1000, startedAt + totalDurationMinutes * 60 * 1000);

    const title = args.title?.trim().slice(0, 120) || description.split("\n")[0].slice(0, 120) || "Imported workout";
    const notes = args.notes?.trim().slice(0, 2000) || description.slice(0, 2000);

    const sessionId = await ctx.db.insert("gymSessions", {
      userId,
      status: "completed",
      startedAt,
      endedAt,
      title,
      notes,
      totalSets,
      totalVolumeLb,
      totalDurationMinutes,
      createdAt: now,
      updatedAt: now,
    });

    const loggedExercises = await writeResolvedSessionExercises(ctx, {
      sessionId,
      resolved,
      startedAt,
      endedAt,
      now,
    });

    await upsertRecommendationCacheForSession(ctx, {
      userId,
      sessionId,
      startedAt,
      exerciseIds: resolved.map((entry) => entry.exercise._id),
      now,
    });
    await evaluateBadgesForUser(ctx, userId);

    return {
      sessionId,
      link: appLink("sessions", sessionId),
      title,
      startedAt: new Date(startedAt).toISOString(),
      endedAt: new Date(endedAt).toISOString(),
      totalSets,
      totalVolumeLb,
      totalDurationMinutes,
      exercises: loggedExercises,
      unresolvedExercises,
    };
  },
});

/**
 * Write MCP endpoint: edit a completed workout in place. Updates metadata
 * and/or replaces exercises/sets for a session owned by the caller. Never
 * reopens the workout or modifies an active session.
 */
export const editSession = mutation({
  args: {
    caller: mcpCallerValidator,
    sessionId: v.id("gymSessions"),
    title: v.optional(v.string()),
    notes: v.optional(v.string()),
    startedAt: v.optional(v.string()),
    endedAt: v.optional(v.string()),
    durationMinutes: v.optional(v.number()),
    exercises: v.optional(v.array(editSessionExerciseValidator)),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) {
      throw new Error("Unauthorized");
    }

    const session = await ctx.db.get(args.sessionId);
    if (!session || session.userId !== userId) {
      throw new Error("Session not found");
    }
    if (session.status !== "completed") {
      throw new Error("Only completed sessions can be edited. Use the in-app workout editor for the active session.");
    }

    const hasMetadataUpdate =
      args.title !== undefined ||
      args.notes !== undefined ||
      args.startedAt !== undefined ||
      args.endedAt !== undefined ||
      args.durationMinutes !== undefined;
    const hasExerciseUpdate = args.exercises !== undefined && args.exercises.length > 0;
    if (!hasMetadataUpdate && !hasExerciseUpdate) {
      throw new Error("Provide at least one field to update: title, notes, startedAt, endedAt, durationMinutes, or exercises.");
    }

    const now = Date.now();
    const maxAllowedFutureMs = now + 5 * 60 * 1000;

    let startedAt = session.startedAt;
    const parsedStartedAt = parseOptionalIsoTimestamp(args.startedAt, "startedAt");
    if (parsedStartedAt !== null) {
      startedAt = parsedStartedAt;
    }
    if (startedAt > maxAllowedFutureMs) {
      throw new Error("Start time cannot be in the future");
    }

    let endedAt = session.endedAt ?? startedAt + Math.max(1, session.totalDurationMinutes ?? 1) * 60 * 1000;
    const parsedEndedAt = parseOptionalIsoTimestamp(args.endedAt, "endedAt");
    if (parsedEndedAt !== null) {
      endedAt = parsedEndedAt;
    } else if (args.durationMinutes !== undefined) {
      const durationMinutes = Math.max(1, Math.min(Math.round(Number(args.durationMinutes) || 0), 600));
      endedAt = startedAt + durationMinutes * 60 * 1000;
    }
    if (endedAt > maxAllowedFutureMs) {
      throw new Error("End time cannot be in the future");
    }
    if (endedAt < startedAt) {
      throw new Error("End time cannot be before start time");
    }

    // Resolve and validate every change before writing, so a bad entry
    // leaves the workout untouched.
    const changes = hasExerciseUpdate
      ? await planSessionExerciseChanges(ctx, userId, args.sessionId, args.exercises ?? [])
      : [];

    const patch: Record<string, unknown> = {
      startedAt,
      endedAt,
      updatedAt: now,
      totalDurationMinutes: Math.max(1, Math.round((endedAt - startedAt) / 60000)),
    };
    if (args.title !== undefined) {
      const title = args.title.trim().slice(0, 120);
      if (!title) throw new Error("Title cannot be empty.");
      patch.title = title;
    }
    if (args.notes !== undefined) {
      patch.notes = args.notes.trim().slice(0, 2000);
    }

    let changedExercises: Array<{ exerciseId: Id<"exercises">; exerciseName: string; change: string; setsLogged: number }> = [];
    if (changes.length > 0) {
      changedExercises = await applySessionExerciseChanges(ctx, {
        sessionId: args.sessionId,
        changes,
        startedAt,
        endedAt,
        now,
      });
      const { totalSets, totalVolumeLb, exerciseIds } = await sessionTotalsFromDatabase(ctx, args.sessionId);
      patch.totalSets = totalSets;
      patch.totalVolumeLb = totalVolumeLb;
      await upsertRecommendationCacheForSession(ctx, {
        userId,
        sessionId: args.sessionId,
        startedAt,
        exerciseIds,
        now,
      });
    } else if (startedAt !== session.startedAt) {
      const existingExercises = await ctx.db
        .query("sessionExercises")
        .withIndex("by_session_order", (q: any) => q.eq("sessionId", args.sessionId))
        .collect();
      await upsertRecommendationCacheForSession(ctx, {
        userId,
        sessionId: args.sessionId,
        startedAt,
        exerciseIds: existingExercises.map((entry: any) => entry.exerciseId),
        now,
      });
    }

    await ctx.db.patch(args.sessionId, patch);
    const updated = await ctx.db.get(args.sessionId);
    if (!updated) {
      throw new Error("Session not found");
    }

    return {
      sessionId: updated._id,
      link: appLink("sessions", updated._id),
      status: updated.status,
      title: updated.title ?? null,
      notes: updated.notes ?? null,
      startedAt: new Date(updated.startedAt).toISOString(),
      endedAt: updated.endedAt === undefined ? null : new Date(updated.endedAt).toISOString(),
      totalSets: updated.totalSets ?? 0,
      totalVolumeLb: updated.totalVolumeLb ?? 0,
      totalDurationMinutes: updated.totalDurationMinutes ?? 0,
      changedExercises,
    };
  },
});

type LogSessionSetInput = LogSessionExerciseInput["sets"][number];

type EditSessionExerciseInput = {
  exerciseName: string;
  notes?: string;
  remove?: boolean;
  sets?: LogSessionSetInput[] | null;
  updateSets?: Array<{ setNumber: number; remove?: boolean; set?: LogSessionSetInput | null }>;
  addSets?: LogSessionSetInput[];
};

type BuiltSet = { metrics: any; notes: string | null };

type SessionExerciseChange =
  | { kind: "remove"; target: any; exercise: any }
  | { kind: "notes"; target: any; exercise: any; notes: string | null }
  | { kind: "replace"; target: any | null; exercise: any; notes: string | null | undefined; sets: BuiltSet[] }
  | {
      kind: "patch";
      target: any;
      exercise: any;
      notes: string | null | undefined;
      updates: Array<{ setNumber: number; set: BuiltSet | null }>;
      additions: BuiltSet[];
    };

/**
 * Turns an edit's exercise list into changes against the stored workout.
 * Exercises the edit leaves out are not touched. Throws before any write if
 * a name is unknown, ambiguous, or the change is not valid.
 */
async function planSessionExerciseChanges(
  ctx: any,
  userId: Id<"users">,
  sessionId: Id<"gymSessions">,
  inputs: EditSessionExerciseInput[],
): Promise<SessionExerciseChange[]> {
  if (inputs.length > LOG_SESSION_MAX_EXERCISES) {
    throw new Error(`Too many exercise changes (${inputs.length}, max ${LOG_SESSION_MAX_EXERCISES}).`);
  }
  const existing = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_order", (q: any) => q.eq("sessionId", sessionId))
    .collect();
  const definitions = await Promise.all(existing.map((entry: any) => ctx.db.get(entry.exerciseId)));

  const changes: SessionExerciseChange[] = [];
  const unresolved: string[] = [];
  const touched = new Set<string>();
  for (const input of inputs) {
    const name = input.exerciseName.trim();
    // Prefer an exact name already in this workout before a fuzzy catalog match.
    const inSession = definitions.find((definition: any) => definition && normalizedSearch(definition.name) === normalizedSearch(name));
    const exercise = name ? inSession ?? (await findExercise(ctx, userId, name)) : null;
    if (!exercise) {
      unresolved.push(input.exerciseName);
      continue;
    }
    const key = String(exercise._id);
    if (touched.has(key)) {
      throw new Error(`"${exercise.name}" appears more than once in this edit. Send one change per exercise. No session changes were written.`);
    }
    touched.add(key);
    const matches = existing.filter((entry: any) => String(entry.exerciseId) === key);
    if (matches.length > 1) {
      throw new Error(`"${exercise.name}" appears ${matches.length} times in this workout, so the change is ambiguous. Edit it in the app. No session changes were written.`);
    }
    const target = matches[0] ?? null;
    const notes = input.notes === undefined ? undefined : input.notes.trim() ? input.notes.trim().slice(0, 500) : null;

    const fail = (message: string): never => {
      throw new Error(`"${exercise.name}" ${message} No session changes were written.`);
    };
    const buildSet = (set: LogSessionSetInput, label: string): BuiltSet => {
      const built = {
        metrics: buildLogSessionMetrics(exercise.exerciseType, set),
        notes: set.notes?.trim() ? set.notes.trim().slice(0, 500) : null,
      };
      if (!isMeaningfulLogMetrics(built.metrics)) fail(`${label} has no values for a ${exercise.exerciseType} exercise.`);
      return built;
    };
    const setEdits = (input.updateSets?.length ?? 0) > 0 || (input.addSets?.length ?? 0) > 0;

    if (input.remove) {
      if ((input.sets && input.sets.length > 0) || setEdits) {
        fail("has remove: true and sets. To remove the exercise, set sets to null.");
      }
      if (!target) fail("is not in this workout, so there is nothing to remove.");
      changes.push({ kind: "remove", target, exercise });
      continue;
    }
    if (input.sets) {
      if (setEdits) fail("mixes sets with updateSets/addSets. Use sets to replace all of them, or updateSets/addSets to change some.");
      if (input.sets.length === 0 || input.sets.length > LOG_SESSION_MAX_SETS_PER_EXERCISE) {
        fail(`must have 1-${LOG_SESSION_MAX_SETS_PER_EXERCISE} sets. To remove it, send remove: true with sets null.`);
      }
      const sets = input.sets.map((set, index) => buildSet(set, `Set ${index + 1}`));
      changes.push({ kind: "replace", target, exercise, notes, sets });
      continue;
    }
    if (setEdits) {
      if (!target) fail("is not in this workout. Send its sets to add it.");
      const storedSets = await ctx.db
        .query("exerciseSets")
        .withIndex("by_session_exercise", (q: any) => q.eq("sessionExerciseId", target._id))
        .collect();
      const seenNumbers = new Set<number>();
      const updates = (input.updateSets ?? []).map((update) => {
        const setNumber = update.setNumber;
        if (!Number.isInteger(setNumber) || setNumber < 1 || setNumber > storedSets.length) {
          fail(`has no set ${setNumber}. It has ${storedSets.length} set(s), numbered from 1 in sgym_session_details order.`);
        }
        if (seenNumbers.has(setNumber)) fail(`changes set ${setNumber} more than once.`);
        seenNumbers.add(setNumber);
        if (update.remove) {
          if (update.set) fail(`set ${setNumber} has remove: true and new values. To remove it, set set to null.`);
          return { setNumber, set: null };
        }
        if (!update.set) fail(`set ${setNumber} needs new values in set, or remove: true.`);
        return { setNumber, set: buildSet(update.set as LogSessionSetInput, `Set ${setNumber}`) };
      });
      const additions = (input.addSets ?? []).map((set, index) => buildSet(set, `Added set ${index + 1}`));
      const remaining = storedSets.length - updates.filter((update) => update.set === null).length + additions.length;
      if (remaining === 0) fail("would have no sets left. To remove the exercise, send remove: true with sets null.");
      if (remaining > LOG_SESSION_MAX_SETS_PER_EXERCISE) fail(`would have more than ${LOG_SESSION_MAX_SETS_PER_EXERCISE} sets.`);
      changes.push({ kind: "patch", target, exercise, notes, updates, additions });
      continue;
    }
    if (notes === undefined) fail("needs sets, updateSets, addSets, notes, or remove: true.");
    if (!target) fail("is not in this workout. Send its sets to add it.");
    changes.push({ kind: "notes", target, exercise, notes: notes ?? null });
  }
  if (unresolved.length > 0) {
    throw new Error(
      `Could not resolve every exercise (unknown: ${unresolved.join(", ")}). Use sgym_exercises with search to find exact names and retry. No session changes were written.`,
    );
  }
  return changes;
}

async function deleteSessionExerciseSets(ctx: any, sessionExerciseId: Id<"sessionExercises">) {
  const sets = await ctx.db
    .query("exerciseSets")
    .withIndex("by_session_exercise", (q: any) => q.eq("sessionExerciseId", sessionExerciseId))
    .collect();
  for (const set of sets) {
    await ctx.db.delete(set._id);
  }
}

async function applySessionExerciseChanges(
  ctx: any,
  args: {
    sessionId: Id<"gymSessions">;
    changes: SessionExerciseChange[];
    startedAt: number;
    endedAt: number;
    now: number;
  },
) {
  const existing = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_order", (q: any) => q.eq("sessionId", args.sessionId))
    .collect();
  let nextOrder = existing.reduce((max: number, entry: any) => Math.max(max, entry.order ?? 0), 0);
  const results = [];
  for (const change of args.changes) {
    if (change.kind === "remove") {
      await deleteSessionExerciseSets(ctx, change.target._id);
      await ctx.db.delete(change.target._id);
      results.push({ exerciseId: change.exercise._id, exerciseName: change.exercise.name, change: "removed", setsLogged: 0 });
      continue;
    }
    if (change.kind === "notes") {
      await ctx.db.patch(change.target._id, { notes: change.notes ?? undefined, updatedAt: args.now });
      results.push({ exerciseId: change.exercise._id, exerciseName: change.exercise.name, change: "notesUpdated", setsLogged: 0 });
      continue;
    }
    if (change.kind === "patch") {
      const stored = (
        await ctx.db
          .query("exerciseSets")
          .withIndex("by_session_exercise", (q: any) => q.eq("sessionExerciseId", change.target._id))
          .collect()
      ).sort((a: any, b: any) => (a.order ?? 0) - (b.order ?? 0));
      const removed = new Set<string>();
      for (const update of change.updates) {
        const row = stored[update.setNumber - 1];
        if (update.set === null) {
          await ctx.db.delete(row._id);
          removed.add(String(row._id));
        } else {
          await ctx.db.patch(row._id, { metrics: update.set.metrics, notes: update.set.notes ?? undefined, updatedAt: args.now });
        }
      }
      const kept = stored.filter((row: any) => !removed.has(String(row._id)));
      let setOrder = 0;
      for (const row of kept) {
        setOrder += 1;
        if (row.order !== setOrder) await ctx.db.patch(row._id, { order: setOrder });
      }
      for (const set of change.additions) {
        setOrder += 1;
        await ctx.db.insert("exerciseSets", {
          sessionId: args.sessionId,
          sessionExerciseId: change.target._id,
          order: setOrder,
          startedAt: args.startedAt,
          endedAt: args.endedAt,
          metrics: set.metrics,
          notes: set.notes ?? undefined,
          createdAt: args.now,
          updatedAt: args.now,
        });
      }
      await ctx.db.patch(change.target._id, {
        ...(change.notes !== undefined ? { notes: change.notes ?? undefined } : {}),
        updatedAt: args.now,
      });
      results.push({ exerciseId: change.exercise._id, exerciseName: change.exercise.name, change: "setsChanged", setsLogged: setOrder });
      continue;
    }
    let sessionExerciseId: Id<"sessionExercises">;
    if (change.target) {
      sessionExerciseId = change.target._id;
      await deleteSessionExerciseSets(ctx, sessionExerciseId);
      await ctx.db.patch(sessionExerciseId, {
        ...(change.notes !== undefined ? { notes: change.notes ?? undefined } : {}),
        completedAt: change.target.completedAt ?? args.endedAt,
        updatedAt: args.now,
      });
    } else {
      nextOrder += 1;
      sessionExerciseId = await ctx.db.insert("sessionExercises", {
        sessionId: args.sessionId,
        exerciseId: change.exercise._id,
        order: nextOrder,
        notes: change.notes ?? undefined,
        completedAt: args.endedAt,
        createdAt: args.now,
        updatedAt: args.now,
      });
    }
    let setOrder = 0;
    for (const set of change.sets) {
      setOrder += 1;
      await ctx.db.insert("exerciseSets", {
        sessionId: args.sessionId,
        sessionExerciseId,
        order: setOrder,
        startedAt: args.startedAt,
        endedAt: args.endedAt,
        metrics: set.metrics,
        notes: set.notes ?? undefined,
        createdAt: args.now,
        updatedAt: args.now,
      });
    }
    results.push({
      exerciseId: change.exercise._id,
      exerciseName: change.exercise.name,
      change: change.target ? "setsReplaced" : "added",
      setsLogged: change.sets.length,
    });
  }
  return results;
}

/** Recounts a workout's sets and volume from what is stored after an edit. */
async function sessionTotalsFromDatabase(ctx: any, sessionId: Id<"gymSessions">) {
  const entries = await ctx.db
    .query("sessionExercises")
    .withIndex("by_session_order", (q: any) => q.eq("sessionId", sessionId))
    .collect();
  let totalSets = 0;
  let totalVolumeLb = 0;
  for (const entry of entries) {
    const [exercise, sets] = await Promise.all([
      ctx.db.get(entry.exerciseId),
      ctx.db
        .query("exerciseSets")
        .withIndex("by_session_exercise", (q: any) => q.eq("sessionExerciseId", entry._id))
        .collect(),
    ]);
    totalSets += sets.length;
    const type = exercise?.exerciseType;
    if (type === "cardio" || type === "activity" || type === "holds") continue;
    for (const set of sets) {
      totalVolumeLb += nonNegativeNumber(set.metrics?.reps) * nonNegativeNumber(set.metrics?.weightLb);
    }
  }
  return {
    totalSets,
    totalVolumeLb: Math.round(totalVolumeLb * 10) / 10,
    exerciseIds: entries.map((entry: any) => entry.exerciseId),
  };
}

/**
 * Visual bodymap UI resources (MCP Apps, SEP-1865). Hosts fetch
 * `ui://sgym/bodymap` after calling `sgym_bodymap`
 * and render the returned `text/html;profile=mcp-app` document inline.
 * The main resource is data-independent; legacy URIs use the same renderer.
 */
type BodymapRunQuery = (ref: any, args: any) => Promise<any>;

async function weeklyBodymapHtml(runQuery: BodymapRunQuery, caller: { subject: string; claims?: unknown }, gender: "male" | "female"): Promise<string> {
  const weekly = await runQuery(api.mcp.weeklyFocus, { caller, days: 7 });
  const items = ((weekly ?? []) as any[]).map((row: any) => ({
    name: row.name,
    currentSets: row.currentSets,
    targetSets: row.targetSets,
  }));
  return renderBodymapHtml({
    title: "Weekly training balance",
    muscles: weeklyFocusToBodymapMuscles(items),
    mode: "volume",
    gender,
  });
}

async function exerciseBodymapHtml(
  runQuery: BodymapRunQuery,
  caller: { subject: string; claims?: unknown },
  exerciseName: string,
  gender: "male" | "female",
): Promise<string> {
  const details = await runQuery(api.mcp.exerciseDetails, { caller, exerciseName });
  if (!details) {
    return renderBodymapHtml({ title: exerciseName, muscles: [], mode: "activation", gender });
  }
  return renderBodymapHtml({
    title: details.name,
    muscles: exerciseMusclesToBodymapInput(details.muscles as any),
    mode: "activation",
    gender,
  });
}

function bodymapResourceCaller(identity: { subject: string; claims?: unknown } | null): { subject: string; claims?: unknown } {
  if (!identity?.subject) throw new Error("Unauthorized");
  return { subject: identity.subject, claims: (identity as any)?.claims };
}

export const resources = [
  defineMcpResource({
    uri: BODYMAP_RESOURCE_URI,
    name: "sgym-bodymap",
    title: "Body map visualization",
    description: "Reusable male/female anatomy, activation, supplied metrics, and comparisons. Data arrives separately through the tool result.",
    mimeType: BODYMAP_APP_MIME,
    read: async (ctx, { uri, identity }) => {
      bodymapResourceCaller(identity);
      const html = renderBodymapAppHtml();
      return [{ uri, mimeType: BODYMAP_APP_MIME, text: html, _meta: { ui: { csp: { connectDomains: [], resourceDomains: [] }, prefersBorder: true } } }];
    },
  }),
  defineMcpResource({
    uri: BODYMAP_FEMALE_RESOURCE_URI,
    name: "sgym-bodymap-weekly-female",
    title: "Weekly bodymap (female)",
    description: "Self-contained visual HTML bodymap of the signed-in user's weekly training balance, female variant.",
    mimeType: BODYMAP_APP_MIME,
    read: async (ctx, { uri, identity }) => {
      const html = await weeklyBodymapHtml(ctx.runQuery, bodymapResourceCaller(identity), "female");
      return [{ uri, mimeType: BODYMAP_APP_MIME, text: html, _meta: { ui: { csp: { connectDomains: [], resourceDomains: [] }, prefersBorder: true } } }];
    },
  }),
];

export const resourceTemplates = [
  defineMcpResourceTemplate({
    uriTemplate: "ui://sgym/bodymap/exercise/{exerciseName}",
    name: "sgym-bodymap-exercise",
    title: "Exercise bodymap",
    description: "Self-contained visual HTML bodymap of one exercise's primary and supporting muscles.",
    mimeType: BODYMAP_APP_MIME,
    read: async (ctx, { uri, params, identity }) => {
      const exerciseName = decodeURIComponent(params.exerciseName ?? "").trim();
      if (!exerciseName) return null;
      const html = await exerciseBodymapHtml(ctx.runQuery, bodymapResourceCaller(identity), exerciseName, "male");
      return [{ uri, mimeType: BODYMAP_APP_MIME, text: html, _meta: { ui: { csp: { connectDomains: [], resourceDomains: [] }, prefersBorder: true } } }];
    },
  }),
  defineMcpResourceTemplate({
    uriTemplate: "ui://sgym/bodymap/female/exercise/{exerciseName}",
    name: "sgym-bodymap-exercise-female",
    title: "Exercise bodymap (female)",
    description: "Self-contained visual HTML bodymap of one exercise's primary and supporting muscles, female variant.",
    mimeType: BODYMAP_APP_MIME,
    read: async (ctx, { uri, params, identity }) => {
      const exerciseName = decodeURIComponent(params.exerciseName ?? "").trim();
      if (!exerciseName) return null;
      const html = await exerciseBodymapHtml(ctx.runQuery, bodymapResourceCaller(identity), exerciseName, "female");
      return [{ uri, mimeType: BODYMAP_APP_MIME, text: html, _meta: { ui: { csp: { connectDomains: [], resourceDomains: [] }, prefersBorder: true } } }];
    },
  }),
];

const TOKEN_TTL_MS = 90 * 24 * 60 * 60 * 1000;
const OAUTH_ACCESS_TOKEN_TTL_MS = 60 * 60 * 1000;
const OAUTH_REFRESH_TOKEN_TTL_MS = 365 * 24 * 60 * 60 * 1000;

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function constantTimeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let result = 0;
  for (let i = 0; i < a.length; i++) {
    result |= a[i] ^ b[i];
  }
  return result === 0;
}

function constantTimeEqualString(a: string, b: string): boolean {
  if (a.length !== b.length) {
    return false;
  }
  let result = 0;
  for (let i = 0; i < a.length; i++) {
    result |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return result === 0;
}

async function pkceChallenge(verifier: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
  return base64Url(new Uint8Array(digest));
}

function randomToken(prefix = "sgym_pat"): string {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  return `${prefix}_${btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}`;
}

function base64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function isAllowedRedirectUri(uri: string): boolean {
  try {
    const url = new URL(uri);
    if (url.protocol === "https:") {
      return true;
    }
    if (url.protocol === "http:") {
      const h = url.hostname.toLowerCase();
      return h === "localhost" || h === "127.0.0.1" || h === "[::1]";
    }
    // Support custom reverse-DNS or app schemes
    if (url.protocol.includes(".") && url.protocol.endsWith(":")) {
      return true;
    }
    return false;
  } catch {
    return false;
  }
}

function matchesRedirectUri(registered: string, requested: string): boolean {
  if (registered === requested) return true;
  try {
    const regUrl = new URL(registered);
    const reqUrl = new URL(requested);
    if (regUrl.protocol === "http:" && reqUrl.protocol === "http:") {
      const isLoopbackReg = regUrl.hostname === "localhost" || regUrl.hostname === "127.0.0.1" || regUrl.hostname === "[::1]";
      const isLoopbackReq = reqUrl.hostname === "localhost" || reqUrl.hostname === "127.0.0.1" || reqUrl.hostname === "[::1]";
      if (isLoopbackReg && isLoopbackReq && regUrl.pathname === reqUrl.pathname) {
        return true;
      }
    }
  } catch {
    // Ignore URL parse failure
  }
  return false;
}

function isChatGPTRedirectUri(uri: string): boolean {
  try {
    const url = new URL(uri);
    return url.protocol === "https:"
      && url.hostname === "chatgpt.com"
      && /^\/connector\/oauth\/[A-Za-z0-9_-]+$/.test(url.pathname)
      && !url.search
      && !url.hash;
  } catch {
    return false;
  }
}

function isGoogleRedirectUri(uri: string): boolean {
  try {
    const url = new URL(uri);
    if (url.protocol !== "https:") return false;
    const h = url.hostname.toLowerCase();
    return (
      h === "oauth-redirect.googleusercontent.com" ||
      h.endsWith(".googleusercontent.com") ||
      h === "gemini.google.com" ||
      h === "vertexaisearch.cloud.google.com" ||
      h === "antigravity.google" ||
      h.endsWith(".google.com")
    );
  } catch {
    return false;
  }
}

function isBuiltInChatGPTClient(clientId: string, redirectUri: string): boolean {
  return clientId === "sgym-mcp" && isChatGPTRedirectUri(redirectUri);
}

function isBuiltInGoogleClient(clientId: string, redirectUri: string): boolean {
  return (clientId === "sgym-mcp" || clientId === "gemini" || clientId === "google") && (redirectUri === "" || isGoogleRedirectUri(redirectUri));
}

function isBuiltInClient(clientId: string, redirectUri: string): boolean {
  return isBuiltInChatGPTClient(clientId, redirectUri) || isBuiltInGoogleClient(clientId, redirectUri);
}

/** Create a personal MCP bearer token. The raw value is returned only once. */
export const createAccessToken = mutation({
  args: { label: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const identity = await ctx.auth.getUserIdentity();
    if (!identity) throw new Error("You must be signed in");
    const userId = userIdFromSubject(identity.subject);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("User account not found");

    const token = randomToken();
    const now = Date.now();
    const tokenId = await ctx.db.insert("mcpAccessTokens", {
      userId,
      tokenHash: await sha256(token),
      label: args.label?.trim() || "MCP connection",
      createdAt: now,
      expiresAt: now + TOKEN_TTL_MS,
    });
    return { tokenId, token, expiresAt: now + TOKEN_TTL_MS };
  },
});

export const listAccessTokens = query({
  args: {},
  handler: async (ctx) => {
    const identity = await ctx.auth.getUserIdentity();
    if (!identity) return [];
    const userId = userIdFromSubject(identity.subject);
    if (!userId) return [];
    return (await ctx.db.query("mcpAccessTokens").withIndex("by_user", (q) => q.eq("userId", userId)).collect())
      .filter((token) => !token.revokedAt)
      .map(({ _id, label, createdAt, expiresAt }) => ({ _id, label, createdAt, expiresAt }));
  },
});

export const revokeAccessToken = mutation({
  args: { tokenId: v.id("mcpAccessTokens") },
  handler: async (ctx, { tokenId }) => {
    const identity = await ctx.auth.getUserIdentity();
    if (!identity) throw new Error("You must be signed in");
    const userId = userIdFromSubject(identity.subject);
    const token = await ctx.db.get(tokenId);
    if (!userId || !token || token.userId !== userId) throw new Error("Token not found");
    await ctx.db.patch(tokenId, { revokedAt: Date.now() });
  },
});

export const resolveAccessToken = internalQuery({
  args: { tokenHash: v.string() },
  handler: async (ctx, { tokenHash }) => {
    const token = await ctx.db.query("mcpAccessTokens").withIndex("by_token_hash", (q) => q.eq("tokenHash", tokenHash)).unique();
    if (!token || token.revokedAt || token.expiresAt <= Date.now()) return null;
    const user = await ctx.db.get(token.userId);
    return user ? { subject: `${token.userId}|mcp`, claims: { sub: `${token.userId}|mcp`, email: user.email, name: user.name } } : null;
  },
});

export const registerOAuthClient = mutation({
  args: {
    clientName: v.optional(v.string()),
    redirectUris: v.array(v.string()),
    tokenEndpointAuthMethod: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const redirectUris = [...new Set(args.redirectUris.map((uri) => uri.trim()))];
    if (!redirectUris.length || redirectUris.some((uri) => !isAllowedRedirectUri(uri))) {
      throw new Error("Only HTTPS or loopback redirect URIs are supported");
    }
    const clientId = `sgym_${base64Url(crypto.getRandomValues(new Uint8Array(18)))}`;
    const clientSecret = `sgym_secret_${base64Url(crypto.getRandomValues(new Uint8Array(32)))}`;
    const tokenEndpointAuthMethod = args.tokenEndpointAuthMethod ?? "client_secret_post";
    await ctx.db.insert("mcpOAuthClients", {
      clientId,
      ...(tokenEndpointAuthMethod === "none" ? {} : { clientSecretHash: await sha256(clientSecret) }),
      clientName: args.clientName?.trim() || "MCP client",
      redirectUris,
      tokenEndpointAuthMethod,
      createdAt: Date.now(),
    });
    return tokenEndpointAuthMethod === "none" ? { clientId } : { clientId, clientSecret };
  },
});

export const validateOAuthAuthorization = internalQuery({
  args: { clientId: v.string(), redirectUri: v.string() },
  handler: async (ctx, args) => {
    if (isBuiltInClient(args.clientId, args.redirectUri)) return true;
    const client = await ctx.db.query("mcpOAuthClients").withIndex("by_client_id", (q) => q.eq("clientId", args.clientId)).unique();
    return Boolean(client?.redirectUris.some((uri) => matchesRedirectUri(uri, args.redirectUri)));
  },
});

export const getOAuthClientDisplayName = internalQuery({
  args: { clientId: v.string(), redirectUri: v.optional(v.string()) },
  handler: async (ctx, { clientId, redirectUri }) => {
    if (clientId === "sgym-mcp") return (redirectUri && isGoogleRedirectUri(redirectUri)) ? "Google Gemini" : "ChatGPT";
    if (clientId === "gemini" || clientId === "google") return "Google Gemini";
    const client = await ctx.db.query("mcpOAuthClients").withIndex("by_client_id", (q) => q.eq("clientId", clientId)).unique();
    return client?.clientName ?? "AI assistant";
  },
});

export const completeOAuthAuthorization = internalMutation({
  args: {
    subject: v.string(),
    clientId: v.string(),
    redirectUri: v.string(),
    state: v.optional(v.string()),
    codeChallenge: v.optional(v.string()),
    codeChallengeMethod: v.optional(v.string()),
    resource: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.subject);
    const client = await ctx.db.query("mcpOAuthClients").withIndex("by_client_id", (q) => q.eq("clientId", args.clientId)).unique();
    const builtIn = isBuiltInClient(args.clientId, args.redirectUri);
    const validRedirect = builtIn || Boolean(client?.redirectUris.some((uri) => matchesRedirectUri(uri, args.redirectUri)));
    if (!userId || (!client && !builtIn) || !validRedirect || !(await ctx.db.get(userId))) {
      throw new Error("Invalid OAuth client or redirect URI");
    }
    if (args.codeChallenge) {
      const method = (args.codeChallengeMethod ?? "S256").toUpperCase();
      if (method !== "S256" && method !== "PLAIN") throw new Error("Unsupported code challenge method");
    }
    const code = `sgym_code_${base64Url(crypto.getRandomValues(new Uint8Array(32)))}`;
    await ctx.db.insert("mcpOAuthCodes", {
      codeHash: await sha256(code),
      clientId: args.clientId,
      userId,
      redirectUri: args.redirectUri,
      codeChallenge: args.codeChallenge,
      codeChallengeMethod: args.codeChallengeMethod ? args.codeChallengeMethod.toUpperCase() : (args.codeChallenge ? "S256" : undefined),
      expiresAt: Date.now() + 5 * 60 * 1000,
    });
    return { code, state: args.state };
  },
});

export const exchangeOAuthCode = internalMutation({
  args: {
    code: v.string(),
    clientId: v.string(),
    clientSecret: v.string(),
    redirectUri: v.string(),
    codeVerifier: v.optional(v.string()),
    resource: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const codeHash = await sha256(args.code);
    const code = await ctx.db.query("mcpOAuthCodes").withIndex("by_code_hash", (q) => q.eq("codeHash", codeHash)).unique();
    const effectiveClientId = args.clientId || code?.clientId || "";
    const client = await ctx.db.query("mcpOAuthClients").withIndex("by_client_id", (q) => q.eq("clientId", effectiveClientId)).unique();
    const builtIn = isBuiltInClient(effectiveClientId, args.redirectUri || code?.redirectUri || "");
    const clientCredentialsValid = builtIn || client?.tokenEndpointAuthMethod === "none"
      ? true
      : Boolean(client?.clientSecretHash && constantTimeEqualString(await sha256(args.clientSecret), client.clientSecretHash));
    const redirectMatches = !args.redirectUri || (code ? matchesRedirectUri(code.redirectUri, args.redirectUri) : false);
    const validRedirect = builtIn
      ? redirectMatches
      : Boolean(redirectMatches && (!args.redirectUri || client?.redirectUris.some((uri) => matchesRedirectUri(uri, args.redirectUri))));
    if ((!client && !builtIn) || !code || (args.clientId && code.clientId !== args.clientId) || code.usedAt || code.expiresAt <= Date.now() || !validRedirect || !clientCredentialsValid) {
      throw new Error("Invalid authorization code or client credentials");
    }
    if (code.codeChallenge) {
      const method = (code.codeChallengeMethod ?? "S256").toUpperCase();
      if (!args.codeVerifier) {
        throw new Error("PKCE code verifier required");
      }
      if (method === "S256") {
        if (await pkceChallenge(args.codeVerifier) !== code.codeChallenge) throw new Error("Invalid PKCE verifier");
      } else if (method === "PLAIN") {
        if (args.codeVerifier !== code.codeChallenge) throw new Error("Invalid PKCE verifier");
      }
    }
    await ctx.db.patch(code._id, { usedAt: Date.now() });
    const token = randomToken("sgym_oauth");
    const refreshToken = randomToken("sgym_refresh");
    const now = Date.now();
    const clientLabel = client?.clientName ?? (isGoogleRedirectUri(args.redirectUri || code.redirectUri) ? "Google Gemini" : "ChatGPT MCP");
    await ctx.db.insert("mcpAccessTokens", {
      userId: code.userId,
      tokenHash: await sha256(token),
      label: clientLabel,
      createdAt: now,
      expiresAt: now + OAUTH_ACCESS_TOKEN_TTL_MS,
    });
    await ctx.db.insert("mcpOAuthRefreshTokens", {
      tokenHash: await sha256(refreshToken),
      clientId: effectiveClientId,
      userId: code.userId,
      createdAt: now,
      expiresAt: now + OAUTH_REFRESH_TOKEN_TTL_MS,
    });
    return {
      access_token: token,
      token_type: "Bearer",
      expires_in: Math.floor(OAUTH_ACCESS_TOKEN_TTL_MS / 1000),
      refresh_token: refreshToken,
      scope: "mcp",
    };
  },
});

export const refreshOAuthAccessToken = internalMutation({
  args: { refreshToken: v.string(), clientId: v.string(), clientSecret: v.string() },
  handler: async (ctx, args) => {
    const client = await ctx.db.query("mcpOAuthClients").withIndex("by_client_id", (q) => q.eq("clientId", args.clientId)).unique();
    const refreshTokenHash = await sha256(args.refreshToken);
    const stored = await ctx.db.query("mcpOAuthRefreshTokens").withIndex("by_token_hash", (q) => q.eq("tokenHash", refreshTokenHash)).unique();
    const builtIn = isBuiltInClient(args.clientId, "");
    const clientCredentialsValid = builtIn || client?.tokenEndpointAuthMethod === "none"
      ? true
      : Boolean(client?.clientSecretHash && await constantTimeEqualString(await sha256(args.clientSecret), client.clientSecretHash));
    if ((!client && !builtIn) || !stored || stored.clientId !== args.clientId || stored.revokedAt || stored.expiresAt <= Date.now() || !clientCredentialsValid) {
      throw new Error("Invalid refresh token or client credentials");
    }
    const token = randomToken("sgym_oauth");
    const now = Date.now();
    await ctx.db.patch(stored._id, { lastUsedAt: now });
    const clientLabel = client?.clientName ?? (args.clientId === "gemini" || args.clientId === "google" ? "Google Gemini" : "ChatGPT MCP");
    await ctx.db.insert("mcpAccessTokens", {
      userId: stored.userId,
      tokenHash: await sha256(token),
      label: clientLabel,
      createdAt: now,
      expiresAt: now + OAUTH_ACCESS_TOKEN_TTL_MS,
    });
    return {
      access_token: token,
      token_type: "Bearer",
      expires_in: Math.floor(OAUTH_ACCESS_TOKEN_TTL_MS / 1000),
      refresh_token: args.refreshToken,
      scope: "mcp",
    };
  },
});

export const revokeOAuthToken = internalMutation({
  args: { token: v.string(), clientId: v.string(), clientSecret: v.string() },
  handler: async (ctx, { token, clientId, clientSecret }) => {
    const client = await ctx.db.query("mcpOAuthClients").withIndex("by_client_id", (q) => q.eq("clientId", clientId)).unique();
    const builtIn = isBuiltInClient(clientId, "");
    const clientCredentialsValid = builtIn || client?.tokenEndpointAuthMethod === "none"
      ? true
      : Boolean(client?.clientSecretHash && await constantTimeEqualString(await sha256(clientSecret), client.clientSecretHash));
    if ((!client && !builtIn) || !clientCredentialsValid) {
      throw new Error("Invalid client credentials");
    }
    const tokenHash = await sha256(token);
    const refreshToken = await ctx.db.query("mcpOAuthRefreshTokens").withIndex("by_token_hash", (q) => q.eq("tokenHash", tokenHash)).unique();
    if (refreshToken && refreshToken.clientId !== clientId) return;
    if (refreshToken && !refreshToken.revokedAt) {
      await ctx.db.patch(refreshToken._id, { revokedAt: Date.now() });
      return;
    }
    const accessToken = await ctx.db.query("mcpAccessTokens").withIndex("by_token_hash", (q) => q.eq("tokenHash", tokenHash)).unique();
    if (accessToken && !accessToken.revokedAt) await ctx.db.patch(accessToken._id, { revokedAt: Date.now() });
  },
});

export const setupOAuth = mutation({
  args: {
    authServerUrl: v.optional(v.string()),
    resourceUrl: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const siteUrl = (process.env.CONVEX_SITE_URL ?? "").replace(/\/$/, "");
    if (!siteUrl) {
      throw new Error("CONVEX_SITE_URL is not configured");
    }

    // Keep OAuth issuer/resource URLs canonical. OAuth clients compare the
    // issuer discovered in protected-resource metadata with the `issuer`
    // field in authorization-server metadata as exact strings.
    const authServerUrl = (args.authServerUrl ?? siteUrl).replace(/\/$/, "");
    const resourceUrl = (args.resourceUrl ?? `${siteUrl}/mcp`).replace(/\/$/, "");
    if (authServerUrl !== siteUrl || resourceUrl !== `${siteUrl}/mcp`) {
      throw new Error("OAuth setup must use this deployment's canonical issuer and MCP resource URLs");
    }

    await gateway.setOAuthConfig(ctx, {
      authServerUrl,
      resourceUrl,
    });

    return {
      ok: true as const,
      authServerUrl,
      resourceUrl,
      discoveryUrl: `${siteUrl}/.well-known/oauth-protected-resource/mcp`,
    };
  },
});

export const pruneMcpState = internalMutation({
  args: {},
  handler: async (ctx) => {
    const day = 24 * 60 * 60 * 1000;
    await gateway.pruneAuditEntries(ctx, 14 * day);
    await gateway.pruneSessions(ctx, 2 * day);
    await gateway.pruneResourceSubscriptions(ctx);
    await pruneMcpUsageDays(ctx);
  },
});

/** Save a planned workout for display in the signed-in user's coach chat. */
export const planWorkout = mutation({
  args: {
    caller: mcpCallerValidator,
    sourceConversationId: v.optional(v.string()),
    title: v.string(),
    plannedBy: v.optional(v.string()),
    userQuestion: v.optional(v.string()),
    scheduledFor: v.optional(v.string()),
    comments: v.optional(v.string()),
    exercises: v.array(v.object({
      exerciseName: v.string(), notes: v.optional(v.string()),
      sets: v.array(workoutPlanSetValidator),
    })),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("Unauthorized");
    const title = args.title.trim().slice(0, 120);
    if (!title) throw new Error("Workout title is required.");
    if (!args.exercises.length) throw new Error("Add at least one exercise.");
    if (args.exercises.some((exercise) => !exercise.exerciseName.trim() || !exercise.sets.length)) {
      throw new Error("Each exercise needs a name and at least one set.");
    }
    validateWorkoutPlan(args.exercises);
    const createdAt = Date.now();
    const plannedBy = args.plannedBy?.trim().slice(0, 80) || "AI agent";
    const userQuestion = args.userQuestion?.trim().slice(0, 500) || "Plan a workout";
    const workout = {
      title,
      plannedBy,
      userQuestion,
      scheduledFor: args.scheduledFor?.trim().slice(0, 80) || undefined,
      comments: args.comments?.trim().slice(0, 4000) || undefined,
      exercises: args.exercises.map((exercise) => ({
        ...exercise,
        exerciseName: exercise.exerciseName.trim().slice(0, 120),
        sets: exercise.sets.map((set) => ({ ...set, notes: set.notes?.slice(0, 300) })),
      })),
      createdAt,
    };
    const planId = await ctx.db.insert("plannedWorkouts", { userId, ...workout,
      sourceConversationId: args.sourceConversationId?.slice(0, 160),
    });
    return {
      planId,
      workout: { ...workout, id: planId },
      title,
      plannedBy,
      userQuestion,
      link: appLink("planned-workouts", planId),
      createdAt: new Date(createdAt).toISOString(),
      status: "saved_for_coach_chat",
    };
  },
});

const planExerciseArgs = {
  exerciseName: v.string(),
  notes: v.optional(v.string()),
  sets: v.array(workoutPlanSetValidator),
};

/** Change part of an owned saved plan in place: swap, remove, add or re-set exercises. */
export const revisePlan = mutation({
  args: {
    caller: mcpCallerValidator,
    planId: v.id("plannedWorkouts"),
    title: v.optional(v.string()),
    comments: v.optional(v.string()),
    changes: v.optional(v.array(v.object({
      exerciseName: v.string(),
      replaceWith: v.optional(v.string()),
      remove: v.optional(v.boolean()),
      notes: v.optional(v.string()),
      sets: v.optional(v.array(workoutPlanSetValidator)),
    }))),
    addExercises: v.optional(v.array(v.object({ ...planExerciseArgs, afterExerciseName: v.optional(v.string()) }))),
  },
  handler: async (ctx, args) => {
    const userId = userIdFromSubject(args.caller.subject);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("Unauthorized");
    const plan = await ctx.db.get(args.planId);
    // Another user's plan is reported exactly like a missing one.
    if (!plan || plan.userId !== userId || plan.deletionToken !== undefined) throw new Error("Plan not found. Use the plan id returned by sgym_plan_workout.");
    const title = args.title === undefined ? plan.title : args.title.trim().slice(0, 120);
    if (!title) throw new Error("Workout title is required.");
    if (!args.changes?.length && !args.addExercises?.length && args.title === undefined && args.comments === undefined) {
      throw new Error("Send at least one change.");
    }
    const editVersion = (plan.editVersion ?? 0) + 1;
    const current = identifyPlanExercises(plan.exercises, `v${editVersion - 1}`);
    const exercises = identifyPlanExercises(revisePlanExercises(current, args.changes, args.addExercises), `v${editVersion}`);
    const comments = args.comments === undefined ? plan.comments : args.comments.trim().slice(0, 4000) || undefined;
    await ctx.db.patch(args.planId, { title, comments, exercises, editVersion });
    const plannedBy = plan.plannedBy ?? "AI agent";
    return {
      planId: args.planId,
      workout: {
        title, plannedBy, userQuestion: plan.userQuestion ?? "Plan a workout",
        scheduledFor: plan.scheduledFor, comments, exercises, createdAt: plan.createdAt, id: args.planId,
      },
      title,
      plannedBy,
      link: appLink("planned-workouts", args.planId),
      status: "plan_revised",
    };
  },
});
