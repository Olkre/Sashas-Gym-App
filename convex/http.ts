import { httpRouter } from "convex/server";
import { type McpAuthorizerHandler } from "convex-mcp-gateway";
import { auth } from "./auth";
import { httpAction } from "./_generated/server";
import { gateway, resourceTemplates, resources, tools } from "./mcp";
import { internal } from "./_generated/api";
import { api } from "./_generated/api";
import { calledTools } from "./mcpUsage";
import { mcpConnectHtml } from "./mcpConnectPage";
import { FAVICON_CONTENT_TYPE, FAVICON_PNG_BASE64 } from "./favicon";
import { coachStreamHttpAction } from "./coachHttp";
import { registerDashboardRoutes } from "./dashboardHttp";

const http = httpRouter();

http.route({
  path: "/exercise-icon",
  method: "GET",
  handler: httpAction(async (ctx, request) => {
    const url = await ctx.runQuery(internal.exerciseIcons.publishedImage, {
      id: new URL(request.url).searchParams.get("id") ?? "",
    });
    return url
      ? new Response(null, { status: 302, headers: { Location: url, "Access-Control-Allow-Origin": "*", "Cache-Control": "public, max-age=3600" } })
      : new Response("Not found", { status: 404 });
  }),
});

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS, DELETE",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, Accept, mcp-session-id",
};

const optionsHandler = httpAction(async () => new Response(null, {
  status: 204,
  headers: {
    ...corsHeaders,
    "Access-Control-Max-Age": "86400",
  },
}));

http.route({
  path: "/dashboard/sgym",
  method: "GET",
  handler: httpAction(async (ctx, request) => {
    const dashboardToken = process.env.SGYM_DASHBOARD_TOKEN;
    const dashboardUserId = process.env.SGYM_DASHBOARD_USER_ID;
    if (!dashboardToken || !dashboardUserId) {
      return new Response(JSON.stringify({ error: "SGym dashboard access is not configured" }), {
        status: 503,
        headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
      });
    }
    if (request.headers.get("authorization") !== `Bearer ${dashboardToken}`) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
      });
    }

    const caller = { subject: `${dashboardUserId}|dashboard` };
    const [training, focus] = await Promise.all([
      ctx.runQuery(api.mcp.trainingLoad, { caller, days: 7 }),
      ctx.runQuery(api.mcp.weeklyFocus, { caller, days: 7 }),
    ]);
    if (!training) {
      return new Response(JSON.stringify({ error: "SGym dashboard user was not found" }), {
        status: 404,
        headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
      });
    }

    return new Response(JSON.stringify({
      training: {
        sessions: training.sessions,
        totalSets: training.totalSets,
        totalDurationMinutes: training.totalDurationMinutes,
      },
      focus: focus ?? [],
      syncedAt: new Date().toISOString(),
      source: "SGym Convex",
    }), {
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  }),
});

async function parseParams(request: Request): Promise<Record<string, string>> {
  const params: Record<string, string> = {};

  try {
    const url = new URL(request.url);
    url.searchParams.forEach((v, k) => {
      params[k] = v;
    });
  } catch {
    // Ignore URL parse error
  }

  const contentType = (request.headers.get("content-type") ?? "").toLowerCase();
  if (contentType.includes("application/json")) {
    try {
      const json = await request.json();
      if (json && typeof json === "object") {
        for (const [k, v] of Object.entries(json)) {
          if (typeof v === "string" || typeof v === "number" || typeof v === "boolean") {
            params[k] = String(v);
          }
        }
      }
    } catch {
      // Ignore JSON parse error
    }
  } else if (
    contentType.includes("application/x-www-form-urlencoded") ||
    contentType.includes("multipart/form-data")
  ) {
    try {
      const form = await request.formData();
      form.forEach((v, k) => {
        if (typeof v === "string") {
          params[k] = v;
        }
      });
    } catch {
      try {
        const text = await request.text();
        const search = new URLSearchParams(text);
        search.forEach((v, k) => {
          params[k] = v;
        });
      } catch {
        // Ignore
      }
    }
  } else {
    try {
      const text = await request.text();
      if (text.trim().startsWith("{")) {
        const json = JSON.parse(text);
        for (const [k, v] of Object.entries(json)) {
          if (typeof v === "string" || typeof v === "number" || typeof v === "boolean") {
            params[k] = String(v);
          }
        }
      } else {
        const search = new URLSearchParams(text);
        search.forEach((v, k) => {
          params[k] = v;
        });
      }
    } catch {
      // Ignore
    }
  }

  return params;
}

http.route({
  path: "/coach/stream",
  method: "POST",
  handler: coachStreamHttpAction({ authenticatedOnly: false, corsHeaders }),
});
http.route({ path: "/coach/stream", method: "OPTIONS", handler: optionsHandler });
http.route({
  path: "/coach/shared/stream",
  method: "POST",
  handler: coachStreamHttpAction({ authenticatedOnly: true, persistConversations: true, corsHeaders }),
});
http.route({ path: "/coach/shared/stream", method: "OPTIONS", handler: optionsHandler });

function siteUrl(): string {
  const value = process.env.CONVEX_SITE_URL;
  if (!value) throw new Error("Set CONVEX_SITE_URL for this Convex deployment.");
  return value.replace(/\/$/, "");
}

http.route({
  path: "/.well-known/oauth-authorization-server",
  method: "GET",
  handler: httpAction(async () => new Response(JSON.stringify({
    issuer: siteUrl(),
    authorization_endpoint: `${siteUrl()}/oauth/authorize`,
    token_endpoint: `${siteUrl()}/oauth/token`,
    registration_endpoint: `${siteUrl()}/oauth/register`,
    revocation_endpoint: `${siteUrl()}/oauth/revoke`,
    jwks_uri: `${siteUrl()}/.well-known/jwks.json`,
    response_types_supported: ["code"],
    grant_types_supported: ["authorization_code", "refresh_token"],
    code_challenge_methods_supported: ["S256", "plain"],
    token_endpoint_auth_methods_supported: ["none", "client_secret_post", "client_secret_basic"],
    scopes_supported: ["mcp", "offline_access", "openid"],
  }), {
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "public, max-age=300",
      ...corsHeaders,
    },
  })),
});

http.route({
  path: "/.well-known/oauth-authorization-server",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/oauth/register",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    let body: any = {};
    const contentType = (request.headers.get("content-type") ?? "").toLowerCase();
    if (contentType.includes("application/json")) {
      try {
        body = await request.json();
      } catch {
        // Fallback
      }
    } else {
      body = await parseParams(request);
    }

    const rawRedirectUris = body.redirect_uris ?? (body.redirect_uri ? [body.redirect_uri] : []);
    const redirectUris: string[] = Array.isArray(rawRedirectUris)
      ? rawRedirectUris.map(String)
      : [String(rawRedirectUris)];

    const tokenEndpointAuthMethod = body.token_endpoint_auth_method ?? "client_secret_post";
    if (
      tokenEndpointAuthMethod !== "none" &&
      tokenEndpointAuthMethod !== "client_secret_post" &&
      tokenEndpointAuthMethod !== "client_secret_basic"
    ) {
      return new Response(
        JSON.stringify({
          error: "invalid_client_metadata",
          error_description: "Unsupported token endpoint authentication method",
        }),
        {
          status: 400,
          headers: {
            "Content-Type": "application/json",
            "Cache-Control": "no-store",
            ...corsHeaders,
          },
        },
      );
    }

    try {
      const result = await ctx.runMutation(api.mcp.registerOAuthClient, {
        clientName: body.client_name,
        redirectUris,
        tokenEndpointAuthMethod,
      });

      return new Response(
        JSON.stringify({
          client_id: result.clientId,
          ...(result.clientSecret ? { client_secret: result.clientSecret } : {}),
          clientId: result.clientId,
          ...(result.clientSecret ? { clientSecret: result.clientSecret } : {}),
          client_name: body.client_name ?? "MCP client",
          redirect_uris: redirectUris,
          grant_types: body.grant_types ?? ["authorization_code", "refresh_token"],
          response_types: body.response_types ?? ["code"],
          token_endpoint_auth_method: tokenEndpointAuthMethod,
        }),
        {
          status: 201,
          headers: {
            "Content-Type": "application/json",
            "Cache-Control": "no-store",
            ...corsHeaders,
          },
        },
      );
    } catch (error) {
      return new Response(
        JSON.stringify({
          error: "invalid_client_metadata",
          error_description: error instanceof Error ? error.message : "Failed to register OAuth client",
        }),
        {
          status: 400,
          headers: {
            "Content-Type": "application/json",
            "Cache-Control": "no-store",
            ...corsHeaders,
          },
        },
      );
    }
  }),
});

http.route({
  path: "/oauth/register",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/oauth/authorize",
  method: "GET",
  handler: httpAction(async (ctx, request) => {
    const source = new URL(request.url);
    const clientId = source.searchParams.get("client_id") ?? "";
    const redirectUri = source.searchParams.get("redirect_uri") ?? "";
    const responseType = source.searchParams.get("response_type");
    const state = source.searchParams.get("state");
    const codeChallenge = source.searchParams.get("code_challenge");
    const codeChallengeMethod = source.searchParams.get("code_challenge_method");

    const method = (codeChallengeMethod ?? (codeChallenge ? "S256" : "")).toUpperCase();
    const pkceValid = !codeChallenge || method === "S256" || method === "PLAIN";
    const clientValid = await ctx.runQuery(internal.mcp.validateOAuthAuthorization, { clientId, redirectUri });

    if (responseType !== "code" || !pkceValid || !clientValid) {
      return new Response(
        JSON.stringify({
          error: "invalid_request",
          error_description: "A valid client_id, registered redirect_uri, and response_type=code are required",
        }),
        {
          status: 400,
          headers: {
            "Content-Type": "application/json",
            ...corsHeaders,
          },
        },
      );
    }

    const target = new URL(`${siteUrl()}/mcp/connect`);
    target.searchParams.set("oauth", "1");
    const clientName = await ctx.runQuery(internal.mcp.getOAuthClientDisplayName, { clientId, redirectUri });
    target.searchParams.set("client_name", clientName);
    for (const key of ["client_id", "redirect_uri", "response_type", "state", "code_challenge", "code_challenge_method", "scope", "resource"]) {
      const value = source.searchParams.get(key);
      if (value) target.searchParams.set(key, value);
    }
    return Response.redirect(target.toString(), 302);
  }),
});

http.route({
  path: "/oauth/authorize",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/oauth/authorize/complete",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    const identity = await ctx.auth.getUserIdentity();
    if (!identity) {
      return new Response(JSON.stringify({ error: "login_required" }), {
        status: 401,
        headers: { "Content-Type": "application/json", ...corsHeaders },
      });
    }
    const body = (await request.json()) as {
      client_id: string;
      redirect_uri: string;
      response_type?: string;
      state?: string;
      code_challenge?: string;
      code_challenge_method?: string;
      resource?: string;
    };
    try {
      const result = await ctx.runMutation(internal.mcp.completeOAuthAuthorization, {
        subject: identity.subject,
        clientId: body.client_id,
        redirectUri: body.redirect_uri,
        state: body.state,
        codeChallenge: body.code_challenge,
        codeChallengeMethod: body.code_challenge_method,
        resource: body.resource,
      });
      const redirect = new URL(body.redirect_uri);
      redirect.searchParams.set("code", result.code);
      if (result.state) redirect.searchParams.set("state", result.state);
      return new Response(JSON.stringify({ redirect: redirect.toString() }), {
        headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...corsHeaders },
      });
    } catch (error) {
      return new Response(
        JSON.stringify({
          error: "access_denied",
          error_description: error instanceof Error ? error.message : "Authorization failed",
        }),
        {
          status: 400,
          headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...corsHeaders },
        },
      );
    }
  }),
});

http.route({
  path: "/oauth/authorize/complete",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/oauth/token",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    const params = await parseParams(request);
    const grantType = params.grant_type || "authorization_code";
    let clientId = params.client_id || "";
    let clientSecret = params.client_secret || "";

    const authHeader = request.headers.get("authorization") || request.headers.get("Authorization");
    if (authHeader && /^basic\s+/i.test(authHeader)) {
      try {
        const decoded = atob(authHeader.replace(/^basic\s+/i, ""));
        const separator = decoded.indexOf(":");
        if (separator >= 0) {
          const rawId = decoded.slice(0, separator);
          const rawSecret = decoded.slice(separator + 1);
          try {
            clientId = decodeURIComponent(rawId);
          } catch {
            clientId = rawId;
          }
          try {
            clientSecret = decodeURIComponent(rawSecret);
          } catch {
            clientSecret = rawSecret;
          }
        }
      } catch {
        // Ignore invalid basic auth encoding
      }
    }

    try {
      const result = grantType === "refresh_token"
        ? await ctx.runMutation(internal.mcp.refreshOAuthAccessToken, {
          refreshToken: params.refresh_token || "",
          clientId,
          clientSecret,
        })
        : grantType === "authorization_code"
          ? await ctx.runMutation(internal.mcp.exchangeOAuthCode, {
            code: params.code || "",
            clientId,
            clientSecret,
            redirectUri: params.redirect_uri || "",
            codeVerifier: params.code_verifier || undefined,
            resource: params.resource || undefined,
          })
          : (() => { throw new Error("Unsupported grant type: " + grantType); })();

      return new Response(JSON.stringify(result), {
        headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...corsHeaders },
      });
    } catch (error) {
      return new Response(
        JSON.stringify({
          error: "invalid_grant",
          error_description: error instanceof Error ? error.message : "Invalid token request",
        }),
        {
          status: 400,
          headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...corsHeaders },
        },
      );
    }
  }),
});

http.route({
  path: "/oauth/token",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/oauth/revoke",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    const params = await parseParams(request);
    let clientId = params.client_id || "";
    let clientSecret = params.client_secret || "";

    const authHeader = request.headers.get("authorization") || request.headers.get("Authorization");
    if (authHeader && /^basic\s+/i.test(authHeader)) {
      try {
        const decoded = atob(authHeader.replace(/^basic\s+/i, ""));
        const separator = decoded.indexOf(":");
        if (separator >= 0) {
          const rawId = decoded.slice(0, separator);
          const rawSecret = decoded.slice(separator + 1);
          try {
            clientId = decodeURIComponent(rawId);
          } catch {
            clientId = rawId;
          }
          try {
            clientSecret = decodeURIComponent(rawSecret);
          } catch {
            clientSecret = rawSecret;
          }
        }
      } catch {
        // Ignore invalid basic auth encoding
      }
    }

    try {
      await ctx.runMutation(internal.mcp.revokeOAuthToken, {
        token: params.token || "",
        clientId,
        clientSecret,
      });
      return new Response(null, {
        status: 200,
        headers: { "Cache-Control": "no-store", ...corsHeaders },
      });
    } catch {
      return new Response(JSON.stringify({ error: "invalid_client" }), {
        status: 401,
        headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...corsHeaders },
      });
    }
  }),
});

http.route({
  path: "/oauth/revoke",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/mcp/connect",
  method: "GET",
  handler: httpAction(async () => {
    const apiUrl = process.env.CONVEX_URL;
    if (!apiUrl) throw new Error("Set CONVEX_URL for this Convex deployment.");
    return new Response(mcpConnectHtml.replace("__CONVEX_API_URL__", apiUrl), {
      headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" },
    });
  }),
});

function faviconPngResponse() {
  const bytes = Uint8Array.from(atob(FAVICON_PNG_BASE64), (char) => char.charCodeAt(0));
  return new Response(bytes, {
    headers: {
      "Content-Type": FAVICON_CONTENT_TYPE,
      "Cache-Control": "public, max-age=31536000, immutable",
    },
  });
}

http.route({
  path: "/favicon.png",
  method: "GET",
  handler: httpAction(async () => faviconPngResponse()),
});

http.route({
  path: "/favicon.ico",
  method: "GET",
  handler: httpAction(async () => faviconPngResponse()),
});

auth.addHttpRoutes(http);

const authorize: McpAuthorizerHandler = async (ctx, args) => {
  const meta = (args.toolMetadata ?? {}) as {
    public?: boolean;
  };
  if (meta.public) {
    return { allowed: true };
  }

  const identity = args.identity ?? (await ctx.auth.getUserIdentity());
  if (!identity) {
    return { allowed: false, reason: "Unauthorized" };
  }

  return { allowed: true };
};

const mcpHandler = httpAction(async (ctx, request) => {
  // Normalize Accept header: MCP Streamable HTTP specification recommends
  // accepting both application/json and text/event-stream, but many clients
  // (including Google Gemini, curl, web clients, and certain MCP SDKs)
  // only send `Accept: application/json` or `*/*` or omit it.
  const accept = request.headers.get("accept") ?? "";
  let normalizedRequest = request;
  if (!accept.includes("application/json") || !accept.includes("text/event-stream")) {
    const headers = new Headers(request.headers);
    headers.set("accept", "application/json, text/event-stream");
    normalizedRequest = new Request(request.url, {
      method: request.method,
      headers,
      body: request.body,
      // @ts-ignore
      duplex: "half",
    });
  }

  // Read the body once so tool calls can be counted after the gateway answers.
  const body = request.method === "POST" ? await normalizedRequest.text() : null;
  if (body !== null) {
    normalizedRequest = new Request(request.url, { method: "POST", headers: normalizedRequest.headers, body });
  }
  let callerTokenHash: string | null = null;

  const response = await gateway.handleMcpRequest(ctx, normalizedRequest, {
    resolveIdentity: async (token) => {
      const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token));
      const tokenHash = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
      const identity = await ctx.runQuery(internal.mcp.resolveAccessToken, { tokenHash });
      if (identity) callerTokenHash = tokenHash;
      return identity;
    },
    authorize,
    tools,
    resources,
    resourceTemplates,
    initializeInstructions: "SGym app links use https://sgym.fyi/app/. When a tool returns a link for a workout, exercise, or saved plan you mention, share that exact URL as a labeled link so the user can open it in SGym.",
    cors: true,
    requireAuth: true,
    serverInfo: {
      name: "sgym-mcp",
      version: "1.0.0",
      title: "Sasha's Gym MCP",
      description: "Authenticated MCP tools for Sasha's Gym workout data.",
    },
  });

  const called = response.ok && callerTokenHash && body ? calledTools(body) : [];
  if (callerTokenHash && called.length > 0) {
    // Counting must never turn a served request into a failed one.
    try {
      await ctx.runMutation(internal.mcpUsage.record, { tokenHash: callerTokenHash, tools: called });
    } catch (error) {
      console.warn("Could not record MCP usage", error);
    }
  }
  return response;
});

// Mount both `/mcp/` and `/mcp`.
for (const path of ["/mcp/", "/mcp"] as const) {
  http.route({ path, method: "POST", handler: mcpHandler });
  http.route({ path, method: "GET", handler: mcpHandler });
  http.route({ path, method: "DELETE", handler: mcpHandler });
  http.route({ path, method: "OPTIONS", handler: mcpHandler });
}

// RFC 9728 protected-resource metadata for MCP OAuth discovery.
http.route({
  path: "/.well-known/oauth-protected-resource",
  method: "GET",
  handler: httpAction(async (ctx, request) =>
    gateway.serveProtectedResourceMetadata(ctx, request),
  ),
});
http.route({
  path: "/.well-known/oauth-protected-resource",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/.well-known/oauth-protected-resource/mcp",
  method: "GET",
  handler: httpAction(async (ctx, request) =>
    gateway.serveProtectedResourceMetadata(ctx, request),
  ),
});
http.route({
  path: "/.well-known/oauth-protected-resource/mcp",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  path: "/.well-known/oauth-protected-resource/mcp/",
  method: "GET",
  handler: httpAction(async (ctx, request) =>
    gateway.serveProtectedResourceMetadata(ctx, request),
  ),
});
http.route({
  path: "/.well-known/oauth-protected-resource/mcp/",
  method: "OPTIONS",
  handler: optionsHandler,
});

http.route({
  pathPrefix: "/.well-known/oauth-protected-resource/",
  method: "GET",
  handler: httpAction(async (ctx, request) =>
    gateway.serveProtectedResourceMetadata(ctx, request),
  ),
});
http.route({
  pathPrefix: "/.well-known/oauth-protected-resource/",
  method: "OPTIONS",
  handler: optionsHandler,
});

registerDashboardRoutes(http);

export default http;
