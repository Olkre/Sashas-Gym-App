import { completeWorkoutSetValidator, editSessionExerciseValidator, sessionSetSuggestionInput, workoutPlanSetValidator } from "./workoutToolValidators";
import { bodymapDataResultValidator, bodymapArgs, bodymapPeriodValidator, bodymapOptionsValidator, bodymapResultValidator } from "./bodymapConfig";
import { v } from "convex/values";
import { defineMcpMutation, defineMcpQuery, mcpCallerValidator, type McpToolRegistration } from "convex-mcp-gateway";
import { api, internal } from "./_generated/api";
import { BODYMAP_RESOURCE_URI } from "./bodymapUi";

export const activeSetValueArgs = {
  reps: v.optional(v.number()),
  weightLb: v.optional(v.number()),
  durationMinutes: v.optional(v.number()),
  distanceMiles: v.optional(v.number()),
  calories: v.optional(v.number()),
  effort: v.optional(v.number()),
  durationSeconds: v.optional(v.number()),
  quality: v.optional(v.number()),
  notes: v.optional(v.string()),
};

export const tools: McpToolRegistration[] = [
  defineMcpQuery({
    name: "sgym_session_details", title: "Session details",
    description: "Read one owned workout by exact sessionId from sgym_recent_sessions. Returns ISO-8601 start/end timestamps, title, notes, and the complete exercises/sets list including notes. Read this before editing a workout. Sets are listed in order; their 1-based positions are the setNumber values sgym_edit_session uses. Never substitute a recent-session summary for this complete snapshot.",
    fn: api.mcp.sessionDetails,
    args: { caller: mcpCallerValidator, sessionId: v.id("gymSessions") },
    identityArg: "caller", annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_whoami",
    title: "Who am I",
    description:
      "Return the authenticated Convex subject for the current MCP caller.",
    fn: api.mcp.whoami,
    args: { caller: mcpCallerValidator },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_app_versions",
    title: "App versions",
    description:
      "Owner only: list which SGym app version, build, OS version, and platform each user last opened, with each user's name or email and last-seen time, plus counts of users per platform and version. Users whose app predates version tracking appear with null platform and version (unknown / pre-tracking). Other accounts get a Forbidden error.",
    fn: internal.mcp.appVersions,
    args: { caller: mcpCallerValidator },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_recent_sessions",
    title: "Recent sessions",
    description: "List the signed-in user's recent completed workouts, with a link to each workout in SGym.",
    fn: api.mcp.recentSessions,
    args: {
      caller: mcpCallerValidator,
      limit: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_calendar_summary",
    title: "Calendar summary",
    description:
      "Return streak and calendar session totals for the signed-in user.",
    fn: api.mcp.calendarSummary,
    args: {
      caller: mcpCallerValidator,
      days: v.optional(v.number()),
      timeZone: v.optional(v.string()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_get_body_weight",
    title: "Get body weight",
    description:
      "Return the signed-in user's logged body weight (their weigh-ins, the same data as the app's weight progress): the latest entry, the previous one, change since previous and since the oldest returned entry, and up to limit recent entries (default 5, max 30), newest first. Each entry has weight in the requested unit (unit lb or kg; omit to use the user's preferred unit, otherwise pounds), plus weightLb, weightKg, and an ISO-8601 recordedAt date. Use this, not profile settings, for BMI, relative-strength, calorie, or any other question that needs the user's current weight. If hasEntries is false the user has no weight logged: say so and ask for it instead of guessing.",
    fn: api.mcp.bodyWeight,
    args: {
      caller: mcpCallerValidator,
      unit: v.optional(v.union(v.literal("lb"), v.literal("kg"))),
      limit: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_unfinished_session",
    title: "Unfinished session",
    description:
      "Return the signed-in user's active unfinished workout, if any. When one exists, session includes the original id, startedAt, durationMinutes, and status fields plus title, notes, and exercises in order. Each exercise has sessionExerciseId, exerciseId, name, exerciseType, order, notes, and sets. Each set has setId, order (1-based position), kind, reps, weightLb (pounds), durationMinutes, durationSeconds, distanceMiles, calories, effort, quality, completed, and notes. completed is true when the set has logged work. Exercises with pending set suggestions include them in setSuggestions. Does not start a workout; call sgym_start_session to begin one.",
    fn: api.mcp.unfinishedSession,
    args: { caller: mcpCallerValidator },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpMutation({
    name: "sgym_set_body_weight",
    title: "Log body weight",
    description:
      "Log a new weigh-in for the signed-in user, exactly as the app's weigh-in does; it appears in their weight progress. Only call when the user states their current weight or explicitly asks to log it; never infer, estimate, or reuse a weight from a calculation. Pass weight and its unit (lb or kg; omit to use the user's preferred unit, otherwise pounds); weights up to 1400 lb are accepted. recordedAt is an optional ISO-8601 timestamp for a past weigh-in and defaults to now. Returns created and the saved entry (weight, unit, weightLb, weightKg, recordedAt). Repeating an identical undated call within a minute does not add a duplicate. Does not change training setup or profile settings.",
    fn: api.mcp.setBodyWeight,
    args: {
      caller: mcpCallerValidator,
      weight: v.number(),
      unit: v.optional(v.union(v.literal("lb"), v.literal("kg"))),
      recordedAt: v.optional(v.string()),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
    },
  }),
  defineMcpMutation({
    name: "sgym_start_session",
    title: "Start session",
    description:
      "Start the signed-in user's active workout the same way the app's Start session button does. Optional title (up to 120 characters) and notes (up to 2000) are saved only when a new workout is created; longer text is shortened. Pass startedAt as unix milliseconds to set the start time, or omit it to start now. If a workout is already active, returns that session unchanged, including any linked workout partners. Safe to call again. Returns sessionId, startedAt, status (active), title, notes, created, and the SGym session link.",
    fn: api.mcp.startSession,
    args: {
      caller: mcpCallerValidator,
      title: v.optional(v.string()),
      notes: v.optional(v.string()),
      startedAt: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
    },
  }),
  defineMcpMutation({
    name: "sgym_add_exercise_to_unfinished_session",
    title: "Add exercise to unfinished session",
    description:
      "Add one exercise to the signed-in user's latest active workout. Call sgym_unfinished_session first. If there is no active workout, call sgym_start_session; this tool does not start one. Use sgym_exercises to find the exercise and pass its exact exerciseName. The exercise is added with a blank starter set, and linked workout partners receive the exercise too. Repeating the call is safe and will not add a duplicate.",
    fn: api.mcp.addExerciseToUnfinishedSession,
    args: {
      caller: mcpCallerValidator,
      exerciseName: v.string(),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
    },
  }),
  defineMcpMutation({
    name: "sgym_add_set_to_unfinished_session",
    title: "Add set to unfinished session",
    description:
      "Add a set to an exercise already in the signed-in user's active workout. Identify the exercise with sessionExerciseId or the exact exerciseName from sgym_unfinished_session. Omit metric fields to append a blank set (a trailing blank set is reused). Pass reps and weightLb for strength, durationMinutes/distanceMiles/calories/effort for cardio, durationMinutes/effort for activity, or durationSeconds/quality plus optional weightLb (added load, e.g. a weighted hang) for holds. Weight is pounds. A filled strength set also leaves the usual blank trailing set the app shows. If there is no active workout, call sgym_start_session first. Does not edit history.",
    fn: api.mcp.addSetToUnfinishedSession,
    args: {
      caller: mcpCallerValidator,
      sessionExerciseId: v.optional(v.id("sessionExercises")),
      exerciseName: v.optional(v.string()),
      ...activeSetValueArgs,
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
    },
  }),
  defineMcpMutation({
    name: "sgym_suggest_sets_in_unfinished_session",
    title: "Suggest sets in the active workout",
    description:
      "Send sets directly to an exercise in the signed-in user's active workout for them to accept or dismiss in Fast Gym. Use when the user asks for suggested sets in their current workout. First call sgym_unfinished_session and use its sessionExerciseId. Use reps and optional weightLb for strength, durationSeconds and optional weightLb (added load) for holds, or durationMinutes and optional distanceMiles for cardio (activity uses durationMinutes only). Optionally set role to warmup or working. Suggestions appear in order, and only the user can log them from the app. This does not create a plan or log sets. If there is no active workout, call sgym_start_session first.",
    fn: internal.mcp.suggestSetsInUnfinishedSession,
    args: {
      caller: mcpCallerValidator,
      sessionExerciseId: v.id("sessionExercises"),
      sets: v.array(sessionSetSuggestionInput),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false },
  }),
  defineMcpMutation({
    name: "sgym_update_set_in_unfinished_session",
    title: "Update set in unfinished session",
    description:
      "Update one set in the signed-in user's active workout. Pass setId, or an exercise (sessionExerciseId or exact exerciseName) plus setOrder (1-based position from sgym_unfinished_session). Send only the fields that change: reps, weightLb (pounds; for holds it is the added load), durationMinutes, distanceMiles, calories, effort, durationSeconds, quality, or notes. completed=false clears the set back to empty. Fields must match the exercise type. If there is no active workout, call sgym_start_session first. Does not edit history or other users.",
    fn: api.mcp.updateSetInUnfinishedSession,
    args: {
      caller: mcpCallerValidator,
      setId: v.optional(v.id("exerciseSets")),
      sessionExerciseId: v.optional(v.id("sessionExercises")),
      exerciseName: v.optional(v.string()),
      setOrder: v.optional(v.number()),
      completed: v.optional(v.boolean()),
      ...activeSetValueArgs,
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
    },
  }),
  defineMcpMutation({
    name: "sgym_remove_set_from_unfinished_session",
    title: "Remove set from unfinished session",
    description:
      "Remove one set from the signed-in user's active workout. Pass setId, or an exercise (sessionExerciseId or exact exerciseName) plus setOrder (1-based position). Errors with \"No active workout. Call sgym_start_session first.\" when there is no active workout, or when the set is not in it. Does not edit history.",
    fn: api.mcp.removeSetFromUnfinishedSession,
    args: {
      caller: mcpCallerValidator,
      setId: v.optional(v.id("exerciseSets")),
      sessionExerciseId: v.optional(v.id("sessionExercises")),
      exerciseName: v.optional(v.string()),
      setOrder: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
    },
  }),
  defineMcpMutation({
    name: "sgym_update_unfinished_exercise_notes",
    title: "Update unfinished exercise notes",
    description:
      "Replace the notes on one exercise in the signed-in user's active workout. Pass sessionExerciseId or the exact exerciseName, plus notes. An empty string clears the notes. If there is no active workout, call sgym_start_session first. Does not change sets or history.",
    fn: api.mcp.updateUnfinishedExerciseNotes,
    args: {
      caller: mcpCallerValidator,
      sessionExerciseId: v.optional(v.id("sessionExercises")),
      exerciseName: v.optional(v.string()),
      notes: v.string(),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
    },
  }),
  defineMcpMutation({
    name: "sgym_remove_exercise_from_unfinished_session",
    title: "Remove exercise from unfinished session",
    description:
      "Remove one exercise and its sets from the signed-in user's active workout. Pass sessionExerciseId or the exact exerciseName from sgym_unfinished_session. Errors with \"No active workout. Call sgym_start_session first.\" when there is no active workout, or when the exercise is not in it. Does not edit history.",
    fn: api.mcp.removeExerciseFromUnfinishedSession,
    args: {
      caller: mcpCallerValidator,
      sessionExerciseId: v.optional(v.id("sessionExercises")),
      exerciseName: v.optional(v.string()),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
    },
  }),
  defineMcpMutation({
    name: "sgym_reorder_unfinished_session",
    title: "Reorder unfinished session",
    description:
      "Reorder the exercises in the signed-in user's active workout. Pass sessionExerciseIds or exerciseNames listing every current exercise exactly once, in the desired order. Errors with \"No active workout. Call sgym_start_session first.\" when there is no active workout, or when the list does not match the workout. Does not add, remove, or edit history.",
    fn: api.mcp.reorderUnfinishedSession,
    args: {
      caller: mcpCallerValidator,
      sessionExerciseIds: v.optional(v.array(v.id("sessionExercises"))),
      exerciseNames: v.optional(v.array(v.string())),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
    },
  }),
  defineMcpMutation({
    name: "sgym_finish_unfinished_session",
    title: "Finish unfinished session",
    description:
      "Finish the signed-in user's active workout the same way the app does: drop empty sets, mark the session completed, and record duration. Errors with \"No active workout. Call sgym_start_session first.\" when there is no active workout. Does not edit other users or already completed history.",
    fn: api.mcp.finishUnfinishedSession,
    args: { caller: mcpCallerValidator },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
    },
  }),
  defineMcpQuery({
    name: "sgym_exercises",
    title: "Find exercises",
    description:
      "Fuzzy-search the exercise library by name. Handles reordered/missing words and typos. Results include your session and set counts and are ranked with exact name similarity first, then exercises you have performed more often. Call this before progress/details when an exercise name may be approximate; pass the returned exact exerciseName to the next tool.",
    fn: api.mcp.exercises,
    args: {
      caller: mcpCallerValidator,
      search: v.optional(v.string()),
      limit: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpMutation({
    name: "sgym_create_exercise",
    title: "Create exercise",
    description:
      "Create an exercise with a name, description, equipment type, and muscle activations. First call without confirmNewExercise to check for similar existing names; if matches are returned, ask the user whether they still need a new exercise and only retry with confirmNewExercise=true after they confirm.",
    fn: api.mcp.createExercise,
    args: {
      caller: mcpCallerValidator,
      name: v.string(),
      description: v.optional(v.string()),
      exerciseType: v.union(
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
      ),
      muscleActivations: v.array(
        v.object({
          muscleGroupName: v.string(),
          activationPercent: v.number(),
        }),
      ),
      confirmNewExercise: v.optional(v.boolean()),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
    },
  }),
  defineMcpQuery({
    name: "sgym_exercise_list",
    title: "Exercise list",
    description:
      "List exercises that train a muscle group and include when each was last used by the signed-in user.",
    fn: api.mcp.exerciseList,
    args: {
      caller: mcpCallerValidator,
      muscle: v.string(),
      limit: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_exercise_details",
    title: "Exercise details",
    description:
      "Return an exercise's equipment, description, and primary/supporting muscles with activation levels.",
    fn: api.mcp.exerciseDetails,
    args: {
      caller: mcpCallerValidator,
      exerciseName: v.string(),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_exercise_progress",
    title: "Exercise progress",
    description:
      "Return exercise history, volume, and best performance. Pass exerciseId from a prior tool result when available to skip name resolution. Use startDate (inclusive) and endDate (exclusive) ISO dates for a calendar range, or days for a rolling range. Date ranges return every matching session unless limit is explicitly set. Check coverage.truncated before claiming complete history.",
    fn: api.mcp.exerciseProgress,
    args: {
      caller: mcpCallerValidator,
      exerciseName: v.string(),
      exerciseId: v.optional(v.id("exercises")),
      limit: v.optional(v.number()),
      days: v.optional(v.number()),
      startDate: v.optional(v.string()),
      endDate: v.optional(v.string()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_training_load",
    title: "Training load",
    description:
      "Summarize completed workout frequency, sets, volume, and duration over a recent time window.",
    fn: api.mcp.trainingLoad,
    args: {
      caller: mcpCallerValidator,
      days: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_weekly_focus",
    title: "Weekly training focus",
    description:
      "Compare completed sets with the user's muscle-group targets. Pass days for a rolling window or period: thisWeek for the current Monday-start calendar week in the user's time zone.",
    fn: api.mcp.weeklyFocus,
    args: {
      caller: mcpCallerValidator,
      days: v.optional(v.number()),
      period: v.optional(v.literal("thisWeek")),
      timeZone: v.optional(v.string()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_muscle_overview",
    title: "Muscle overview",
    description:
      "Return every individual muscle in the library for a rolling window of days (default 7), including muscles with 0 sets. directSets counts non-blank sets whose activation is at least directSetThresholdPercent (default 50). weightedSets is non-blank sets times activation percent, including muscles below that threshold. Blank sets are skipped: strength with 0 reps and 0 weight, holds with no duration, cardio with no duration or distance, and activity with no duration. lastTrainedAt is the newest session start that gave the muscle any activation above 0. The window is always searched; if the muscle was not trained in the window, up to 120 older completed sessions are searched. Weekly set targets are stored per muscle category, not per muscle, so targetSets and remainingSets are null and categoryTargetSets is the category's weekly goal. Set includeUnfinishedSession to fold the latest active workout into the totals and last-trained times.",
    fn: api.mcp.muscleOverview,
    args: {
      caller: mcpCallerValidator,
      days: v.optional(v.number()),
      directSetThresholdPercent: v.optional(v.number()),
      includeUnfinishedSession: v.optional(v.boolean()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_workout_recommendation",
    title: "Workout recommendation",
    description:
      "Return broad planning evidence for the receiver to prioritize: all muscle categories with 7-day goal deficits and recent-training flags, plus up to 100 deduplicated exercise options by default (maxExercises: 1–200). Includes all category activations, 90-day usage counts, latest logged set metrics, and type-specific starting suggestions. Recently trained and zero-target categories remain available; these are signals, not exclusions. Strength load increases require every working set to reach 12 reps. Inspect coverage.truncated and warnings. Choose the final workout based on the user’s goals and constraints.",
    fn: internal.mcp.workoutRecommendation,
    args: {
      caller: mcpCallerValidator,
      maxExercises: v.optional(v.number()),
    },
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_bodymap",
    title: "Bodymap",
    description:
      "Render reusable body maps. Supply maps with external data, exerciseName, or a UTC period (end exclusive, maximum 31 days); one to four maps. The visual app displays one map, preferring male anatomy when present (otherwise the first map), while the full result remains available to the agent. Supports male/female, front/back/both, side-by-side comparison, or difference (baseline then comparison). Normalize perDay or perWorkout for unequal periods. Recovery and strength require supplied values. Legacy weekly/exercise arguments remain supported. The host retrieves the compact HTML MCP App at ui://sgym/bodymap and delivers this call's configuration separately.",
    fn: internal.mcp.bodymap,
    args: { caller: mcpCallerValidator, ...bodymapArgs },
    returns: bodymapResultValidator,
    identityArg: "caller",
    annotations: { readOnlyHint: true },
    // MCP Apps (SEP-1865): hosts that render UI fetch this resource and
    // display it inline as a sandboxed iframe.
    _meta: {
      ui: { resourceUri: BODYMAP_RESOURCE_URI },
      // Keep the pre-stable MCP Apps metadata shape for hosts that have not
      // migrated to the nested `ui.resourceUri` field yet.
      "ui/resourceUri": BODYMAP_RESOURCE_URI,
    },
  }),
  defineMcpQuery({
    name: "sgym_get_muscle_activation",
    description:
      "Read the caller's per-muscle weighted sets, last trained in the period, and most common exercise. UTC start inclusive/end exclusive; maximum 31 days. No UI required.",
    fn: internal.mcp.getMuscleActivation,
    args: {
      caller: mcpCallerValidator,
      period: v.optional(bodymapPeriodValidator),
      days: v.optional(v.number()),
    },
    returns: bodymapDataResultValidator,
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_get_exercise_muscles",
    description:
      "Read exercise activation percentages using stable anatomy IDs, independently of visualization.",
    fn: internal.mcp.getExerciseMuscles,
    args: { caller: mcpCallerValidator, exerciseName: v.string() },
    returns: bodymapDataResultValidator,
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpQuery({
    name: "sgym_get_training_comparison",
    description:
      "Compare two UTC training windows: comparison minus baseline weighted sets. Supports perDay/perWorkout normalization; empty periods cannot normalize perWorkout. Returns data without requiring UI.",
    fn: internal.mcp.getTrainingComparison,
    args: {
      caller: mcpCallerValidator,
      baseline: bodymapPeriodValidator,
      comparison: bodymapPeriodValidator,
      options: v.optional(bodymapOptionsValidator),
    },
    returns: bodymapResultValidator,
    identityArg: "caller",
    annotations: { readOnlyHint: true },
  }),
  defineMcpMutation({
    name: "sgym_log_session",
    title: "Log past session",
    description:
      "Record a past workout in the signed-in user's history from a natural-language description (useful for migrating data from another app or recounting a workout in words). Parse the user's description into structured exercises and sets before calling: each entry needs an exerciseName matching the SGym library plus its sets (reps/weight for strength, duration/distance for cardio, durationSeconds plus optional weightLb added load for holds, durationMinutes/effort for activity). Resolve ambiguous names with sgym_exercises first; unknown names are reported back without creating a session when nothing resolves. Creates one completed session in history; it never touches the active workout.",
    fn: api.mcp.logSession,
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
          sets: v.array(
            completeWorkoutSetValidator,
          ),
        }),
      ),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
    },
  }),
  defineMcpMutation({
    name: "sgym_delete_session",
    title: "Delete session",
    description: "Delete one workout owned by the signed-in user, including its exercises and sets. Only call when the user explicitly asks to delete it. Use the exact sessionId from sgym_recent_sessions, sgym_session_details, or sgym_unfinished_session; ask which workout if ambiguous. Supports completed, active, and cancelled sessions. Saves a full backup in recentlyDeletedSessions, retaining photos. Returns ok, sessionId, and backupId. No automatic expiry or restore tool. Other users' workouts are never deleted.",
    fn: internal.mcp.deleteSession,
    args: { caller: mcpCallerValidator, sessionId: v.id("gymSessions") },
    identityArg: "caller",
    annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: false },
  }),
  defineMcpMutation({
    name: "sgym_edit_session",
    title: "Edit session",
    description:
      "Edit a completed workout in the signed-in user's history in place. Pass sessionId from sgym_recent_sessions and read sgym_session_details first. Use startedAt and endedAt to change the workout's start and end date/time independently; when changing only a date, preserve that endpoint's existing time-of-day. Optionally update title, notes, and/or durationMinutes. exercises lists only the exercises to change; every exercise you leave out stays exactly as it is. Per exercise: to add one set or change a few, use addSets (appended after the last set) and/or updateSets [{setNumber, set}] where setNumber is the 1-based position from sgym_session_details; to remove a set use {setNumber, remove: true, set: null}. To replace all of an exercise's sets, or add an exercise that is not in the workout, send sets. To remove an exercise, send {exerciseName, remove: true, sets: null}. notes alone updates that exercise's notes. Set positions always refer to the workout as read before this edit. Each set sends only its type's metrics (strength reps/weightLb, cardio durationMinutes/distanceMiles, holds durationSeconds with optional weightLb for added load). Any unknown name or invalid change aborts with no session changes. Never touches the active workout or other users' sessions.",
    fn: api.mcp.editSession,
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
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
    },
  }),
  defineMcpMutation({
    name: "sgym_plan_workout",
    title: "Plan workout",
    description:
      "Save a planned workout to the signed-in user's SGym coach chat. Use this whenever the user asks for a workout plan (for example 'Make a plan for today'), so the app shows it as a plan card instead of a text list. Include userQuestion with the user's request for context (for example, 'Plan a workout for today'), a title, optional scheduled date, comments, exercises with sets, and plannedBy when the agent name is known (for example, 'Claude Agent'). The user's request is shown as a chat message immediately before the workout card. The result includes a link to the saved plan in SGym. Share that link with the user after saving. This does not create or modify a workout session.",
    fn: api.mcp.planWorkout,
    args: {
      caller: mcpCallerValidator,
      title: v.string(),
      plannedBy: v.optional(v.string()),
      userQuestion: v.optional(v.string()),
      scheduledFor: v.optional(v.string()),
      comments: v.optional(v.string()),
      exercises: v.array(
        v.object({
          exerciseName: v.string(),
          notes: v.optional(v.string()),
          sets: v.array(
            workoutPlanSetValidator,
          ),
        }),
      ),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
    },
  }),
  defineMcpMutation({
    name: "sgym_revise_plan",
    title: "Revise plan",
    description:
      "Change part of a saved workout plan in place, without resending the whole plan. Pass planId from sgym_plan_workout (or the id in the plan card). changes lists only the plan exercises to change, matched by their current exerciseName: replaceWith swaps the exercise and keeps its position, sets replaces its sets, notes replaces its notes, and remove: true deletes it. When swapping, send sets with loads that suit the new exercise; without sets the rep scheme is kept and the old weights are dropped. addExercises appends new exercises, or inserts each after afterExerciseName. Exercises you leave out are unchanged. title and comments are optional updates. Any unknown exercise name aborts with no change. Use exact exercise names from the user's library. Returns a link to the revised plan in SGym. This never creates or modifies a workout session.",
    fn: api.mcp.revisePlan,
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
      addExercises: v.optional(v.array(v.object({
        exerciseName: v.string(),
        notes: v.optional(v.string()),
        sets: v.array(workoutPlanSetValidator),
        afterExerciseName: v.optional(v.string()),
      }))),
    },
    identityArg: "caller",
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
    },
  }),
];
