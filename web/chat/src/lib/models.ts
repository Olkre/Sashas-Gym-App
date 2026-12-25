export type ChatModelOption = {
  id: string
  label: string
  tag?: string
  pricePerMillionUsd?: { input: number; output: number }
  speed?: { tokensPerSecond?: number }
}

export const DEFAULT_MODELS: readonly ChatModelOption[] = [
  { id: "openai/gpt-6-luna", label: "GPT-6 Luna", pricePerMillionUsd: { input: 0.10, output: 0.50 }, speed: { tokensPerSecond: 75 } },
  { id: "anthropic/claude-haiku-5.5", label: "Claude Haiku 5.5", pricePerMillionUsd: { input: 0.10, output: 0.50 }, speed: { tokensPerSecond: 110 } },
  { id: "meta/muse-spark-1.3-contributor", label: "Muse Spark 1.3 Contributor", pricePerMillionUsd: { input: 0.10, output: 0.20 }, speed: { tokensPerSecond: 135 } },
  { id: "openai/gpt-5.4-nano", label: "GPT-5.4 Nano", pricePerMillionUsd: { input: 0.20, output: 1.25 }, speed: { tokensPerSecond: 125 } },
  { id: "openai/gpt-5-nano", label: "GPT-5 Nano", pricePerMillionUsd: { input: 0.05, output: 0.40 }, speed: { tokensPerSecond: 135 } },
  { id: "openai/gpt-oss-120b:nitro", label: "GPT-OSS 120B Nitro", pricePerMillionUsd: { input: 0.15, output: 0.60 }, speed: { tokensPerSecond: 95 } },
  { id: "upstage/solar-mini4", label: "Solar Mini 4", pricePerMillionUsd: { input: 0.05, output: 0.20 }, speed: { tokensPerSecond: 105 } },
  { id: "google/gemini-3.5-flash-lite", label: "Gemini 3.5 Flash Lite", pricePerMillionUsd: { input: 0.30, output: 2.50 }, speed: { tokensPerSecond: 145 } },
  { id: "deepseek/deepseek-v3.2", label: "DeepSeek V3.2", pricePerMillionUsd: { input: 0.26, output: 0.38 }, speed: { tokensPerSecond: 65 } },
  { id: "qwen/qwen3-30b-a3b", label: "Qwen3 30B A3B", pricePerMillionUsd: { input: 0.12, output: 0.50 }, speed: { tokensPerSecond: 85 } },
  { id: "qwen/qwen3.7-flash", label: "Qwen3.7 Flash", pricePerMillionUsd: { input: 0.03, output: 0.13 }, speed: { tokensPerSecond: 130 } },
  { id: "deepseek/deepseek-v4-flash-0731", label: "DeepSeek V4 Flash (0731)", pricePerMillionUsd: { input: 0.06, output: 0.18 }, speed: { tokensPerSecond: 140 } },
  { id: "xiaomi/mimo-v2.6-flash", label: "Xiaomi MiMo V2.6 Flash", pricePerMillionUsd: { input: 0.14, output: 0.28 }, speed: { tokensPerSecond: 130 } },
  { id: "openrouter/free", label: "OpenRouter Free", pricePerMillionUsd: { input: 0, output: 0 }, speed: { tokensPerSecond: 45 } },
]

// Standalone chat loads its model catalog from Convex through the Worker.
export const MODELS: readonly ChatModelOption[] = DEFAULT_MODELS

/** Picking this one plays the rainbow sweep across the composer. */
export const FLAGSHIP_MODEL = "openai/gpt-6-luna"

/** Catalog membership is authoritative, including custom server model IDs. */
export function resolveModel(saved: unknown, options: readonly ChatModelOption[]): string {
  return options.find(option => option.id === saved)?.id ?? options[0]?.id ?? ""
}

/** Shape of an OpenRouter model ID, e.g. `openai/gpt-oss-120b:nitro`. */
export function isCustomModelId(value: unknown): value is string {
  return (
    typeof value === "string" &&
    value.length <= 128 &&
    /^[\w.-]+\/[\w.:@+-]+$/.test(value)
  )
}

/** A typed-in model ID shown alongside the catalog. */
export function customModelOption(id: string): ChatModelOption {
  return { id, label: id, tag: "Custom" }
}
