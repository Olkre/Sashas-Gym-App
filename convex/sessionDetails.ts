import { v } from "convex/values";
import type { Id } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";

const metricFields = ["reps", "weightLb", "durationMinutes", "distanceMiles", "calories", "effort", "durationSeconds", "quality"] as const;
export const sessionDetailsValidator = v.object({
  id: v.id("gymSessions"), title: v.string(), notes: v.string(), status: v.string(),
  startedAt: v.string(), endedAt: v.union(v.string(), v.null()), durationMinutes: v.union(v.number(), v.null()),
  exercises: v.array(v.object({ exerciseName: v.string(), notes: v.optional(v.string()),
    sets: v.array(v.object({ reps: v.optional(v.number()), weightLb: v.optional(v.number()),
      durationMinutes: v.optional(v.number()), distanceMiles: v.optional(v.number()),
      calories: v.optional(v.number()), effort: v.optional(v.number()),
      durationSeconds: v.optional(v.number()), quality: v.optional(v.number()), notes: v.optional(v.string()),
    })),
  })),
});

/** Complete owned-session evidence, already shaped for exercise replacement. */
export async function readSessionDetails(ctx: QueryCtx, userId: Id<"users">, sessionId: Id<"gymSessions">) {
  const session = await ctx.db.get(sessionId);
  if (!session || session.userId !== userId) throw new Error("Session not found.");
  const [exercises, sets] = await Promise.all([
    ctx.db.query("sessionExercises").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).take(501),
    ctx.db.query("exerciseSets").withIndex("by_session_order", (q) => q.eq("sessionId", sessionId)).take(4001),
  ]);
  if (exercises.length > 500 || sets.length > 4000) throw new Error("This session is too large for a complete tool snapshot. Edit it in the app; no partial replacement is safe.");
  const byExercise = new Map<string, typeof sets>();
  for (const set of sets) {
    const key = String(set.sessionExerciseId);
    const group = byExercise.get(key) ?? [];
    group.push(set); byExercise.set(key, group);
  }
  return {
    id: sessionId, title: session.title ?? "Workout", notes: session.notes ?? "", status: session.status,
    startedAt: new Date(session.startedAt).toISOString(),
    endedAt: session.endedAt == null ? null : new Date(session.endedAt).toISOString(),
    durationMinutes: session.endedAt == null ? null : (session.endedAt - session.startedAt) / 60000,
    exercises: await Promise.all(exercises.map(async (exercise) => {
      const definition = await ctx.db.get(exercise.exerciseId);
      return { exerciseName: definition?.name ?? "Unknown exercise", ...(exercise.notes !== undefined ? { notes: exercise.notes } : {}),
        sets: (byExercise.get(String(exercise._id)) ?? []).map((set) => ({
          ...Object.fromEntries(metricFields.flatMap((key) => typeof set.metrics?.[key] === "number" ? [[key, set.metrics[key]]] : [])),
          ...(set.notes !== undefined ? { notes: set.notes } : {}),
        })),
      };
    })),
  };
}
