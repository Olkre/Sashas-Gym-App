"use node";

import { getAuthUserId } from "@convex-dev/auth/server";
import { v } from "convex/values";
import type { FunctionReference } from "convex/server";
import { ToolLoopAgent, isStepCount, jsonSchema, tool as aiTool, type ToolSet } from "ai";
import { createOpenAICompatible } from "@ai-sdk/openai-compatible";
import { Agent, Runner, OpenAIProvider, tool as agentTool } from "@openai/agents";
import OpenAI from "openai";
import { api, internal } from "./_generated/api";
import { action } from "./_generated/server";
import { tools as mcpTools } from "./mcpCatalog";
import { runCoachChat, type CoachActivityEvent } from "./coach";
import { harnessValidator } from "./agentLabConfig";
import { runPiComparison } from "./agentLabPi";
import { LAB_MAX_STEPS, LAB_MAX_TOOL_CALLS, agentLabTools, labInstructions, labSessionEditArguments, labToolArguments, readOnlyLabTools, validateLabRequest, type HarnessId } from "./agentLabPolicy";

const traceValidator = v.object({ tool: v.string(), query: v.string(), returned: v.string(), ms: v.number() });
const resultValidator = v.object({
  harness: harnessValidator, status: v.union(v.literal("complete"), v.literal("error")),
  content: v.string(), error: v.union(v.string(), v.null()), model: v.string(),
  ms: v.number(), steps: v.number(), usage: v.object({ input: v.number(), output: v.number() }),
  traces: v.array(traceValidator), maxOutputTokens: v.number(),
  warning: v.union(v.string(), v.null()),
});
type Trace = { tool: string; query: string; returned: string; ms: number };
type AgentLabArgs = { message: string; model: string; harness: HarnessId; timeZone: string; maxOutputTokens: 700 | 2400 | 4000; allowSessionEdits?: boolean; streamId?: string };

async function executeAgentLab(ctx: any, args: AgentLabArgs, onChunk?: (chunk: string) => void, onActivity?: (activity: string) => void) {
    const userId = await getAuthUserId(ctx);
    const identity = await ctx.auth.getUserIdentity();
    if (!userId || !identity) throw new Error("Sign in to compare agents using your training data.");
    validateLabRequest(args.message, args.timeZone);
    const models = await ctx.runQuery(api.coachModels.listAllowed, {});
    if (!models.some((model: { id: string }) => model.id === args.model)) throw new Error("This model is not available.");
    const apiKey = process.env.OPENROUTER_API_KEY;
    if (!apiKey) throw new Error("Set OPENROUTER_API_KEY on this Convex deployment to enable comparisons.");
    const allowance = await ctx.runQuery(internal.aiUsage.coachWeeklyUsage, { userId });
    if (allowance.remainingTokens <= 0) throw new Error("Your weekly AI token limit has been reached.");

    const startedAt = Date.now();
    const signal = AbortSignal.timeout(120_000);
    const caller = { subject: identity.subject, claims: identity };
    const sessionEditsEnabled = args.allowSessionEdits === true && args.harness !== "shipped";
    const catalog = sessionEditsEnabled ? agentLabTools(mcpTools) : readOnlyLabTools(mcpTools);
    const traces: Trace[] = [];
    const usage = { input: 0, output: 0 };
    let steps = 0;
    let toolCalls = 0;
    let responseModel = args.model;
    let outputLimited = false;
    const maxOutputTokens = args.maxOutputTokens;
    const instructions = labInstructions(args.timeZone, new Date(), sessionEditsEnabled);
    const pendingUsageWrites: Promise<void>[] = [];
    const handlers = Object.fromEntries(catalog.map((definition) => [definition.name, async (input: unknown) => {
      signal.throwIfAborted();
      if (++toolCalls > LAB_MAX_TOOL_CALLS) throw new Error("Tool-call budget reached.");
      const toolStart = Date.now();
      onActivity?.(`Reading ${definition.name.replace(/^sgym_/, "").replaceAll("_", " ")}…`);
      let result: unknown;
      try {
        if (definition.kind === "mutation" && !sessionEditsEnabled) {
          throw new Error("Session edits were not confirmed for this comparison.");
        }
        const toolArgs = definition.kind === "mutation"
          ? labSessionEditArguments(input, caller)
          : labToolArguments(input, caller);
        if (definition.kind === "mutation") {
          result = await ctx.runMutation(definition.fn as FunctionReference<"mutation">, toolArgs);
        } else if (definition.kind === "query") {
          result = await ctx.runQuery(definition.fn as FunctionReference<"query">, toolArgs);
        } else {
          throw new Error("This comparison agent does not support that tool type.");
        }
      } catch (error) {
        // Validation/lookup errors remain visible so the agent can correct its request.
        result = { error: error instanceof Error ? error.message.slice(0, 500) : "SGym data lookup failed." };
      }
      const serialized = JSON.stringify(result) ?? "null";
      traces.push({ tool: definition.name, query: JSON.stringify(input), returned: serialized.length > 30_000 ? serialized.slice(0, 30_000) + "\n[Trace preview truncated; agent received the full result.]" : serialized, ms: Date.now() - toolStart });
      return result;
    }]));

    // Both SDKs use the same endpoint, model, per-call quota check and accounting.
    // Disable retries so a failed comparison cannot silently multiply spend.
    const meteredFetch: typeof fetch = async (input, init) => {
      signal.throwIfAborted();
      await Promise.allSettled(pendingUsageWrites);
      if (++steps > LAB_MAX_STEPS) throw new Error("Model-call budget reached.");
      const remaining = await ctx.runQuery(internal.aiUsage.coachWeeklyUsage, { userId });
      if (remaining.remainingTokens <= 0) throw new Error("Your weekly AI token limit has been reached.");
      const body = JSON.parse(String(init?.body));
      body.max_tokens = Math.min(maxOutputTokens, remaining.remainingTokens);
      delete body.max_completion_tokens;
      if (body.stream === true) body.stream_options = { ...body.stream_options, include_usage: true };
      if (steps === LAB_MAX_STEPS) body.tool_choice = "none";
      const response = await fetch(input, { ...init, body: JSON.stringify(body), signal });
      if (response.ok) {
        if (body.stream === true) {
          const usageWrite = response.clone().text().then(async (raw) => {
            let inputTokens = 0;
            let outputTokens = 0;
            for (const line of raw.split(/\r?\n/)) {
              if (!line.startsWith("data:")) continue;
              const data = line.slice(5).trim();
              if (!data || data === "[DONE]") continue;
              try {
                const payload = JSON.parse(data);
                if (typeof payload.model === "string") responseModel = payload.model;
                if (payload.choices?.[0]?.finish_reason === "length") outputLimited = true;
                inputTokens = Number(payload.usage?.prompt_tokens ?? inputTokens);
                outputTokens = Number(payload.usage?.completion_tokens ?? outputTokens);
              } catch { /* Ignore non-JSON SSE data frames. */ }
            }
            usage.input += inputTokens;
            usage.output += outputTokens;
            await ctx.runMutation(internal.aiUsage.recordCoachUsage, { userId, inputTokens, outputTokens });
          });
          pendingUsageWrites.push(usageWrite);
        } else {
          const payload = await response.clone().json();
          if (typeof payload.model === "string") responseModel = payload.model;
          outputLimited = payload.choices?.[0]?.finish_reason === "length";
          const inputTokens = Number(payload.usage?.prompt_tokens ?? 0);
          const outputTokens = Number(payload.usage?.completion_tokens ?? 0);
          usage.input += inputTokens;
          usage.output += outputTokens;
          await ctx.runMutation(internal.aiUsage.recordCoachUsage, { userId, inputTokens, outputTokens });
        }
      }
      return response;
    };
    try {
      let content: string;
      let resultModel = args.model;
      if (args.harness === "shipped" || args.harness === "sgym") {
        const expanded = args.harness === "sgym";
        const charts: string[] = [];
        const coachActivity = (event: CoachActivityEvent) => {
          if (event.type === "response_start") onActivity?.("Writing answer…");
          else if (event.type === "tool_start") onActivity?.(`Reading ${event.tool.replace(/^sgym_/, "").replaceAll("_", " ")}…`);
          else if (event.type === "ui") charts.push(`\n\n:::sgym-ui progress-chart\n${JSON.stringify(event.chart)}\n:::\n`);
        };
        const result = await runCoachChat(ctx, { message: args.message, model: args.model, history: [] }, onChunk, coachActivity, {
          readOnly: true, signal, maxOutputTokens, maxSteps: LAB_MAX_STEPS,
          onModelCall: () => { steps++; },
          onUsage: (input, output, finishReason) => { usage.input += input; usage.output += output; outputLimited = finishReason === "length"; },
          ...(expanded ? {
            instructions, maxOutputTokens, temperature: 0.3, preserveProgressHistory: true,
            tools: catalog.map((definition) => ({ type: "function" as const, function: { name: definition.name, description: definition.description, parameters: definition.inputSchema } })),
            handlers,
          } : {}),
        });
        content = result.content + charts.join("");
        resultModel = result.model;
        usage.input = result.usage.input;
        usage.output = result.usage.output;
        // The existing loop already accounts for tokens; do not count them again.
        if (!expanded) traces.push(...result.traces.map((trace) => ({ tool: trace.tool, query: trace.query, returned: trace.returned.slice(0, 30_000), ms: trace.ms })));
      } else if (args.harness === "pi") {
        onActivity?.("Running SGym Pi Durable on Cloudflare…");
        content = await runPiComparison({
          message: args.message, model: args.model, instructions, maxOutputTokens,
          tools: catalog.map((definition) => ({
            name: definition.name, description: definition.description,
            inputSchema: definition.inputSchema, readOnly: definition.kind === "query",
          })),
        }, handlers, meteredFetch, signal, onChunk);
      } else if (args.harness === "vercel") {
        onActivity?.("Thinking through your question…");
        const provider = createOpenAICompatible({ name: "openrouter", baseURL: "https://openrouter.ai/api/v1", apiKey, fetch: meteredFetch });
        const tools: ToolSet = Object.fromEntries(catalog.map((definition) => [definition.name, aiTool({
          description: definition.description,
          inputSchema: jsonSchema<Record<string, unknown>>(definition.inputSchema),
          execute: (input) => handlers[definition.name](input),
        })]));
        const agent = new ToolLoopAgent({ model: provider.chatModel(args.model), instructions, tools, maxOutputTokens, temperature: 0.3, maxRetries: 0, stopWhen: isStepCount(LAB_MAX_STEPS), prepareStep: ({ stepNumber }) => stepNumber === LAB_MAX_STEPS - 1 ? { toolChoice: "none" } : {} });
        const result = await agent.stream({ prompt: args.message, abortSignal: signal });
        for await (const chunk of result.textStream) onChunk?.(chunk);
        content = await result.text;
      } else {
        onActivity?.("Thinking through your question…");
        const client = new OpenAI({ apiKey, baseURL: "https://openrouter.ai/api/v1", fetch: meteredFetch, maxRetries: 0 });
        const provider = new OpenAIProvider({ openAIClient: client, useResponses: false });
        const tools = catalog.map((definition) => agentTool({
          name: definition.name, description: definition.description,
          parameters: definition.inputSchema as { type: "object"; properties: Record<string, Record<string, unknown>>; required: string[]; additionalProperties: true },
          strict: false, execute: async (input) => JSON.stringify(await handlers[definition.name](input)),
        }));
        const agent = new Agent({ name: "SGym comparison", instructions, model: args.model, tools, modelSettings: { temperature: 0.3, maxTokens: maxOutputTokens } });
        const runner = new Runner({ modelProvider: provider, tracingDisabled: true });
        const result = await runner.run(agent, args.message, { maxTurns: LAB_MAX_STEPS, signal, stream: true });
        for await (const chunk of result.toTextStream()) onChunk?.(chunk);
        await result.completed;
        content = typeof result.finalOutput === "string" ? result.finalOutput : "";
      }
      await Promise.allSettled(pendingUsageWrites);
      if (args.harness === "vercel" || args.harness === "openai" || args.harness === "pi") resultModel = responseModel;
      if (!content.trim()) throw new Error("The agent finished without an answer. Try a simpler question or a larger answer budget.");
      const warning = outputLimited ? "This answer reached its output limit and may be incomplete. Try a larger answer budget." : steps === LAB_MAX_STEPS ? "This agent used all seven model calls; further lookups were disabled." : null;
      return { harness: args.harness, status: "complete" as const, content, error: null, model: resultModel, ms: Date.now() - startedAt, steps, usage, traces, maxOutputTokens, warning };
    } catch (error) {
      await Promise.allSettled(pendingUsageWrites);
      const message = signal.aborted ? "This run reached its two-minute time limit." : error instanceof Error ? error.message.replaceAll(apiKey, "[redacted]").slice(0, 500) : "This agent run failed.";
      return { harness: args.harness, status: "error" as const, content: "", error: message, model: responseModel, ms: Date.now() - startedAt, steps, usage, traces, maxOutputTokens, warning: null };
    }
}

export const run = action({
  args: { message: v.string(), model: v.string(), harness: harnessValidator, timeZone: v.string(), maxOutputTokens: v.union(v.literal(700), v.literal(2400), v.literal(4000)), allowSessionEdits: v.optional(v.boolean()), streamId: v.optional(v.string()) },
  returns: resultValidator,
  handler: async (ctx, args) => {
    const userId = args.streamId ? await getAuthUserId(ctx) : null;
    const progressRef = internal.agentLabProgress.update;
    let writes = Promise.resolve();
    let bufferedContent = "";
    let currentActivity = "Starting agent…";
    let flushTimer: ReturnType<typeof setTimeout> | undefined;
    const flushProgress = () => {
      if (flushTimer) clearTimeout(flushTimer);
      flushTimer = undefined;
      const content = bufferedContent;
      bufferedContent = "";
      if (!content || !userId || !args.streamId) return;
      writes = writes.then(async () => {
        await ctx.runMutation(progressRef, {
          userId,
          streamId: args.streamId!,
          harness: args.harness,
          content,
          status: "running",
        });
      }).catch(() => undefined);
    };
    if (userId && args.streamId) {
      await ctx.runMutation(progressRef, {
        userId,
        streamId: args.streamId,
        harness: args.harness,
        content: "",
        activity: "Starting agent…",
        status: "running",
        reset: true,
      }).catch(() => undefined);
    }
    const publishActivity = userId && args.streamId ? (activity: string) => {
      if (activity === currentActivity) return;
      currentActivity = activity;
      writes = writes.then(async () => {
        await ctx.runMutation(progressRef, {
          userId,
          streamId: args.streamId!,
          harness: args.harness,
          content: "",
          activity,
          status: "running",
        });
      }).catch(() => undefined);
    } : undefined;
    const onChunk = userId && args.streamId ? (content: string) => {
      bufferedContent += content;
      publishActivity?.("Writing answer…");
      if (bufferedContent.length >= 80) flushProgress();
      else if (!flushTimer) flushTimer = setTimeout(flushProgress, 100);
    } : undefined;
    const result = await executeAgentLab(ctx, args, onChunk, publishActivity);
    flushProgress();
    await writes;
    if (userId && args.streamId) {
      await ctx.runMutation(progressRef, {
        userId,
        streamId: args.streamId,
        harness: args.harness,
        content: "",
        status: result.status,
      }).catch(() => undefined);
    }
    return result;
  },
});
