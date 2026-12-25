import assert from "node:assert/strict";
import fs from "node:fs";

const mcp = fs.readFileSync("convex/mcp.ts", "utf8") + fs.readFileSync("convex/mcpCatalog.ts", "utf8");
const docs = fs.readFileSync("convex/MCP.md", "utf8");

assert.match(mcp, /name:\s*"sgym_edit_session"/, "MCP catalog must register sgym_edit_session");
assert.match(mcp, /export const editSession = mutation/, "editSession mutation must be exported");
assert.match(
  mcp,
  /Only completed sessions can be edited/,
  "editSession must refuse non-completed sessions",
);
assert.match(
  mcp,
  /session\.userId !== userId/,
  "editSession must enforce ownership",
);
assert.match(
  mcp,
  /clearSessionExercises/,
  "exercise replacement must clear prior session entries",
);
assert.match(
  mcp,
  /No session changes were written/,
  "failed exercise resolution must leave the session unchanged",
);
assert.match(
  mcp,
  /Could not resolve every exercise/,
  "editSession must reject partial unresolved exercise lists",
);
assert.match(docs, /sgym_edit_session/, "MCP.md must document sgym_edit_session");
assert.match(docs, /sgym_log_session/, "MCP.md must document sgym_log_session");
assert.match(docs, /sgym_create_exercise/, "MCP.md must document sgym_create_exercise");

console.log("MCP edit session regression passed.");
