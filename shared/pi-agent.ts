// Wire format for the private Convex → Cloudflare comparison bridge.
// Provider credentials and user identity never cross this boundary.
export type PiRunInput = {
  message: string
  model: string
  instructions: string
  maxOutputTokens: number
  tools: { name: string; description: string; inputSchema: Record<string, unknown>; readOnly: boolean }[]
}
export type PiRequest = { id: string } & (
  | { kind: 'model'; body: string }
  | { kind: 'tool'; name: string; input: unknown }
)
export type PiReply = { id: string; body: string; status: number; contentType: string }
export type PiExchange = {
  requests: PiRequest[]
  result?: { status: 'done' | 'unanswered'; text?: string; reason?: string }
}
