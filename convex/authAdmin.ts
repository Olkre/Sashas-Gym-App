import { v } from "convex/values";
import { internalMutation } from "./_generated/server";

/**
 * One-time operator utility. Invoke only through an authenticated Convex admin
 * client; this internal function is not callable from application clients.
 */
export const replacePasswordHash = internalMutation({
  args: {
    email: v.string(),
    secretHash: v.string(),
  },
  returns: v.number(),
  handler: async (ctx, args) => {
    const email = args.email.trim().toLowerCase();
    if (!email || args.secretHash.length > 1000) {
      throw new Error("Invalid email or password hash");
    }

    const account = await ctx.db
      .query("authAccounts")
      .withIndex("providerAndAccountId", (q) =>
        q.eq("provider", "password").eq("providerAccountId", email),
      )
      .unique();
    if (!account) {
      throw new Error(`No password account found for ${email}`);
    }

    await ctx.db.patch(account._id, { secret: args.secretHash });

    const sessions = await ctx.db
      .query("authSessions")
      .withIndex("userId", (q) => q.eq("userId", account.userId))
      .take(1001);
    if (sessions.length > 1000) {
      throw new Error("Too many active sessions to revoke in one operation");
    }

    for (const session of sessions) {
      const refreshTokens = await ctx.db
        .query("authRefreshTokens")
        .withIndex("sessionId", (q) => q.eq("sessionId", session._id))
        .take(1001);
      if (refreshTokens.length > 1000) {
        throw new Error("Too many refresh tokens to revoke in one operation");
      }
      for (const refreshToken of refreshTokens) {
        await ctx.db.delete(refreshToken._id);
      }
      await ctx.db.delete(session._id);
    }

    return sessions.length;
  },
});
