import { getAuthUserId } from "@convex-dev/auth/server";
import { internalQuery } from "./_generated/server";

export const GUEST_DATA_EMAIL = "test@gmail.com";

export const getGuestDataUserId = internalQuery({
  args: {},
  handler: async (ctx) => {
    const guestUser = await ctx.db
      .query("users")
      .withIndex("email", (q) => q.eq("email", GUEST_DATA_EMAIL))
      .first();
    return guestUser?._id ?? null;
  },
});

/**
 * Anonymous Vite visitors may read the configured demo account's data.
 * Authenticated callers always resolve to their own account.
 */
export async function getGuestAwareUserId(ctx: any) {
  const authenticatedUserId = await getAuthUserId(ctx);
  if (authenticatedUserId) return authenticatedUserId;

  const guestUser = await ctx.db
    .query("users")
    .withIndex("email", (q: any) => q.eq("email", GUEST_DATA_EMAIL))
    .first();
  return guestUser?._id ?? null;
}
