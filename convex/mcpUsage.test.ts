/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { register } from "convex-mcp-gateway/test";
import { afterEach, describe, expect, it, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { calledTools } from "./mcpUsage";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const DAY_MS = 24 * 60 * 60 * 1000;

function makeTester() {
  const t = convexTest(schema, modules);
  register(t as never);
  return t;
}
type Tester = ReturnType<typeof makeTester>;

const signedIn = (t: Tester, userId: Id<"users">) => t.withIdentity({ subject: `${userId}|session` });

async function userWithToken(t: Tester, label: string) {
  const userId = await t.run((ctx) => ctx.db.insert("users", {}));
  const { token, tokenId } = await signedIn(t, userId).mutation(api.mcp.createAccessToken, { label });
  const tokenHash = (await t.run((ctx) => ctx.db.get(tokenId)))!.tokenHash;
  return { userId, token, tokenHash };
}

const post = (t: Tester, token: string, message: unknown, session?: string) => t.fetch("/mcp", {
  method: "POST",
  headers: {
    authorization: `Bearer ${token}`, "content-type": "application/json", accept: "application/json",
    ...(session ? { "mcp-session-id": session } : {}),
  },
  body: JSON.stringify(message),
});
const call = (name: string, id = 1) => ({ jsonrpc: "2.0", id, method: "tools/call", params: { name, arguments: {} } });

afterEach(() => { vi.useRealTimers(); });

describe("calledTools", () => {
  it("counts catalog tool calls only", () => {
    expect(calledTools(JSON.stringify(call("sgym_whoami")))).toEqual(["sgym_whoami"]);
    expect(calledTools(JSON.stringify([call("sgym_whoami"), call("sgym_bodymap", 2)]))).toEqual(["sgym_whoami", "sgym_bodymap"]);
    expect(calledTools(JSON.stringify(call("made_up")))).toEqual([]);
    expect(calledTools(JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/list" }))).toEqual([]);
    for (const body of ["", "nope", "null", "[null]", '{"method":"tools/call"}']) expect(calledTools(body)).toEqual([]);
  });
});

describe("MCP usage", () => {
  it("counts tool calls that come in over HTTP, and nothing for a bad token", async () => {
    const t = makeTester();
    const { userId, token } = await userWithToken(t, "Claude");
    expect(await signedIn(t, userId).query(api.mcpUsage.mine, {})).toBeNull();

    const hello = await post(t, token, { jsonrpc: "2.0", id: 1, method: "initialize", params: {
      protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" },
    } });
    const session = hello.headers.get("mcp-session-id")!;
    expect((await post(t, token, { jsonrpc: "2.0", id: 1, method: "tools/list" }, session)).status).toBe(200);
    expect((await post(t, token, call("sgym_whoami"))).status).toBe(400);
    const rejected = await post(t, "wrong", call("sgym_whoami"));
    expect(rejected.status).toBe(401);
    expect(await signedIn(t, userId).query(api.mcpUsage.mine, {})).toBeNull();

    const response = await post(t, token, call("sgym_whoami"), session);
    expect(await response.text()).toContain(userId);
    expect(response.status).toBe(200);
    expect(await signedIn(t, userId).query(api.mcpUsage.mine, {})).toMatchObject({
      total: 1, last7Days: 1, last30Days: 1,
      clients: [{ name: "Claude", count: 1 }],
      tools: [{ name: "sgym_whoami", title: "Who am I", count: 1 }],
    });
  });

  it("groups by client and tool, and windows the daily counts", async () => {
    vi.useFakeTimers({ now: Date.UTC(2026, 0, 1, 12), toFake: ["Date"] });
    const t = makeTester();
    const { userId, tokenHash } = await userWithToken(t, "Claude");
    const chatgpt = "chatgpt-hash";
    await t.run((ctx) => ctx.db.insert("mcpAccessTokens", {
      userId, tokenHash: chatgpt, label: "ChatGPT MCP", createdAt: Date.now(), expiresAt: Date.now() + 100 * DAY_MS,
    }));
    const record = (hash: string, tools: string[]) => t.mutation(internal.mcpUsage.record, { tokenHash: hash, tools });
    await record(tokenHash, ["sgym_bodymap"]);
    vi.setSystemTime(Date.UTC(2026, 0, 20, 12));
    await record(tokenHash, ["sgym_whoami", "sgym_whoami"]);
    vi.setSystemTime(Date.UTC(2026, 0, 28, 12));
    await record(chatgpt, ["sgym_whoami"]);

    const usage = await signedIn(t, userId).query(api.mcpUsage.mine, {});
    expect(usage).toMatchObject({ total: 4, last7Days: 1, last30Days: 4 });
    // convex-test may nudge its clock by a millisecond.
    expect(Math.abs(usage!.since - Date.UTC(2026, 0, 1, 12))).toBeLessThan(1000);
    expect(Math.abs(usage!.lastUsedAt - Date.UTC(2026, 0, 28, 12))).toBeLessThan(1000);
    expect(usage!.clients.map((c) => [c.name, c.count])).toEqual([["Claude", 3], ["ChatGPT MCP", 1]]);
    expect(usage!.tools.map((c) => [c.name, c.count])).toEqual([["sgym_whoami", 3], ["sgym_bodymap", 1]]);

    vi.setSystemTime(Date.UTC(2026, 5, 1));
    expect(await signedIn(t, userId).query(api.mcpUsage.mine, {})).toMatchObject({ total: 4, last30Days: 0, clients: [], tools: [] });
  });

  it("shows each user only their own usage and erases it with the account", async () => {
    const t = makeTester();
    const a = await userWithToken(t, "Claude");
    const b = await userWithToken(t, "Claude");
    await t.mutation(internal.mcpUsage.record, { tokenHash: a.tokenHash, tools: ["sgym_whoami"] });
    expect(await signedIn(t, b.userId).query(api.mcpUsage.mine, {})).toBeNull();
    expect(await t.query(api.mcpUsage.mine, {})).toBeNull();

    await t.mutation(internal.mcpUsage.record, { tokenHash: b.tokenHash, tools: ["sgym_whoami"] });
    const { deleteMcpUsage } = await import("./mcpUsage");
    await t.run((ctx) => deleteMcpUsage(ctx, a.userId));
    expect(await signedIn(t, a.userId).query(api.mcpUsage.mine, {})).toBeNull();
    expect(await signedIn(t, b.userId).query(api.mcpUsage.mine, {})).toMatchObject({ total: 1 });
  });
});
