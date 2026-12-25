import { v } from "convex/values";
import { internalAction } from "./_generated/server";
import { internal } from "./_generated/api";
import { runCoachChat } from "./coach";
import { createRunPersistence } from "./coachRunPersistence";

/** Claim once. Failed or interrupted generations are never automatically replayed. */
export const execute = internalAction({
  args: { runId: v.id("coachRuns") }, returns: v.null(),
  handler: async (ctx, { runId }) => {
    if (!await ctx.runMutation(internal.sharedCoach.claim, { runId })) return null;
    const input = await ctx.runQuery(internal.sharedCoach.workerInput, { runId });
    if (!input) return null;
    const persistence = createRunPersistence(ctx, runId, input.snapshot);
    try {
      const result = await runCoachChat(ctx, { message: input.message, model: input.model, history: input.history, conversationId: input.clientId, context: input.context, timeZone: input.timeZone },
        persistence.chunk, persistence.activity, undefined, { assertActive: persistence.assertActive, ownerId: input.userId });
      await persistence.finish(result.followUps);
    } catch (error) {
      await persistence.finish(undefined, error instanceof Error ? error.message : "Coach could not complete this turn.");
    }
    return null;
  },
});
