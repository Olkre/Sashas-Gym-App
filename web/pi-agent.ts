import { Agent } from 'agents'
import { PiHarness } from 'agents/harness/pi'
import { createModels, createProvider } from '@earendil-works/pi-ai/models'
import { stream, streamSimple } from '@earendil-works/pi-ai/api/openai-completions'
import { Type, type Model } from '@earendil-works/pi-ai'
import { Harness, createRegistry } from '@earendil-works/pi-durable'
import type { PiExchange, PiReply, PiRequest, PiRunInput } from '../shared/pi-agent'
import type { WebWorkerEnv } from './worker-env'

type StoredRun = { input: PiRunInput; expiresAt: number }
type Mail = { request: PiRequest; reply?: PiReply }
const operationId = 'comparison'

// One object per server-generated comparison attempt. Only the authenticated
// gateway can invoke these RPC methods; no Agent WebSocket route is mounted.
export class SGymPiAgent extends Agent<Env> {
  readonly registry = createRegistry()
  readonly harness = new PiHarness({
    harness: async ({ storage, context, onWake }) => {
      const run = await this.ctx.storage.get<StoredRun>('run')
      if (run) this.installTools(run.input)
      const model: Model<'openai-completions'> = {
        id: 'comparison-model', name: 'SGym comparison model', provider: 'sgym-relay',
        api: 'openai-completions', baseUrl: 'https://openrouter.ai/api/v1',
        reasoning: false, input: ['text'], contextWindow: 128_000,
        maxTokens: 4000,
        cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
      }
      const options = {
        apiKey: 'relay-only', maxRetries: 0, maxTokens: 4000,
        temperature: 0.3,
        fetch: (async (_url, init) => {
          const reply = await this.relay({ kind: 'model', body: String(init?.body) })
          return new Response(reply.body, { status: reply.status, headers: { 'content-type': reply.contentType } })
        }) satisfies typeof fetch,
      }
      const models = createModels()
      models.setProvider(createProvider({
        id: model.provider, models: [model],
        auth: { apiKey: { name: 'Convex relay', resolve: async () => ({ auth: { apiKey: 'relay-only' } }) } },
        api: {
          stream: (_model, transcript, requestOptions) => stream(model, transcript, { ...requestOptions, ...options }),
          streamSimple: (_model, transcript, requestOptions) => streamSimple(model, transcript, { ...requestOptions, ...options }),
        },
      }))
      return Harness.open(storage, { models, registry: this.registry, onWake, settings: { retry: { maxRetries: 0 } } }, context)
    },
  })

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env)
    this.lifecycle.use(this.harness)
  }

  private installTools(input: PiRunInput) {
    this.registry.install({
      name: 'sgym',
      sections: [{ key: 'sgym_coach', tag: false, render: () => input.instructions }],
      tools: input.tools.map((tool) => ({
        name: tool.name,
        description: tool.description,
        parameters: Type.Unsafe<Record<string, unknown>>(tool.inputSchema),
        replay: tool.readOnly ? 'safe' as const : 'unsafe' as const,
        execute: async (input: unknown, api) => {
          const reply = await this.relay({ kind: 'tool', name: tool.name, input }, api.callId)
          return { output: [{ type: 'text' as const, text: reply.body }] }
        },
      })),
    })
  }

  private async requireRun(): Promise<StoredRun> {
    const run = await this.ctx.storage.get<StoredRun>('run')
    if (!run || run.expiresAt <= Date.now()) throw new Error('This comparison has expired.')
    return run
  }

  private async relay(request: Omit<Extract<PiRequest, { kind: 'model' }>, 'id'> | Omit<Extract<PiRequest, { kind: 'tool' }>, 'id'>, callId?: string): Promise<PiReply> {
    await this.requireRun()
    // A repeated read/model request after eviction reuses its committed reply.
    // Writes are never replayed by Pi (replay: unsafe).
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(JSON.stringify({ request, callId })))
    const id = Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, '0')).join('')
    const key = `mail:${id}`
    if (!await this.ctx.storage.get(key)) await this.ctx.storage.put<Mail>(key, { request: { ...request, id } })
    for (;;) {
      await this.requireRun()
      const mail = await this.ctx.storage.get<Mail>(key)
      if (mail?.reply) return mail.reply
      await new Promise((resolve) => setTimeout(resolve, 100))
    }
  }

  async start(input: PiRunInput): Promise<void> {
    if (await this.ctx.storage.get('run')) throw new Error('This comparison has already started.')
    await this.ctx.storage.put<StoredRun>('run', { input, expiresAt: Date.now() + 120_000 })
    await this.schedule(180, 'expire')
    await this.harness.pi()
    this.installTools(input)
    await this.harness.session().setModel({ provider: 'sgym-relay', id: 'comparison-model' })
    await this.harness.submit(input.message, { operationId })
  }

  async exchange(replies: PiReply[]): Promise<PiExchange> {
    await this.requireRun()
    for (const reply of replies) {
      const key = `mail:${reply.id}`
      const mail = await this.ctx.storage.get<Mail>(key)
      if (!mail || mail.reply) continue
      await this.ctx.storage.put<Mail>(key, { ...mail, reply })
    }
    const pending = await this.harness.pending()
    if (!pending.length) {
      const result = await this.harness.wait(operationId)
      return { requests: [], result }
    }
    const mail = await this.ctx.storage.list<Mail>({ prefix: 'mail:' })
    return { requests: [...mail.values()].filter((item) => !item.reply).map((item) => item.request) }
  }

  async expire(): Promise<void> {
    await this.harness.abort()
    await this.harness.dispose()
    // Agent.destroy also stops lifecycle jobs before wiping SQLite; deleting
    // storage directly races Pi's outstanding wake-job bookkeeping.
    await this.destroy()
  }
}

export async function handlePiRequest(request: Request, env: WebWorkerEnv): Promise<Response> {
  if (request.method !== 'POST') return new Response('Method not allowed', { status: 405 })
  if (!env.SGYM_PI_BRIDGE_SECRET) return new Response('Pi is not configured', { status: 503 })
  const provided = request.headers.get('authorization') ?? ''
  const hash = (value: string) => crypto.subtle.digest('SHA-256', new TextEncoder().encode(value))
  const [actual, expected] = await Promise.all([hash(provided), hash(`Bearer ${env.SGYM_PI_BRIDGE_SECRET}`)])
  if (!crypto.subtle.timingSafeEqual(actual, expected)) return new Response('Unauthorized', { status: 401 })
  const match = new URL(request.url).pathname.match(/^\/api\/agent-lab\/pi\/([a-f0-9-]{36})\/(start|exchange|stop)$/)
  if (!match) return new Response('Not found', { status: 404 })
  const agent = env.SGYM_PI_AGENT.getByName(match[1])
  try {
    if (match[2] === 'start') {
      await agent.start(await request.json<PiRunInput>())
      return Response.json({ started: true })
    }
    if (match[2] === 'stop') {
      await agent.expire()
      return Response.json({ stopped: true })
    }
    return Response.json(await agent.exchange(await request.json<PiReply[]>()))
  } catch (error) {
    console.error('Pi bridge failed', error instanceof Error ? error.message : 'Unknown runtime error')
    return Response.json({ error: 'The Pi comparison could not continue.' }, { status: 500 })
  }
}
