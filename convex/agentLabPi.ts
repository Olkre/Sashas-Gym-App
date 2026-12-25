"use node";

import { randomUUID } from "node:crypto";
import type { PiExchange, PiReply, PiRunInput } from "../shared/pi-agent";

// Convex remains the only holder of provider credentials and authenticated
// tool handlers. Pi owns orchestration; this private bridge executes its I/O.
export async function runPiComparison(
  input: PiRunInput,
  handlers: Record<string, (input: unknown) => Promise<unknown>>,
  meteredFetch: typeof fetch,
  signal: AbortSignal,
  onChunk?: (text: string) => void,
): Promise<string> {
  const workerUrl = process.env.SGYM_PI_WORKER_URL;
  const secret = process.env.SGYM_PI_BRIDGE_SECRET;
  if (!workerUrl || !secret) throw new Error("The Pi agent needs SGYM_PI_WORKER_URL and SGYM_PI_BRIDGE_SECRET on this Convex deployment.");
  const base = new URL(workerUrl);
  if (base.protocol !== "https:" && base.hostname !== "localhost" && base.hostname !== "127.0.0.1") throw new Error("Pi requires an HTTPS Worker URL.");
  const runId = randomUUID();
  async function exchange(operation: string, body: unknown, requestSignal = signal) {
    const response = await fetch(new URL(`/api/agent-lab/pi/${runId}/${operation}`, base), {
      method: "POST", redirect: "error", signal: requestSignal,
      headers: { authorization: `Bearer ${secret}`, "content-type": "application/json" },
      body: JSON.stringify(body),
    });
    if (!response.ok) throw new Error(`The Pi Worker returned ${response.status}. Check the Worker deployment and bridge secret.`);
    return response.json() as Promise<PiExchange>;
  }
  try {
    await exchange("start", input);
    let replies: PiReply[] = [];
    for (;;) {
      signal.throwIfAborted();
      const state = await exchange("exchange", replies);
      replies = [];
      if (state.result) {
        if (state.result.status !== "done") throw new Error(`Pi ended without an answer (${state.result.reason ?? "unknown"}).`);
        return state.result.text ?? "";
      }
      // Sequential execution retains the shared quota/accounting order, even
      // when Pi schedules several independent tools at once.
      for (const request of state.requests) {
        if (request.kind === "model") {
          const body = JSON.parse(request.body);
          // The runtime cannot choose another provider, model, or URL.
          body.model = input.model;
          const response = await meteredFetch("https://openrouter.ai/api/v1/chat/completions", {
            method: "POST", headers: { authorization: `Bearer ${process.env.OPENROUTER_API_KEY}`, "content-type": "application/json" },
            body: JSON.stringify(body),
          });
          if (!response.ok) throw new Error(`Pi's model request failed (${response.status}).`);
          const raw = await readPiModelResponse(response, onChunk);
          replies.push({ id: request.id, body: raw, status: response.status, contentType: response.headers.get("content-type") ?? "text/event-stream" });
        } else {
          // Only this run's allowed catalog can resolve a tool. Identity is
          // injected by the existing handler, never supplied by Cloudflare.
          if (!Object.hasOwn(handlers, request.name)) throw new Error("Pi requested a tool unavailable to this comparison.");
          const result = await handlers[request.name](request.input);
          replies.push({ id: request.id, body: JSON.stringify(result) ?? "null", status: 200, contentType: "application/json" });
        }
      }
      if (!state.requests.length) await new Promise((resolve) => setTimeout(resolve, 150));
    }
  } finally {
    // Cleanup has its own deadline even when the comparison timeout fired.
    // A Worker-side scheduled expiry also removes data if Convex disconnects.
    await exchange("stop", {}, AbortSignal.timeout(5000)).catch(() => undefined);
  }
}

async function readPiModelResponse(response: Response, onChunk?: (text: string) => void) {
  const reader = response.body?.getReader();
  if (!reader) throw new Error("Pi's model returned an empty response.");
  const decoder = new TextDecoder();
  let raw = "";
  let pending = "";
  let bytes = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      bytes += value.byteLength;
      if (bytes > 2_000_000) throw new Error("Pi's model response exceeded the comparison size limit.");
      const text = decoder.decode(value, { stream: true });
      raw += text;
      pending += text;
      const lines = pending.split(/\r?\n/);
      pending = lines.pop() ?? "";
      for (const line of lines) {
        if (!line.startsWith("data:")) continue;
        try {
          const delta = JSON.parse(line.slice(5)).choices?.[0]?.delta;
          if (typeof delta?.content === "string") onChunk?.(delta.content);
        } catch { /* SSE terminator or non-JSON frame. */ }
      }
    }
    return raw + decoder.decode();
  } finally {
    await reader.cancel().catch(() => undefined);
    reader.releaseLock();
  }
}
