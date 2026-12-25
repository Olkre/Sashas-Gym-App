import { persistedCoachResponse } from "./coachPersistence";
import { getAuthUserId } from "@convex-dev/auth/server";
import { httpAction } from "./_generated/server";
import { runCoachChat, type CoachChatArgs } from "./coach";

/** Both routes share the engine. The new shared UI never enters guest mode. */
export function coachStreamHttpAction(options: {
  authenticatedOnly: boolean;
  persistConversations?: boolean;
  corsHeaders: Record<string, string>;
}) {
  return httpAction(async (ctx, request) => {
    const jsonHeaders = { "Content-Type": "application/json", "Cache-Control": "no-store", ...options.corsHeaders };
    if (options.authenticatedOnly) {
      const userId = await getAuthUserId(ctx);
      const identity = await ctx.auth.getUserIdentity();
      if (!userId || !identity) return new Response(JSON.stringify({ error: "Sign in to use Coach." }), { status: 401, headers: jsonHeaders });
    }
    let args: CoachChatArgs & { requestId?: string };
    try {
      args = await request.json() as CoachChatArgs & { requestId?: string };
      if (!args.message || !args.model || !Array.isArray(args.history)) throw new Error("Invalid Coach request.");
      if (options.authenticatedOnly) {
        const allowed = new Set(["message", "model", "history", "conversationId", "context", "timeZone", "requestId"]);
        if (Object.keys(args).some(key => !allowed.has(key)) || args.history.some(item => !item || Object.keys(item).some(key => key !== "role" && key !== "content"))) throw new Error("Unsupported Coach request fields.");
      }
    } catch (error) {
      return new Response(JSON.stringify({ error: error instanceof Error ? error.message : "Invalid request" }), { status: 400, headers: jsonHeaders });
    }
    if (options.persistConversations) {
      if (!args.requestId || typeof args.requestId !== "string") return new Response(JSON.stringify({ error: "A request ID is required." }), { status: 400, headers: jsonHeaders });
      try { return await persistedCoachResponse(ctx, { ...args, requestId: args.requestId }, options.corsHeaders); }
      catch (error) { return new Response(JSON.stringify({ error: error instanceof Error ? error.message : "Chat unavailable." }), { status: 409, headers: jsonHeaders }); }
    }
    const encoder = new TextEncoder();
    const stream = new TransformStream<Uint8Array, Uint8Array>();
    const writer = stream.writable.getWriter();
    let connected = true;
    let writeQueue = Promise.resolve();
    const send = (event: string, data: unknown) => {
      writeQueue = writeQueue.then(async () => {
        if (connected) await writer.write(encoder.encode(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`));
      }).catch(() => { connected = false; });
      return writeQueue;
    };
    void (async () => {
      try {
        // "done" goes out as soon as the answer exists; trailing saves finish after.
        await runCoachChat(ctx, args,
          chunk => { void send("chunk", { content: chunk }); },
          activity => { void send("activity", activity); },
          undefined, undefined,
          result => send("done", { traces: result.traces, usage: result.usage, model: result.model, followUps: result.followUps }));
      } catch (error) {
        await send("error", { message: error instanceof Error ? error.message : "The coach could not respond right now." });
      } finally {
        await writeQueue;
        await writer.close().catch(() => {});
      }
    })();
    return new Response(stream.readable, { headers: {
      "Content-Type": "text/event-stream; charset=utf-8",
      "Cache-Control": "no-store, no-transform",
      Connection: "keep-alive",
      ...options.corsHeaders,
    } });
  });
}
