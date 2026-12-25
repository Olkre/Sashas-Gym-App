import type { HttpRouter } from "convex/server";
import { httpAction } from "./_generated/server";
import { internal } from "./_generated/api";
import type { ActionCtx } from "./_generated/server";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, Accept",
};

type DashboardHttp = HttpRouter;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      ...corsHeaders,
    },
  });
}

async function sha256Equal(left: string, right: string): Promise<boolean> {
  const encode = new TextEncoder();
  const [leftDigest, rightDigest] = await Promise.all([
    crypto.subtle.digest("SHA-256", encode.encode(left)),
    crypto.subtle.digest("SHA-256", encode.encode(right)),
  ]);
  const leftBytes = new Uint8Array(leftDigest);
  const rightBytes = new Uint8Array(rightDigest);
  let diff = 0;
  for (let index = 0; index < leftBytes.length; index += 1) {
    diff |= (leftBytes[index] ?? 0) ^ (rightBytes[index] ?? 0);
  }
  return diff === 0;
}

/** Shared-secret check for the gym read. Fail closed when the env var is unset. */
export async function dashboardReadAuthorized(request: Request): Promise<boolean> {
  const expected = process.env.DASHBOARD_READ_TOKEN;
  if (!expected) return false;
  const header = request.headers.get("authorization");
  if (!header) return false;
  const match = /^Bearer\s+(\S+)\s*$/i.exec(header);
  const provided = match?.[1];
  if (!provided) return false;
  return await sha256Equal(provided, expected);
}

/**
 * GET /dashboard/gym. Requires Authorization: Bearer $DASHBOARD_READ_TOKEN.
 */
export async function handleDashboardRequest(
  ctx: Pick<ActionCtx, "runQuery">,
  request: Request,
): Promise<Response> {
  const url = new URL(request.url);
  const path = url.pathname.replace(/\/$/, "") || "/";
  const method = request.method.toUpperCase();
  if (method !== "GET" || path !== "/dashboard/gym") return json({ error: "Not found" }, 404);
  if (!(await dashboardReadAuthorized(request))) return json({ error: "Unauthorized" }, 401);

  const rawNow = url.searchParams.get("now");
  const now = rawNow === null ? Date.now() : Number(rawNow.trim());
  if (rawNow !== null && rawNow.trim() === "") {
    return json({ error: "now must be a finite timestamp in milliseconds" }, 400);
  }
  if (!Number.isFinite(now)) return json({ error: "now must be a finite timestamp in milliseconds" }, 400);

  const snapshot = await ctx.runQuery(internal.dashboard.gym, { now });
  return json(snapshot);
}

function optionsResponse(): Response {
  return new Response(null, {
    status: 204,
    headers: {
      ...corsHeaders,
      "Access-Control-Max-Age": "86400",
    },
  });
}

export function registerDashboardRoutes(http: DashboardHttp): void {
  http.route({
    path: "/dashboard/gym",
    method: "GET",
    handler: httpAction(async (ctx, request) => handleDashboardRequest(ctx, request)),
  });
  http.route({
    path: "/dashboard/gym",
    method: "OPTIONS",
    handler: httpAction(async () => optionsResponse()),
  });
}
