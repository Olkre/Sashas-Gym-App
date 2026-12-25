/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { afterEach, describe, expect, it, vi } from "vitest";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
afterEach(() => vi.unstubAllEnvs());

describe("HTTP deployment configuration", () => {
  it("does not fall back to another installation when URLs are missing", async () => {
    vi.stubEnv("CONVEX_SITE_URL", "");
    vi.stubEnv("CONVEX_URL", "");
    const t = convexTest(schema, modules);
    await expect(t.fetch("/.well-known/oauth-authorization-server")).rejects.toThrow("Set CONVEX_SITE_URL");
    await expect(t.fetch("/mcp/connect")).rejects.toThrow("Set CONVEX_URL");
  });

  it("uses the configured deployment for OAuth discovery and MCP connect", async () => {
    vi.stubEnv("CONVEX_SITE_URL", "https://example.convex.site");
    vi.stubEnv("CONVEX_URL", "https://example.convex.cloud");
    const t = convexTest(schema, modules);
    const metadata = await (await t.fetch("/.well-known/oauth-authorization-server")).json();
    expect(metadata.issuer).toBe("https://example.convex.site");
    expect(await (await t.fetch("/mcp/connect")).text()).toContain("https://example.convex.cloud");
  });
});
