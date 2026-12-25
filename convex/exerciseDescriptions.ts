import { v } from "convex/values";
import { action, internalMutation } from "./_generated/server";
import { internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { generateExerciseDescription, descriptionInput } from "./lib/exerciseDescription";

const result = v.object({ description: v.string() });

/** Draft only: never writes to an exercise or a person's manual description. */
export const generate = action({
  args: { name: v.string(), exerciseType: v.string() },
  returns: result,
  handler: async (ctx, args): Promise<{ description: string }> => {
    if (!await ctx.auth.getUserIdentity()) throw new Error("Unauthorized");
    const input = descriptionInput(args.name, args.exerciseType);
    const key = process.env.OPENROUTER_API_KEY ?? process.env.openrouter;
    if (!key) throw new Error("Description generation is unavailable.");
    const reservation: { id: Id<"exerciseDescriptionDrafts">; description: string | null } = await ctx.runMutation(internal.exerciseDescriptions.reserve, input);
    if (reservation.description) return { description: reservation.description };
    const description = await generateExerciseDescription(input.name, input.exerciseType, key);
    await ctx.runMutation(internal.exerciseDescriptions.complete, { id: reservation.id, description });
    return { description };
  },
});

/** Cache only generated text, not user edits. Reservations bound spend and
 * suppress concurrent calls; failed requests can be retried after 20 seconds. */
export const reserve = internalMutation({
  args: { name: v.string(), exerciseType: v.string() },
  returns: v.object({ id: v.id("exerciseDescriptionDrafts"), description: v.union(v.string(), v.null()) }),
  handler: async (ctx, args) => {
    const normalizedName = args.name.toLowerCase().replace(/\s+/g, " ");
    const prior = await ctx.db.query("exerciseDescriptionDrafts")
      .withIndex("by_name_type", q => q.eq("normalizedName", normalizedName).eq("exerciseType", args.exerciseType)).order("desc").first();
    if (prior?.description) return { id: prior._id, description: prior.description };
    const now = Date.now();
    if (prior && now - prior.createdAt < 20_000) throw new Error("A description is already being generated. Try again shortly.");
    // Hard deployment-wide ceiling, including failures, before any paid call.
    const recent = await ctx.db.query("exerciseDescriptionDrafts").withIndex("by_created", q => q.gte("createdAt", now - 86_400_000)).take(200);
    if (recent.length >= 200) throw new Error("Description generation has reached its daily limit. You can still write your own.");
    const id = await ctx.db.insert("exerciseDescriptionDrafts", { normalizedName, exerciseType: args.exerciseType, createdAt: now });
    return { id, description: null };
  },
});

export const complete = internalMutation({
  args: { id: v.id("exerciseDescriptionDrafts"), description: v.string() },
  returns: v.null(),
  handler: async (ctx, args) => {
    await ctx.db.patch(args.id, { description: args.description });
    return null;
  },
});
