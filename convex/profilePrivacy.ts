import type { Id } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";

/** Private training is visible only to its owner, regardless of follows. */
export async function canViewProfileTraining(ctx: QueryCtx, viewerId: Id<"users"> | null, ownerId: Id<"users">): Promise<boolean> {
  if (viewerId === ownerId) return true;
  const profile = await ctx.db.query("profiles")
    .withIndex("by_user", (q) => q.eq("userId", ownerId)).first();
  return profile?.isPrivate !== true;
}

/** Resolve once per participant, so repeated sessions do not repeat reads. */
export async function visibleTrainingUserIds(ctx: QueryCtx, viewerId: Id<"users"> | null, ownerIds: Id<"users">[]): Promise<Set<string>> {
  const uniqueIds = [...new Set(ownerIds)];
  const visible = await Promise.all(uniqueIds.map(async (id) =>
    await canViewProfileTraining(ctx, viewerId, id) ? String(id) : null));
  return new Set(visible.filter((id): id is string => id !== null));
}
