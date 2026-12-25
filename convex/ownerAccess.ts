import { getAuthUserId } from "@convex-dev/auth/server";

import type { Id } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";

export async function isOwnerUser(ctx: Pick<QueryCtx, "db">, userId: Id<"users"> | null): Promise<boolean> {
  const configured = process.env.DASHBOARD_OWNER_ID?.trim();
  if (!userId || !configured || userId !== ctx.db.normalizeId("users", configured)) return false;
  return (await ctx.db.get(userId)) !== null;
}

/** Resolves the signed-in owner, or throws without revealing whether the account exists. */
export async function requireOwnerUserId(ctx: QueryCtx): Promise<Id<"users">> {
  const userId = await getAuthUserId(ctx);
  if (!userId || !(await isOwnerUser(ctx, userId))) throw new Error("Forbidden");
  return userId;
}
