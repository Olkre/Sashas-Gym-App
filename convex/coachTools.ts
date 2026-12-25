import { Validator, type Schema } from "@cfworker/json-schema";
import { tools as mcpTools } from "./mcpCatalog";

// The same schemas and implementations power external MCP clients and Coach.
// Authentication is injected after validation and is never a model argument.
export function coachToolCatalog(readOnly: boolean) {
  // sgym_app_versions is owner-only admin data; Coach never offers it to a model.
  const catalog = mcpTools.filter((tool) => tool.name !== "sgym_whoami" && tool.name !== "sgym_app_versions" &&
    (!readOnly || (tool.kind === "query" && tool.annotations?.readOnlyHint === true)));
  const edit = catalog.find((tool) => tool.name === "sgym_edit_session");
  if (edit) {
    const schema: Record<string, any> = JSON.parse(JSON.stringify(edit.inputSchema));
    delete schema.properties?.sessionId;
    schema.required = (schema.required ?? []).filter((key: string) => key !== "sessionId");
    catalog.push({ ...edit, name: "sgym_edit_latest_session", inputSchema: schema,
      description: "Edit the signed-in user's most recent completed workout. The server resolves its session ID. Send only the properties requested by the user; omit exercises for metadata edits. Never use this for a different or active workout." });
  }
  return catalog;
}

export function toolSchema(schema: Record<string, any>): Record<string, any> {
  // Convex rejects unknown fields; expose and enforce that same boundary here.
  if (schema.type === "object") {
    // Explicit dictionaries (for example body-map metadata) have arbitrary keys.
    // Closing those like fixed-shape objects would break valid MCP arguments.
    const dictionary = schema.properties === undefined && schema.additionalProperties;
    return { ...schema, additionalProperties: dictionary
      ? typeof dictionary === "object" ? toolSchema(dictionary) : dictionary
      : false,
      ...(schema.properties ? { properties: Object.fromEntries(Object.entries(schema.properties).map(([key, value]) => [key, toolSchema(value as Record<string, any>)])) } : {}),
    };
  }
  if (schema.type === "array") return { ...schema, items: toolSchema(schema.items) };
  return { ...schema, ...Object.fromEntries(["anyOf", "oneOf", "allOf"].filter((key) => schema[key]).map((key) => [key, schema[key].map(toolSchema)])) };
}

export function parseToolInput(raw: string, schema: Record<string, any>): Record<string, unknown> {
  let input: unknown;
  try { input = JSON.parse(raw); }
  catch { throw new Error("Arguments are incomplete or invalid JSON. Resend the complete arguments as a JSON object. No tool was executed."); }
  if (!input || typeof input !== "object" || Array.isArray(input)) throw new Error("Arguments must be a JSON object. No tool was executed.");
  const result = new Validator(toolSchema(schema) as Schema).validate(input);
  if (!result.valid) throw new Error(`Invalid arguments: ${result.errors.map((error) => `${error.instanceLocation || "/"}: ${error.error}`).join("; ")}. Correct the arguments using the tool schema. For workout sets, send only the metrics for that type: strength reps/weightLb; cardio durationMinutes/distanceMiles; holds durationSeconds with optional weightLb for added load. Omit unrelated metrics rather than filling them with zero. No tool was executed.`);
  return input as Record<string, unknown>;
}

export function stableToolKey(name: string, input: unknown): string {
  const canonical = (value: any): any => Array.isArray(value) ? value.map(canonical) : value && typeof value === "object"
    ? Object.fromEntries(Object.keys(value).sort().map((key) => [key, canonical(value[key])])) : value;
  return `${name}:${JSON.stringify(canonical(input))}`;
}
