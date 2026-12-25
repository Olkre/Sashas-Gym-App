import { v } from "convex/values";
import { internalMutation } from "./_generated/server";

/** Run once per deployment after releasing the clients; safe to repeat. */
export const addNeck = internalMutation({
  args: {},
  returns: v.id("muscleGroups"),
  handler: async (ctx) => {
    const existing = await ctx.db.query("muscleGroups").withIndex("by_name", (q) => q.eq("name", "Neck")).first();
    if (existing) return existing._id;
    const back = await ctx.db.query("muscleGroupCategories").withIndex("by_name", (q) => q.eq("name", "Back")).first();
    if (!back) throw new Error("Back muscle category not found");
    return await ctx.db.insert("muscleGroups", { name: "Neck", categoryId: back._id, createdAt: Date.now() });
  },
});
