import { internal } from "./_generated/api";
import type { ActionCtx } from "./_generated/server";
import type { Id } from "./_generated/dataModel";
import type { CoachActivityEvent } from "./coach";
import type { Infer } from "convex/values";
import { sharedMessageValidator } from "./sharedCoachSchema";
type Message = Infer<typeof sharedMessageValidator>;
export function createRunPersistence(ctx: ActionCtx, runId: Id<"coachRuns">, initial: Message) {
  let snapshot: Message = initial;
  const calls = new Map<string, string>();
  let sequence = 0;
  let lastFlush = 0;
  let queue = Promise.resolve();
  let failure: unknown;
  const flush = (force = false) => {
    if (!force && Date.now() - lastFlush < 300) return;
    lastFlush = Date.now();
    const saved = JSON.parse(JSON.stringify(snapshot)) as Message;
    queue = queue.then(async () => {
      if (!await ctx.runMutation(internal.sharedCoach.publish, { runId: runId, snapshot: saved })) throw new Error("This chat was stopped or deleted.");
    }).catch(error => { failure = error; });
  };
  const chunk = (content: string) => {
    if (failure) throw failure;
    if (snapshot.content.length + content.length > 200_000) throw new Error("Coach response exceeds the saved message limit.");
    snapshot = { ...snapshot, content: snapshot.content + content };
    flush();
  };
  const activity = (event: CoachActivityEvent) => {
    if (failure) throw failure;
    const now = Date.now();
    if (event.type === "ui") chunk(`\n\n:::sgym-ui progress-chart\n${JSON.stringify(event.chart)}\n:::\n\n`);
    if (event.type === "tool_start") {
      if ((snapshot.tools?.length ?? 0) >= 36) throw new Error("Coach tool budget reached.");
      const id = `coach-call-${++sequence}`;
      if (event.callId) calls.set(event.callId, id);
      snapshot = { ...snapshot, tools: [...(snapshot.tools ?? []), { id, name: event.tool, status: "running", startedAt: now,
        input: event.callId ? JSON.stringify(event.args, null, 2).slice(0, 1000) : undefined }] };
      flush(true);
    }
    if (event.type === "tool_done") {
      const previous = snapshot.tools?.find(t => event.callId ? t.id === calls.get(event.callId) : t.name === event.tool && t.status === "running");
      if (event.callId) calls.delete(event.callId);
      const tool = { ...previous, id: previous?.id ?? `coach-call-${++sequence}`, name: event.tool, status: event.error ? "error" as const : "done" as const,
        output: event.result?.slice(0, 4000), error: event.error?.slice(0, 1000), ms: event.ms, endedAt: now };
      snapshot = { ...snapshot, tools: previous ? snapshot.tools?.map(t => t.id === previous.id ? tool : t) : [...(snapshot.tools ?? []), tool] };
      flush(true);
    }
  };
  return {
    chunk, activity,
    assertActive: async () => {
      if (failure) throw failure;
      if (!await ctx.runQuery(internal.sharedCoach.workerActive, { runId: runId })) throw new Error("This chat was stopped or deleted.");
    },
    finish: async (followUps?: string[], error?: string) => {
      snapshot = { ...snapshot, followUps };
      flush(true);
      await queue;
      // A stopped/deleted row refuses completion, even if a network response
      // arrives late. Never turn persistence failure into a second model call.
      if (failure && !error) throw failure;
      await ctx.runMutation(internal.sharedCoach.finish, { runId: runId, snapshot: JSON.parse(JSON.stringify(snapshot)),
        status: error ? "failed" : "completed", error: error?.slice(0, 2000) });
    },
  };
}
