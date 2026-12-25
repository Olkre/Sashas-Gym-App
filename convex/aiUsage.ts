import { v } from "convex/values";
import { getAuthUserId } from "@convex-dev/auth/server";
import { internalMutation, internalQuery, query } from "./_generated/server";

export const WEEKLY_AI_TOKEN_LIMIT = 10_000_000;

function utcWeekStart(now: number) {
  const date = new Date(now);
  const daysSinceMonday = (date.getUTCDay() + 6) % 7;
  return Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate() - daysSinceMonday);
}

async function usageForWeek(ctx: any, userId: any, periodStart: number) {
  return await ctx.db
    .query("aiUsageByWeek")
    .withIndex("by_user_period_start", (q: any) =>
      q.eq("userId", userId).eq("periodStart", periodStart),
    )
    .unique();
}

/** Returns only the authenticated user's current UTC-week usage and allowance. */
export const myWeeklyUsage = query({
  args: {},
  returns: v.object({
    periodStart: v.number(),
    inputTokens: v.number(),
    outputTokens: v.number(),
    usedTokens: v.number(),
    requestCount: v.number(),
    weeklyLimit: v.number(),
    remainingTokens: v.number(),
  }),
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) throw new Error("Unauthorized");

    const periodStart = utcWeekStart(Date.now());
    const usage = await usageForWeek(ctx, userId, periodStart);
    const inputTokens = usage?.inputTokens ?? 0;
    const outputTokens = usage?.outputTokens ?? 0;
    const usedTokens = inputTokens + outputTokens;

    return {
      periodStart,
      inputTokens,
      outputTokens,
      usedTokens,
      requestCount: usage?.requestCount ?? 0,
      weeklyLimit: WEEKLY_AI_TOKEN_LIMIT,
      remainingTokens: Math.max(0, WEEKLY_AI_TOKEN_LIMIT - usedTokens),
    };
  },
});

/** Internal preflight check used before each model call. */
export const coachWeeklyUsage = internalQuery({
  args: { userId: v.id("users") },
  returns: v.object({ usedTokens: v.number(), remainingTokens: v.number() }),
  handler: async (ctx, { userId }) => {
    const usage = await usageForWeek(ctx, userId, utcWeekStart(Date.now()));
    const usedTokens = (usage?.inputTokens ?? 0) + (usage?.outputTokens ?? 0);
    return {
      usedTokens,
      remainingTokens: Math.max(0, WEEKLY_AI_TOKEN_LIMIT - usedTokens),
    };
  },
});

/** Adds one successful model call to the user's UTC-week usage aggregate. */
export const recordCoachUsage = internalMutation({
  args: {
    userId: v.id("users"),
    inputTokens: v.number(),
    outputTokens: v.number(),
  },
  handler: async (ctx, { userId, inputTokens, outputTokens }) => {
    const now = Date.now();
    const periodStart = utcWeekStart(now);
    const existing = await usageForWeek(ctx, userId, periodStart);

    if (existing) {
      await ctx.db.patch(existing._id, {
        inputTokens: existing.inputTokens + inputTokens,
        outputTokens: existing.outputTokens + outputTokens,
        requestCount: existing.requestCount + 1,
        updatedAt: now,
      });
      return;
    }

    await ctx.db.insert("aiUsageByWeek", {
      userId,
      periodStart,
      inputTokens,
      outputTokens,
      requestCount: 1,
      updatedAt: now,
    });
  },
});
