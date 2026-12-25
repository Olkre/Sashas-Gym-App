import { PostHog } from "posthog-node/edge";

export type AiTraceContext = {
  distinctId?: string;
  sessionId: string;
  traceId: string;
};

type AiGeneration = AiTraceContext & {
  model: string;
  startedAt: number;
  usage?: unknown;
};

type AiToolSpan = AiTraceContext & {
  name: string;
  startedAt: number;
  error?: string;
};

const projectToken = process.env.POSTHOG_PROJECT_TOKEN;
const host = process.env.POSTHOG_HOST;

if (process.env.NODE_ENV === "development") {
  if (!projectToken) {
    console.error("POSTHOG_PROJECT_TOKEN variable required by PostHog is missing or un-configured, this causes events to be silently missed. This error stops appearing once POSTHOG_PROJECT_TOKEN is configured");
  }
  if (!host) {
    console.error("POSTHOG_HOST variable required by PostHog is missing or un-configured, this causes events to be silently missed. This error stops appearing once POSTHOG_HOST is configured");
  }
}

const posthog = projectToken && host
  ? new PostHog(projectToken, {
      host,
      flushAt: 1,
      flushInterval: 0,
      privacyMode: true,
    })
  : null;

export function createAiTraceContext(distinctId?: string, sessionId?: string): AiTraceContext {
  return {
    distinctId,
    sessionId: validAiSessionId(sessionId) ? sessionId : crypto.randomUUID(),
    traceId: crypto.randomUUID(),
  };
}

export async function captureAiGeneration({
  distinctId,
  sessionId,
  traceId,
  model,
  startedAt,
  usage,
}: AiGeneration) {
  if (!posthog) return;

  try {
    const details = usage as { prompt_tokens_details?: unknown; completion_tokens_details?: unknown } | undefined;
    posthog.capture({
      distinctId: distinctId ?? sessionId,
      event: "$ai_generation",
      properties: {
        $ai_provider: "openrouter",
        $ai_model: model,
        $ai_latency: (Date.now() - startedAt) / 1_000,
        $ai_input_tokens: tokenCount(usage, "prompt_tokens", "input_tokens"),
        $ai_output_tokens: tokenCount(usage, "completion_tokens", "output_tokens"),
        $ai_cache_read_input_tokens: tokenCount(details?.prompt_tokens_details, "cached_tokens"),
        $ai_cache_creation_input_tokens: tokenCount(details?.prompt_tokens_details, "cache_write_tokens"),
        $ai_cache_reporting_exclusive: false,
        $ai_reasoning_tokens: tokenCount(details?.completion_tokens_details, "reasoning_tokens"),
        $ai_session_id: sessionId,
        $ai_trace_id: traceId,
      },
    });
    await posthog.flush();
  } catch (error) {
    console.error("PostHog AI Observability generation capture failed", error);
  }
}

export async function captureAiToolSpan({
  distinctId,
  sessionId,
  traceId,
  name,
  startedAt,
  error,
}: AiToolSpan) {
  if (!posthog) return;

  try {
    posthog.capture({
      distinctId: distinctId ?? sessionId,
      event: "$ai_span",
      properties: {
        $ai_span_name: name,
        $ai_span_type: "tool",
        $ai_latency: (Date.now() - startedAt) / 1_000,
        $ai_session_id: sessionId,
        $ai_trace_id: traceId,
        ...(error ? { $ai_error: "Tool execution failed" } : {}),
      },
    });
    await posthog.flush();
  } catch (captureError) {
    console.error("PostHog AI Observability tool-span capture failed", captureError);
  }
}

function validAiSessionId(value: string | undefined): value is string {
  return typeof value === "string" && /^[A-Za-z0-9\-_~.@()!':|]+$/.test(value);
}

function tokenCount(usage: unknown, primaryKey: string, alternateKey = primaryKey): number | undefined {
  if (!usage || typeof usage !== "object") return undefined;
  const value = (usage as Record<string, unknown>)[primaryKey] ?? (usage as Record<string, unknown>)[alternateKey];
  const count = Number(value);
  return Number.isFinite(count) ? count : undefined;
}
