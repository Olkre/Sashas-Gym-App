import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";

import type { Doc, Id } from "./_generated/dataModel";
import { mutation, query } from "./_generated/server";
import { isOwnerUser, requireOwnerUserId } from "./ownerAccess";

/** A client that reports the same build again within this window doesn't write. */
export const APP_VERSION_REFRESH_MS = 24 * 60 * 60 * 1000;
const MAX_FIELD_LENGTH = 64;
/** Caps on what one overview reads, so it stays inside a query's read limits. */
const MAX_TRACKED_ROWS = 5000;
const MAX_USERS_SCANNED = 5000;

export const platformValidator = v.union(v.literal("ios"), v.literal("android"), v.literal("web"));
export const appValidator = v.union(
  v.literal("fastgym"),
  v.literal("ios-legacy"),
  v.literal("android"),
  v.literal("web"),
);

const PLATFORM_OF_APP = {
  fastgym: "ios",
  "ios-legacy": "ios",
  android: "android",
  web: "web",
} as const;

function cleanField(value: string): string {
  return value.replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, MAX_FIELD_LENGTH);
}

/**
 * Called by each client when it starts or signs in, and again on foreground.
 * Writes only when the build changed or the last write is a day old, so a
 * client may call it as often as it likes. Signed-out calls fail so a client
 * that raced its own sign-in retries instead of treating the report as sent.
 */
export const report = mutation({
  args: {
    platform: platformValidator,
    app: appValidator,
    appVersion: v.string(),
    buildNumber: v.optional(v.string()),
    osVersion: v.optional(v.string()),
  },
  returns: v.object({ written: v.boolean() }),
  handler: async (ctx, args) => {
    const userId = await getAuthUserId(ctx);
    if (!userId || !(await ctx.db.get(userId))) throw new Error("Unauthorized");
    if (PLATFORM_OF_APP[args.app] !== args.platform) throw new Error("Invalid app for platform");

    const appVersion = cleanField(args.appVersion);
    if (!appVersion) return { written: false };
    const buildNumber = cleanField(args.buildNumber ?? "");
    const osVersion = cleanField(args.osVersion ?? "");
    const now = Date.now();

    const existing = await ctx.db
      .query("userAppVersions")
      .withIndex("by_user_app", (q) => q.eq("userId", userId).eq("app", args.app))
      .first();
    if (!existing) {
      await ctx.db.insert("userAppVersions", {
        userId,
        platform: args.platform,
        app: args.app,
        appVersion,
        buildNumber,
        osVersion,
        firstSeenAt: now,
        lastSeenAt: now,
      });
      return { written: true };
    }
    const unchanged =
      existing.platform === args.platform &&
      existing.appVersion === appVersion &&
      existing.buildNumber === buildNumber &&
      existing.osVersion === osVersion;
    if (unchanged && now - existing.lastSeenAt < APP_VERSION_REFRESH_MS) return { written: false };
    await ctx.db.patch(existing._id, { platform: args.platform, appVersion, buildNumber, osVersion, lastSeenAt: now });
    return { written: true };
  },
});

const overviewRowValidator = v.object({
  userId: v.id("users"),
  name: v.union(v.string(), v.null()),
  email: v.union(v.string(), v.null()),
  /** Null for users whose app predates version tracking. */
  platform: v.union(platformValidator, v.null()),
  app: v.union(appValidator, v.null()),
  appVersion: v.union(v.string(), v.null()),
  buildNumber: v.union(v.string(), v.null()),
  osVersion: v.union(v.string(), v.null()),
  lastSeenAt: v.union(v.number(), v.null()),
  /** When the account was created. */
  joinedAt: v.number(),
});

export const overviewValidator = v.object({
  generatedAt: v.number(),
  totalUsers: v.number(),
  trackedUsers: v.number(),
  /** Users with no version report yet: signed in only on an older app, or not since tracking shipped. */
  unknownUsers: v.number(),
  /** True when the user or report scan hit its cap, so counts are a lower bound. */
  truncated: v.boolean(),
  summary: v.array(v.object({
    platform: platformValidator,
    app: appValidator,
    appVersion: v.string(),
    users: v.number(),
    lastSeenAt: v.number(),
  })),
  platforms: v.array(v.object({ platform: platformValidator, users: v.number() })),
  rows: v.array(overviewRowValidator),
});

type Overview = typeof overviewValidator.type;

/** Reads every user and their reported builds. Callers must have verified owner access. */
export async function loadAppVersionOverview(ctx: { db: any }): Promise<Overview> {
  const [reports, users]: [Doc<"userAppVersions">[], Doc<"users">[]] = await Promise.all([
    ctx.db.query("userAppVersions").withIndex("by_last_seen_at").order("desc").take(MAX_TRACKED_ROWS + 1),
    ctx.db.query("users").order("desc").take(MAX_USERS_SCANNED + 1),
  ]);
  const truncated = reports.length > MAX_TRACKED_ROWS || users.length > MAX_USERS_SCANNED;
  const trackedReports = reports.slice(0, MAX_TRACKED_ROWS);
  const knownUsers = users.slice(0, MAX_USERS_SCANNED);

  const userById = new Map<Id<"users">, Doc<"users">>(knownUsers.map((user) => [user._id, user]));
  for (const report of trackedReports) {
    if (userById.has(report.userId)) continue;
    const user: Doc<"users"> | null = await ctx.db.get(report.userId);
    if (user) userById.set(user._id, user);
  }

  const rows: Overview["rows"] = [];
  const trackedUserIds = new Set<Id<"users">>();
  for (const report of trackedReports) {
    const user = userById.get(report.userId);
    if (!user) continue;
    trackedUserIds.add(user._id);
    rows.push({
      userId: user._id,
      name: user.name?.trim() || null,
      email: user.email?.trim() || null,
      platform: report.platform,
      app: report.app,
      appVersion: report.appVersion,
      buildNumber: report.buildNumber,
      osVersion: report.osVersion,
      lastSeenAt: report.lastSeenAt,
      joinedAt: user._creationTime,
    });
  }
  for (const user of knownUsers) {
    if (trackedUserIds.has(user._id)) continue;
    rows.push({
      userId: user._id,
      name: user.name?.trim() || null,
      email: user.email?.trim() || null,
      platform: null,
      app: null,
      appVersion: null,
      buildNumber: null,
      osVersion: null,
      lastSeenAt: null,
      joinedAt: user._creationTime,
    });
  }

  const summaryByKey = new Map<string, Overview["summary"][number]>();
  const usersByPlatform = new Map<Overview["platforms"][number]["platform"], Set<Id<"users">>>();
  for (const report of trackedReports) {
    if (!userById.has(report.userId)) continue;
    const key = `${report.platform}\u0000${report.app}\u0000${report.appVersion}`;
    const entry = summaryByKey.get(key) ?? {
      platform: report.platform, app: report.app, appVersion: report.appVersion, users: 0, lastSeenAt: 0,
    };
    entry.users += 1;
    entry.lastSeenAt = Math.max(entry.lastSeenAt, report.lastSeenAt);
    summaryByKey.set(key, entry);
    const platformUsers = usersByPlatform.get(report.platform) ?? new Set();
    platformUsers.add(report.userId);
    usersByPlatform.set(report.platform, platformUsers);
  }

  return {
    generatedAt: Date.now(),
    totalUsers: userById.size,
    trackedUsers: trackedUserIds.size,
    unknownUsers: userById.size - trackedUserIds.size,
    truncated,
    summary: [...summaryByKey.values()].sort((a, b) =>
      a.platform.localeCompare(b.platform) || a.app.localeCompare(b.app) || b.appVersion.localeCompare(a.appVersion, undefined, { numeric: true })),
    platforms: [...usersByPlatform.entries()].map(([platform, set]) => ({ platform, users: set.size }))
      .sort((a, b) => b.users - a.users),
    rows,
  };
}

/** Whether the signed-in account may open the app-version overview (UI hint; the query enforces it). */
export const canViewOverview = query({
  args: {},
  returns: v.boolean(),
  handler: async (ctx) => isOwnerUser(ctx, await getAuthUserId(ctx)),
});

/** Owner-only: every user's platform, app version, build, and last-seen time, plus counts per version. */
export const adminOverview = query({
  args: {},
  returns: overviewValidator,
  handler: async (ctx) => {
    await requireOwnerUserId(ctx);
    return await loadAppVersionOverview(ctx);
  },
});
