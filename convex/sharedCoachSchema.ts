import { defineTable } from "convex/server";
import { v } from "convex/values";

export const sharedToolValidator = v.object({
  id: v.string(), name: v.string(), status: v.union(v.literal("running"), v.literal("done"), v.literal("error")),
  input: v.optional(v.string()), output: v.optional(v.string()), error: v.optional(v.string()), ms: v.optional(v.number()),
  startedAt: v.optional(v.number()), endedAt: v.optional(v.number()),
});
export const sharedMessageValidator = v.object({
  id: v.string(), role: v.union(v.literal("user"), v.literal("assistant")), content: v.string(),
  startedAt: v.optional(v.number()), tools: v.optional(v.array(sharedToolValidator)), followUps: v.optional(v.array(v.string())),
  timing: v.optional(v.object({ model: v.string(), spans: v.array(v.object({ kind: v.union(v.literal("connect"), v.literal("model"), v.literal("tool"), v.literal("followups")), label: v.string(), startMs: v.number(), ms: v.number(), firstMs: v.optional(v.number()), calledTools: v.optional(v.boolean()), failed: v.optional(v.boolean()) })), totalMs: v.optional(v.number()) })),
});
export const sharedRunStatus = v.union(v.literal("running"), v.literal("completed"), v.literal("failed"), v.literal("cancelled"), v.literal("interrupted"));
export const sharedCoachTables = {
  coachConversations: defineTable({
    userId: v.id("users"), clientId: v.string(), agentThreadId: v.string(), title: v.string(),
    updatedAt: v.number(), deleted: v.boolean(), model: v.string(), activeRunId: v.optional(v.id("coachRuns")),
  }).index("by_user_client", ["userId", "clientId"])
    .index("by_user_deleted_updated", ["userId", "deleted", "updatedAt"]),
  coachRuns: defineTable({
    userId: v.id("users"), conversationId: v.id("coachConversations"), requestId: v.string(), fingerprint: v.string(),
    status: sharedRunStatus, model: v.string(), createdAt: v.number(), updatedAt: v.number(),
    promptMessageId: v.string(), assistantMessageId: v.optional(v.string()), snapshot: v.optional(sharedMessageValidator),
    error: v.optional(v.string()), workerClaimed: v.optional(v.boolean()), context: v.optional(v.string()), timeZone: v.optional(v.string()),
  }).index("by_user_request", ["userId", "requestId"]).index("by_conversation", ["conversationId"]),
};
