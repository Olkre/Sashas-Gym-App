import { v } from "convex/values";
import { query } from "./_generated/server";

export const harnessValidator = v.union(v.literal("shipped"), v.literal("sgym"), v.literal("vercel"), v.literal("openai"), v.literal("pi"));
export const status = query({
  args: {},
  returns: v.object({ configured: v.boolean(), piConfigured: v.boolean() }),
  handler: async () => ({
    configured: Boolean(process.env.OPENROUTER_API_KEY),
    piConfigured: Boolean(process.env.SGYM_PI_WORKER_URL && process.env.SGYM_PI_BRIDGE_SECRET),
  }),
});
