import { v } from "convex/values";
import { getAuthUserId } from "@convex-dev/auth/server";
import { internalMutation, query, type MutationCtx } from "./_generated/server";
import type { Id } from "./_generated/dataModel";
import { tools } from "./mcpCatalog";

const DAY_MS = 24 * 60 * 60 * 1000;
const RETENTION_DAYS = 90;
const MAX_CALLS_PER_REQUEST = 50;
const toolTitles = new Map(tools.map((tool) => [tool.name, tool.title ?? tool.name]));

/** Usage is grouped by UTC day: a whole number of days since the epoch. */
const utcDay = (now: number) => Math.floor(now / DAY_MS);

/** Names of the catalog tools a JSON-RPC body calls; handshakes, listings and unknown tools don't count. */
export function calledTools(body: string): string[] {
  let parsed: unknown;
  try { parsed = JSON.parse(body); } catch { return []; }
  return (Array.isArray(parsed) ? parsed : [parsed]).flatMap((message) => {
    const name = message?.method === "tools/call" ? message.params?.name : undefined;
    return typeof name === "string" && toolTitles.has(name) ? [name] : [];
  }).slice(0, MAX_CALLS_PER_REQUEST);
}

/** Adds tool calls to the token owner's counters. Stores no arguments or results. */
export const record = internalMutation({
  args: { tokenHash: v.string(), tools: v.array(v.string()) },
  returns: v.null(),
  handler: async (ctx, args) => {
    const token = await ctx.db.query("mcpAccessTokens")
      .withIndex("by_token_hash", (q) => q.eq("tokenHash", args.tokenHash)).unique();
    if (!token || args.tools.length === 0 || !(await ctx.db.get(token.userId))) return null;
    const { userId, label: client } = token;
    const now = Date.now();
    const day = utcDay(now);

    const counts = new Map<string, number>();
    for (const tool of args.tools) counts.set(tool, (counts.get(tool) ?? 0) + 1);
    for (const [tool, count] of counts) {
      const row = await ctx.db.query("mcpUsageDays")
        .withIndex("by_user_day", (q) => q.eq("userId", userId).eq("day", day).eq("tool", tool).eq("client", client)).unique();
      if (row) await ctx.db.patch(row._id, { count: row.count + count, lastUsedAt: now });
      else await ctx.db.insert("mcpUsageDays", { userId, day, tool, client, count, lastUsedAt: now });
    }

    const total = await ctx.db.query("mcpUsageTotals").withIndex("by_user", (q) => q.eq("userId", userId)).unique();
    if (total) await ctx.db.patch(total._id, { count: total.count + args.tools.length, lastUsedAt: now });
    else await ctx.db.insert("mcpUsageTotals", { userId, count: args.tools.length, since: now, lastUsedAt: now });
    return null;
  },
});

/** The signed-in user's own MCP usage. Null until their first recorded request. */
export const mine = query({
  args: {},
  returns: v.union(v.null(), v.object({
    total: v.number(),
    since: v.number(),
    lastUsedAt: v.number(),
    last7Days: v.number(),
    last30Days: v.number(),
    /** Last 30 days, most used first. */
    clients: v.array(v.object({ name: v.string(), count: v.number(), lastUsedAt: v.number() })),
    tools: v.array(v.object({ name: v.string(), title: v.string(), count: v.number(), lastUsedAt: v.number() })),
  })),
  handler: async (ctx) => {
    const userId = await getAuthUserId(ctx);
    if (!userId) return null;
    const total = await ctx.db.query("mcpUsageTotals").withIndex("by_user", (q) => q.eq("userId", userId)).unique();
    if (!total) return null;
    const today = utcDay(Date.now());
    const rows = await ctx.db.query("mcpUsageDays")
      .withIndex("by_user_day", (q) => q.eq("userId", userId).gt("day", today - 30)).collect();

    const grouped = (key: "client" | "tool") => {
      const groups = new Map<string, { name: string; count: number; lastUsedAt: number }>();
      for (const row of rows) {
        const group = groups.get(row[key]) ?? { name: row[key], count: 0, lastUsedAt: 0 };
        group.count += row.count;
        group.lastUsedAt = Math.max(group.lastUsedAt, row.lastUsedAt);
        groups.set(row[key], group);
      }
      return [...groups.values()].sort((a, b) => b.count - a.count || a.name.localeCompare(b.name));
    };
    const sum = (days: number) => rows.reduce((n, row) => row.day > today - days ? n + row.count : n, 0);
    return {
      total: total.count, since: total.since, lastUsedAt: total.lastUsedAt,
      last7Days: sum(7), last30Days: sum(30),
      clients: grouped("client"),
      tools: grouped("tool").map((tool) => ({ ...tool, title: toolTitles.get(tool.name) ?? tool.name })),
    };
  },
});

/** Drops daily rows nothing reads any more; the all-time total stays. */
export async function pruneMcpUsageDays(ctx: MutationCtx) {
  const old = await ctx.db.query("mcpUsageDays")
    .withIndex("by_day", (q) => q.lt("day", utcDay(Date.now()) - RETENTION_DAYS)).take(1000);
  for (const row of old) await ctx.db.delete(row._id);
}

export async function deleteMcpUsage(ctx: MutationCtx, userId: Id<"users">) {
  for (const row of await ctx.db.query("mcpUsageDays").withIndex("by_user_day", (q) => q.eq("userId", userId)).collect()) {
    await ctx.db.delete(row._id);
  }
  for (const row of await ctx.db.query("mcpUsageTotals").withIndex("by_user", (q) => q.eq("userId", userId)).collect()) {
    await ctx.db.delete(row._id);
  }
}
