import { internal } from "./_generated/api";
import type { ActionCtx } from "./_generated/server";
import type { CoachChatArgs } from "./coach";

/** HTTP observes a scheduled task; closing the connection never owns the run. */
export async function persistedCoachResponse(ctx: ActionCtx, args: CoachChatArgs & { requestId: string }, corsHeaders: Record<string, string>) {
  if (!args.conversationId) throw new Error("A conversation ID is required.");
  const { runId } = await ctx.runMutation(internal.sharedCoach.begin, { clientId: args.conversationId, requestId: args.requestId,
    message: args.message, model: args.model, timeZone: args.timeZone, context: args.context });
  const encoder = new TextEncoder();
  const stream = new TransformStream<Uint8Array, Uint8Array>();
  const writer = stream.writable.getWriter();
  let connected = true;
  void writer.closed.catch(() => { connected = false; });
  const send = (event: string, data: unknown) => writer.write(encoder.encode(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`));
  void (async () => {
    let content = "";
    const seenTools = new Map<string, string>();
    try {
      await send("activity", { type: "response_start" });
      for (;;) {
        if (!connected) break;
        const state = await ctx.runQuery(internal.sharedCoach.watch, { runId });
        const snapshot = state.snapshot;
        if (snapshot) {
          if (!snapshot.content.startsWith(content)) throw new Error("Saved response changed. Reopen this chat.");
          if (snapshot.content.length > content.length) await send("chunk", { content: snapshot.content.slice(content.length) });
          content = snapshot.content;
          for (const tool of snapshot.tools ?? []) {
            if (!seenTools.has(tool.id)) {
              let input: Record<string, unknown> = {};
              try { input = JSON.parse(tool.input ?? "{}"); } catch { input = { preview: tool.input }; }
              await send("activity", { type: "tool_start", tool: tool.name, callId: tool.id, args: input });
            }
            if (tool.status !== "running" && seenTools.get(tool.id) !== tool.status) await send("activity", { type: "tool_done", tool: tool.name, callId: tool.id, result: tool.output, ms: tool.ms, error: tool.error });
            seenTools.set(tool.id, tool.status);
          }
        }
        if (state.status !== "running") {
          if (state.status === "completed") await send("done", { model: args.model, followUps: snapshot?.followUps });
          else await send("error", { message: state.error ?? "This run was interrupted. Reopen the chat to recover its saved progress." });
          break;
        }
        await new Promise(resolve => setTimeout(resolve, 300));
      }
    } catch (error) {
      // A disconnected observer cannot cancel or retry the scheduled task.
      await send("error", { message: error instanceof Error ? error.message : "Connection interrupted." }).catch(() => {});
    } finally { await writer.close().catch(() => {}); }
  })();
  return new Response(stream.readable, { headers: { "Content-Type": "text/event-stream; charset=utf-8", "Cache-Control": "no-store, no-transform", ...corsHeaders } });
}
