import agent from "@convex-dev/agent/convex.config.js";
import { defineApp } from "convex/server";
import mcpGateway from "convex-mcp-gateway/convex.config.js";

const app = defineApp();
app.use(mcpGateway);
app.use(agent);

export default app;
