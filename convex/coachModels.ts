import { v } from "convex/values";

import { getAuthUserId } from "@convex-dev/auth/server";

import type { Id } from "./_generated/dataModel";
import { internalMutation, internalQuery, query } from "./_generated/server";
import { isOwnerUser } from "./ownerAccess";

const coachModelPublicValidator = v.object({
  id: v.string(),
  label: v.string(),
  pricePerMillionUsd: v.optional(v.object({
    input: v.number(),
    output: v.number(),
  })),
  speed: v.optional(v.object({
    tokensPerSecond: v.optional(v.number()),
  })),
});

type CoachModel = typeof coachModelPublicValidator.type;

export const DEFAULT_COACH_MODELS = [
  // OpenRouter catalog estimates. Actual rates depend on the provider.
  { id: "openai/gpt-6-luna", label: "GPT-6 Luna", pricePerMillionUsd: { input: 0.10, output: 0.50 }, speed: { tokensPerSecond: 75 } },
  { id: "anthropic/claude-haiku-5.5", label: "Claude Haiku 5.5", pricePerMillionUsd: { input: 0.10, output: 0.50 }, speed: { tokensPerSecond: 110 } },
  { id: "meta/muse-spark-1.3-contributor", label: "Muse Spark 1.3 Contributor", pricePerMillionUsd: { input: 0.10, output: 0.20 }, speed: { tokensPerSecond: 135 } },
  { id: "openai/gpt-5.4-nano", label: "GPT-5.4 Nano", pricePerMillionUsd: { input: 0.20, output: 1.25 }, speed: { tokensPerSecond: 125 } },
  { id: "openai/gpt-5-nano", label: "GPT-5 Nano", pricePerMillionUsd: { input: 0.05, output: 0.40 }, speed: { tokensPerSecond: 135 } },
  // Nitro routes by throughput. Use the base model's catalog rate as the estimate.
  { id: "openai/gpt-oss-120b:nitro", label: "GPT-OSS 120B Nitro", pricePerMillionUsd: { input: 0.15, output: 0.60 }, speed: { tokensPerSecond: 95 } },
  { id: "upstage/solar-mini4", label: "Solar Mini 4", pricePerMillionUsd: { input: 0.05, output: 0.20 }, speed: { tokensPerSecond: 105 } },
  { id: "google/gemini-3.5-flash-lite", label: "Gemini 3.5 Flash Lite", pricePerMillionUsd: { input: 0.30, output: 2.50 }, speed: { tokensPerSecond: 145 } },
  { id: "deepseek/deepseek-v3.2", label: "DeepSeek V3.2", pricePerMillionUsd: { input: 0.26, output: 0.38 }, speed: { tokensPerSecond: 65 } },
  { id: "qwen/qwen3-30b-a3b", label: "Qwen3 30B A3B", pricePerMillionUsd: { input: 0.12, output: 0.50 }, speed: { tokensPerSecond: 85 } },
  { id: "qwen/qwen3.7-flash", label: "Qwen3.7 Flash", pricePerMillionUsd: { input: 0.03, output: 0.13 }, speed: { tokensPerSecond: 130 } },
  { id: "deepseek/deepseek-v4-flash-0731", label: "DeepSeek V4 Flash (0731)", pricePerMillionUsd: { input: 0.06, output: 0.18 }, speed: { tokensPerSecond: 140 } },
  { id: "xiaomi/mimo-v2.6-flash", label: "Xiaomi MiMo V2.6 Flash", pricePerMillionUsd: { input: 0.14, output: 0.28 }, speed: { tokensPerSecond: 130 } },
  { id: "openrouter/free", label: "OpenRouter Free", pricePerMillionUsd: { input: 0, output: 0 }, speed: { tokensPerSecond: 45 } },
] as const;

/** Models available without signing in (web guest mode). */
export const GUEST_ALLOWED_MODEL_IDS = [
  "openai/gpt-6-luna",
  "openai/gpt-5.4-nano",
  "openai/gpt-oss-120b:nitro",
  "upstage/solar-mini4",
  "openrouter/free",
] as const;

export const DEFAULT_GUEST_COACH_MODELS = DEFAULT_COACH_MODELS.filter((model) =>
  (GUEST_ALLOWED_MODEL_IDS as readonly string[]).includes(model.id),
);

export function isGuestAllowedModel(modelId: string): boolean {
  return (GUEST_ALLOWED_MODEL_IDS as readonly string[]).includes(modelId);
}

/** Shape of an OpenRouter model ID, e.g. `openai/gpt-oss-120b:nitro`. */
export function isCustomModelId(value: unknown): value is string {
  return typeof value === "string" && value.length <= 128 && /^[\w.-]+\/[\w.:@+-]+$/.test(value);
}

async function userCanUseCustomModels(ctx: { db: any }, userId: Id<"users"> | null): Promise<boolean> {
  return isOwnerUser(ctx, userId);
}

/** Whether the signed-in account may use custom model IDs (UI hint only). */
export const customModelAccess = query({
  args: {},
  returns: v.boolean(),
  handler: async (ctx) => userCanUseCustomModels(ctx, await getAuthUserId(ctx)),
});

/** Server-side gate used by Coach before calling a model outside the catalog. */
export const customModelAccessForUser = internalQuery({
  args: { userId: v.id("users") },
  returns: v.boolean(),
  handler: async (ctx, args) => userCanUseCustomModels(ctx, args.userId),
});

function normalizeModelId(id: string): string {
  return id.trim();
}

function normalizeLabel(label: string): string {
  return label.trim();
}

function toPublicModel(row: { modelId: string; label: string }): { id: string; label: string } {
  return { id: row.modelId, label: row.label };
}

/**
 * Enabled coach models for the web and iOS pickers.
 * If the table has never been seeded, returns the bundled defaults.
 */
async function loadEnabledModels(ctx: { db: any }): Promise<CoachModel[]> {
  const enabled = await ctx.db
    .query("coachModels")
    .withIndex("by_enabled_order", (q: any) => q.eq("isEnabled", true))
    .collect();
  if (enabled.length > 0) {
    const configured: Array<{ id: string; label: string }> = enabled
      .filter((row: { modelId: string }) =>
        row.modelId !== "openai/gpt-5.5" &&
        row.modelId !== "anthropic/claude-sonnet-4.6" &&
        row.modelId !== "google/gemini-3.8-flash",
      )
      .map((row: { modelId: string; label: string }) =>
        row.modelId === "openai/gpt-5.6-luna"
          ? { id: "openai/gpt-6-luna", label: "GPT-6 Luna" }
          : toPublicModel(row),
      );
    // Keep the shipped model choices available even when a deployment has an
    // older seeded catalog. Preserve custom enabled rows after the defaults.
    return [
      ...DEFAULT_COACH_MODELS,
      ...configured.filter((model) => !DEFAULT_COACH_MODELS.some((item) => item.id === model.id)),
    ].filter((model, index, models) => models.findIndex((item) => item.id === model.id) === index);
  }
  const anyRow = await ctx.db.query("coachModels").first();
  if (anyRow) return [];
  return [...DEFAULT_COACH_MODELS];
}

export const listAllowed = query({
  args: {},
  returns: v.array(coachModelPublicValidator),
  handler: async (ctx) => loadEnabledModels(ctx),
});

/**
 * Guest-mode catalog for the Vite coach: a small curated set of fast models.
 * Restricts the shared catalog to the models guests are allowed to use.
 */
export const listAllowedForGuest = query({
  args: {},
  returns: v.array(coachModelPublicValidator),
  handler: async (ctx) => {
    const enabled = await loadEnabledModels(ctx);
    const guest = enabled.filter((model) => isGuestAllowedModel(model.id));
    if (guest.length > 0) return guest;
    return DEFAULT_GUEST_COACH_MODELS;
  },
});

export const seedDefaults = internalMutation({
  args: {},
  returns: v.object({
    seeded: v.number(),
    alreadyPresent: v.boolean(),
  }),
  handler: async (ctx) => {
    const existingRows = await ctx.db.query("coachModels").collect();
    const existingIds = new Set(existingRows.map((row: { modelId: string }) => row.modelId));
    const now = Date.now();
    let seeded = 0;
    for (const [index, model] of DEFAULT_COACH_MODELS.entries()) {
      if (existingIds.has(model.id)) continue;
      await ctx.db.insert("coachModels", {
        modelId: model.id,
        label: model.label,
        order: existingRows.length + index,
        isEnabled: true,
        createdAt: now,
        updatedAt: now,
      });
      seeded += 1;
    }
    return { seeded, alreadyPresent: existingRows.length > 0 };
  },
});

/**
 * Replace the allowed coach catalog. Run from the Convex dashboard or:
 * `npx convex run coachModels:replaceAllowed '{"models":[{"id":"openai/gpt-6-luna","label":"GPT-6 Luna"}]}'`
 */
export const replaceAllowed = internalMutation({
  args: {
    models: v.array(
      v.object({
        id: v.string(),
        label: v.string(),
        isEnabled: v.optional(v.boolean()),
      }),
    ),
  },
  returns: v.object({
    count: v.number(),
  }),
  handler: async (ctx, args) => {
    if (args.models.length === 0) {
      throw new Error("Provide at least one coach model.");
    }
    const seen = new Set<string>();
    const normalized = args.models.map((model, index) => {
      const id = normalizeModelId(model.id);
      const label = normalizeLabel(model.label);
      if (!id) throw new Error(`Model id is required at index ${index}.`);
      if (!label) throw new Error(`Model label is required at index ${index}.`);
      if (seen.has(id)) throw new Error(`Duplicate model id: ${id}`);
      seen.add(id);
      return { id, label, isEnabled: model.isEnabled ?? true };
    });

    const existing = await ctx.db.query("coachModels").collect();
    for (const row of existing) {
      await ctx.db.delete(row._id);
    }
    const now = Date.now();
    for (const [index, model] of normalized.entries()) {
      await ctx.db.insert("coachModels", {
        modelId: model.id,
        label: model.label,
        order: index,
        isEnabled: model.isEnabled,
        createdAt: now,
        updatedAt: now,
      });
    }
    return { count: normalized.length };
  },
});

export const upsert = internalMutation({
  args: {
    id: v.string(),
    label: v.string(),
    order: v.optional(v.number()),
    isEnabled: v.optional(v.boolean()),
  },
  returns: v.id("coachModels"),
  handler: async (ctx, args) => {
    const modelId = normalizeModelId(args.id);
    const label = normalizeLabel(args.label);
    if (!modelId) throw new Error("Model id is required.");
    if (!label) throw new Error("Model label is required.");
    const now = Date.now();
    const existing = await ctx.db
      .query("coachModels")
      .withIndex("by_model_id", (q) => q.eq("modelId", modelId))
      .unique();
    if (existing) {
      await ctx.db.patch(existing._id, {
        label,
        order: args.order ?? existing.order,
        isEnabled: args.isEnabled ?? existing.isEnabled,
        updatedAt: now,
      });
      return existing._id;
    }
    const last = await ctx.db
      .query("coachModels")
      .withIndex("by_order")
      .order("desc")
      .first();
    return await ctx.db.insert("coachModels", {
      modelId,
      label,
      order: args.order ?? (last ? last.order + 1 : 0),
      isEnabled: args.isEnabled ?? true,
      createdAt: now,
      updatedAt: now,
    });
  },
});

export const remove = internalMutation({
  args: {
    id: v.string(),
  },
  returns: v.null(),
  handler: async (ctx, args) => {
    const existing = await ctx.db
      .query("coachModels")
      .withIndex("by_model_id", (q) => q.eq("modelId", normalizeModelId(args.id)))
      .unique();
    if (existing) {
      await ctx.db.delete(existing._id);
    }
    return null;
  },
});
