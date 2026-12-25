/** Runtime vars may differ from the empty defaults in the generated Wrangler types. */
export type WebWorkerEnv = Omit<Env, 'CONVEX_SITE_URL' | 'CHAT_OWNER_USER_ID' | 'SGYM_MCP_URL' | 'SGYM_CUSTOM_MODEL_EMAIL'> & {
  CONVEX_SITE_URL: string
  CHAT_OWNER_USER_ID: string
  SGYM_MCP_URL: string
  SGYM_CUSTOM_MODEL_EMAIL: string
  /** Optional secrets are provisioned on the Worker, never in source. */
  SGYM_PI_BRIDGE_SECRET?: string
  OPENROUTER_API_KEY?: string
  SGYM_MCP_TOKEN?: string
}
